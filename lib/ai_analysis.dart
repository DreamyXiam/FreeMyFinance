import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ai_usage.dart';
import 'cloud_sync.dart';
import 'reports.dart';

class AiAnalysisException implements Exception {
  final String message;
  const AiAnalysisException(this.message);
  @override
  String toString() => message;
}

class AiAnalysisService {
  final http.Client client;
  AiAnalysisService({http.Client? client}) : client = client ?? http.Client();

  Map<String, dynamic> summary({
    required Report report,
    required int year,
    required int? month,
    required String currency,
    Set<String> ignoredCategories = const {},
  }) {
    final activeIgnored = ignoredCategories
        .where((c) => report.categories.containsKey(c))
        .toList();
    final filteredCategories = <String, double>{};
    var ignoredCents = 0;
    for (final e in report.categories.entries) {
      if (ignoredCategories.contains(e.key)) {
        ignoredCents += e.value;
      } else {
        filteredCategories[e.key] = e.value / 100;
      }
    }
    final effectiveExpenses = (report.expenses - ignoredCents).clamp(
      0,
      report.expenses,
    );
    return {
      'period': month == null
          ? '$year'
          : '$year-${month.toString().padLeft(2, '0')}',
      'currency': currency,
      'income': report.income / 100,
      'expenses': effectiveExpenses / 100,
      'net': (report.income - effectiveExpenses) / 100,
      'expense_categories': filteredCategories,
      if (activeIgnored.isNotEmpty) 'ignored_categories': activeIgnored,
    };
  }

  Future<String> analyze({
    required String apiKey,
    required Map<String, dynamic> summary,
    required String prompt,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const AiAnalysisException('请先填写 DeepSeek API Key');
    }
    if (prompt.trim().isEmpty || prompt.length > 2000) {
      throw const AiAnalysisException('请填写不超过 2000 字的分析提示词');
    }
    late http.Response response;
    try {
      response = await client
          .post(
            Uri.parse('https://api.deepseek.com/chat/completions'),
            headers: {
              'Authorization': 'Bearer ${apiKey.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': 'deepseek-flash',
              'thinking': {'type': 'disabled'},
              'stream': false,
              'max_tokens': 1600,
              'messages': [
                {
                  'role': 'system',
                  'content': '你是个人记账数据分析助手。仅依据提供的汇总数据回答；不要推断身份、编造趋势或提供投资建议。',
                },
                {
                  'role': 'user',
                  'content': '${prompt.trim()}\n\n账单汇总：${jsonEncode(summary)}',
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 45));
    } on Exception {
      throw const AiAnalysisException('连接 DeepSeek 失败，请检查网络后重试');
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const AiAnalysisException('API Key 无效或没有访问权限');
    }
    if (response.statusCode == 429) {
      throw const AiAnalysisException('请求过于频繁，请稍后重试');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiAnalysisException('DeepSeek 请求失败（${response.statusCode}）');
    }
    try {
      final body =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      await const AiUsageStore().recordFromResponseBody(body);
      final choices = body['choices'] as List;
      final content =
          (choices.first as Map<String, dynamic>)['message']['content']
              as String?;
      if (content == null || content.trim().isEmpty) {
        final reason = (choices.first as Map<String, dynamic>)['finish_reason'];
        if (reason == 'length') {
          throw const AiAnalysisException('AI 输出超过长度限制，请缩短提示词后重试');
        }
        throw const AiAnalysisException('DeepSeek 返回了空内容，请稍后重试');
      }
      return content.trim();
    } on AiAnalysisException {
      rethrow;
    } catch (_) {
      throw const AiAnalysisException('DeepSeek 返回内容为空或格式不正确');
    }
  }

  Future<String> analyzeViaSharedProxy({
    required CloudSyncController cloudSync,
    required Map<String, dynamic> summary,
    required String prompt,
  }) async {
    if (prompt.trim().isEmpty || prompt.length > 2000) {
      throw const AiAnalysisException('请填写不超过 2000 字的分析提示词');
    }
    try {
      final body = await cloudSync.callSharedAiChat(
        maxTokens: 1600,
        thinking: const {'type': 'disabled'},
        messages: [
          {
            'role': 'system',
            'content': '你是个人记账数据分析助手。仅依据提供的汇总数据回答；不要推断身份、编造趋势或提供投资建议。',
          },
          {
            'role': 'user',
            'content': '${prompt.trim()}\n\n账单汇总：${jsonEncode(summary)}',
          },
        ],
      );
      await const AiUsageStore().recordFromResponseBody(body);
      final choices = body['choices'] as List;
      final content =
          (choices.first as Map<String, dynamic>)['message']['content']
              as String?;
      if (content == null || content.trim().isEmpty) {
        throw const AiAnalysisException('共享 AI 返回了空内容，请稍后重试');
      }
      return content.trim();
    } on CloudSyncException catch (e) {
      throw AiAnalysisException(e.message);
    } on AiAnalysisException {
      rethrow;
    } catch (_) {
      throw const AiAnalysisException('共享 AI 返回内容为空或格式不正确');
    }
  }

  void close() => client.close();
}
