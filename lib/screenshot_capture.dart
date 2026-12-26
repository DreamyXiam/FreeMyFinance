import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;

import 'ai_usage.dart';
import 'auto_capture.dart';

enum ScreenshotEngine { localOcr, ai }

const screenshotEnginePreferenceKey = 'screenshot_recognition_engine';

ScreenshotEngine preferredScreenshotEngine(String? stored) =>
    stored == 'ai' ? ScreenshotEngine.ai : ScreenshotEngine.localOcr;

class ScreenshotCaptureException implements Exception {
  final String message;
  const ScreenshotCaptureException(this.message);
  @override
  String toString() => message;
}

class AiScreenshotRecognizer {
  final http.Client client;
  AiScreenshotRecognizer({http.Client? client})
    : client = client ?? http.Client();

  static String detectMime(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return 'image/png';
  }

  static Future<Uint8List> prepareImageForUpload(Uint8List bytes) async {
    if (bytes.length <= 600 * 1024) return bytes;
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1080);
      try {
        final frame = await codec.getNextFrame();
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        frame.image.dispose();
        if (data == null) return bytes;
        final resized = data.buffer.asUint8List();
        return resized.length < bytes.length ? resized : bytes;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return bytes;
    }
  }

  Future<List<ParsedPayment>> recognizeBytes(
    Uint8List imageBytes, {
    required String apiKey,
    Future<Map<String, dynamic>> Function({
      required List<Map<String, dynamic>> messages,
      int maxTokens,
      Map<String, dynamic>? thinking,
    })?
    sharedChat,
    List<String> expenseCategories = const [],
    List<String> incomeCategories = const [],
    DateTime? now,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty && sharedChat == null) {
      throw const ScreenshotCaptureException(
        '请先在「工具与设置 → AI 分析设置」填写 DeepSeek API Key 或登录云账号使用共享额度',
      );
    }
    if (imageBytes.isEmpty || imageBytes.length > 15 * 1024 * 1024) {
      throw const ScreenshotCaptureException('截图文件无效或超过 15 MB');
    }

    final prepared = await prepareImageForUpload(imageBytes);
    final mime = detectMime(prepared);
    final dataUrl = 'data:$mime;base64,${base64Encode(prepared)}';
    final referenceNow = now ?? DateTime.now();
    final todayStr =
        '${referenceNow.year}-${referenceNow.month.toString().padLeft(2, '0')}-${referenceNow.day.toString().padLeft(2, '0')}';
    final categoryHint = (expenseCategories.isNotEmpty || incomeCategories.isNotEmpty)
        ? '支出可选分类：[${expenseCategories.join('、')}]；收入可选分类：[${incomeCategories.join('、')}]。请根据商户名、商品说明及截图中的账单分类/行业信息从上述列表中精确选择最匹配的一项填入 category。'
        : '';

    final messages = <Map<String, dynamic>>[
      {
        'role': 'system',
        'content':
            '你是个人记账账单截图识别助手。请从用户提供的微信、支付宝或银行支付/账单/红包/转账截图中提取所有真实收支记录，严格输出 JSON，不要输出任何额外解释或 Markdown。格式：'
            '{"items":[{"source":"wechat或alipay","amount":"正数两位小数如32.50","income":false,"merchant":"商户或对方名称（优先左上角标题/商户全称/收款方）","product":"商品或商品说明，若无或与商户相同留空","category":"从可选分类中选出最匹配的一项","payment_method":"零钱/花呗/完整银行卡名含4位尾号如招商银行储蓄卡(7890)，未知留空","date":"YYYY-MM-DD HH:mm，若截图只有月日则按当前年份补全"}]}。'
            '${categoryHint.isNotEmpty ? '$categoryHint ' : ''}'
            '注意：支出 income=false，收入/收款/收到红包/退款 income=true；忽略广告、优惠券、余额汇总、总支出统计行；如果没有有效账单返回 {"items":[]}。',
      },
      {
        'role': 'user',
        'content': [
          {
            'type': 'text',
            'text': '当前日期：$todayStr。请识别这张截图中的账单明细并返回 JSON。',
          },
          {
            'type': 'image_url',
            'image_url': {'url': dataUrl},
          },
        ],
      },
    ];

    late Map<String, dynamic> body;
    if (trimmedKey.isEmpty && sharedChat != null) {
      try {
        body = await sharedChat(
          messages: messages,
          maxTokens: 1600,
          thinking: const {'type': 'disabled'},
        );
      } catch (e) {
        final msg = e.toString().trim();
        throw ScreenshotCaptureException(
          msg.isNotEmpty ? msg : '共享 AI 截图识别失败，请稍后重试',
        );
      }
    } else {
      late http.Response response;
      try {
        response = await client
            .post(
              Uri.parse('https://api.deepseek.com/chat/completions'),
              headers: {
                'Authorization': 'Bearer $trimmedKey',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'model': 'deepseek-flash',
                'thinking': {'type': 'disabled'},
                'stream': false,
                'max_tokens': 1600,
                'messages': messages,
              }),
            )
            .timeout(const Duration(seconds: 45));
      } on Exception {
        throw const ScreenshotCaptureException('连接 DeepSeek 失败，请检查网络后重试');
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const ScreenshotCaptureException('DeepSeek API Key 无效或无权限');
      }
      if (response.statusCode == 429) {
        throw const ScreenshotCaptureException('请求过于频繁，请稍后重试');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ScreenshotCaptureException('AI 识别请求失败（${response.statusCode}）');
      }
      try {
        body =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {
        throw const ScreenshotCaptureException('AI 识别结果解析失败，请重试');
      }
    }

    try {
      await const AiUsageStore().recordFromResponseBody(body);
      final choices = body['choices'] as List;
      final content =
          (choices.first as Map<String, dynamic>)['message']['content']
              as String?;
      if (content == null || content.trim().isEmpty) {
        throw const ScreenshotCaptureException('AI 识别返回为空，请重试');
      }
      return parseModelOutput(content, now: referenceNow);
    } on ScreenshotCaptureException {
      rethrow;
    } catch (_) {
      throw const ScreenshotCaptureException('AI 识别结果解析失败，请重试');
    }
  }

  static List<ParsedPayment> parseModelOutput(
    String rawContent, {
    DateTime? now,
  }) {
    final fallbackNow = now ?? DateTime.now();
    var cleaned = rawContent.trim();
    final fence = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (fence != null) {
      cleaned = fence.group(1)!.trim();
    } else {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start >= 0 && end > start) {
        cleaned = cleaned.substring(start, end + 1);
      }
    }

    final decoded = jsonDecode(cleaned);
    final rawItems = decoded is Map<String, dynamic>
        ? (decoded['items'] as List? ?? const [])
        : (decoded is List ? decoded : const []);

    final results = <ParsedPayment>[];
    var seq = 0;
    for (final item in rawItems) {
      if (item is! Map) continue;
      final rawAmount = (item['amount']?.toString() ?? '')
          .trim()
          .replaceAll(RegExp(r'[¥￥,+\-−\s元]'), '');
      final cents = LocalOcrBillParser._toCents(rawAmount);
      if (cents == null || cents <= 0) continue;

      final income = item['income'] == true;
      final rawSource = (item['source']?.toString() ?? '').toLowerCase();
      final method = (item['payment_method']?.toString() ?? '').trim();
      final source =
          rawSource.contains('alipay') ||
              rawSource.contains('支付宝') ||
              method.contains('花呗') ||
              method.contains('余额宝')
          ? CaptureSource.alipay
          : CaptureSource.wechat;

      var merchant = (item['merchant']?.toString() ?? '').trim();
      final product = (item['product']?.toString() ?? '').trim();
      if (merchant.isNotEmpty &&
          product.isNotEmpty &&
          !merchant.contains(product) &&
          !product.contains(merchant)) {
        merchant = '$merchant - $product';
      } else if (merchant.isEmpty && product.isNotEmpty) {
        merchant = product;
      }
      if (merchant.isEmpty) {
        merchant = source == CaptureSource.wechat ? '微信支付' : '支付宝';
      }
      final suggestedCat = (item['category']?.toString() ?? '').trim();
      final dateStr = (item['date']?.toString() ?? '').trim();
      final capturedAt =
          LocalOcrBillParser._parseDateLine(dateStr, fallbackNow) ??
          fallbackNow;
      seq++;
      results.add(
        ParsedPayment(
          id: 'ai-${fallbackNow.microsecondsSinceEpoch}-$seq',
          source: source,
          cents: cents,
          income: income,
          merchant: merchant,
          paymentMethod: method.isEmpty ? source.label : method,
          rawTitle: '${source.label} AI 识别',
          rawText:
              '$merchant · ${income ? '收入' : '支出'} ¥${(cents / 100).toStringAsFixed(2)}'
              '${method.isNotEmpty ? '（$method）' : ''}'
              '${suggestedCat.isNotEmpty ? ' · 分类：$suggestedCat' : ''}',
          capturedAt: capturedAt,
          suggestedCategory: suggestedCat.isEmpty ? null : suggestedCat,
        ),
      );
    }
    return results;
  }

  void close() => client.close();
}

class LocalOcrBillParser {
  static const _singleDetailMarkers = [
    '交易单号',
    '商户单号',
    '订单号',
    '当前状态',
    '支付时间',
    '创建时间',
    '付款时间',
    '转账时间',
    '收钱时间',
    '支付方式',
    '付款方式',
    '商品说明',
    '商户全称',
    '收款方',
    '已存入零钱',
    '已存入余额',
    '支付成功',
    '付款成功',
    '转账成功',
    '已收钱',
    '对方已收钱',
    '的红包',
  ];

  static const _uiNoise = {
    '全部账单', '账单详情', '交易详情', '支付详情', '订单信息', '交易单号', '商户单号',
    '订单号', '商家订单号', '收单机构', '交易服务', '账单管理', '支付奖励', '标签',
    '计入收支', '发起群收款', '申请电子凭证', '管理扣费服务', '小程序', '畅饮一杯',
    '服务', '会员', '喜欢', '请选择', '添加', '本服务由财付通提供',
    '当前状态', '支付时间', '创建时间', '付款时间', '转账时间', '收钱时间', '支付方式',
    '付款方式', '商品说明', '商品', '商户全称', '收款方全称', '收款方', '交易对方',
    '对方账户', '账单服务', '对订单有疑惑', '联系收款方', '常见问题', '在此商户的交易',
    '支付成功', '付款成功', '转账成功', '交易成功', '已支付', '已转账', '已收钱',
    '对方已收钱', '已收款', '收款成功', '已存入零钱', '已存入余额', '完成', '返回',
    '关闭', '微信支付', '支付宝', '微信', '查看账单', '定位', '备注', '标签和备注',
    '账单分类', '记一笔', '零钱明细', '支出', '收入', '收钱码', '我要投诉', '申请电子回单',
    '客服', '管理', '更多', '账单', '付款给', '商户简称', '人民币', '全部',
  };

  static final _signedLineRegex = RegExp(
    r'^([+\-−—–一])?\s*(?:¥|￥|Y)?\s*(\d{1,7}(?:,\d{3})*\.\d{2})\s*元?$',
  );
  static final _strictSignedRegex = RegExp(
    r'([+\-−—–])\s*(?:¥|￥)?\s*(\d{1,7}(?:,\d{3})*\.\d{2})(?!\d)',
  );
  static final _currencyInlineRegex = RegExp(
    r'([+\-−—–一])?\s*(?:¥|￥)\s*(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)',
  );
  static final _yuanInlineRegex = RegExp(
    r'([+\-−—–一])?\s*(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)\s*元',
  );

  static List<ParsedPayment> parseLines(List<String> rawLines, {DateTime? now}) {
    final referenceNow = now ?? DateTime.now();
    final lines = [
      for (final raw in rawLines)
        if (raw.trim().isNotEmpty) raw.trim(),
    ];
    if (lines.isEmpty) return const [];

    final combined = lines.join('\n');
    final source = _detectSource(combined);
    final isSingleDetail = _singleDetailMarkers.any(combined.contains);

    if (!isSingleDetail) {
      final listItems = _parseBillList(lines, source, referenceNow);
      if (listItems.length >= 2) return listItems;
    }

    final single = _parseSingleDetail(lines, source, referenceNow);
    return single == null ? const [] : [single];
  }

  static CaptureSource _detectSource(String text) {
    final lower = text.toLowerCase();
    var alipayScore = 0;
    var wechatScore = 0;
    for (final k in const ['支付宝', '花呗', '余额宝', 'alipay', '商品说明', '账单分类', '对方账户']) {
      if (lower.contains(k)) alipayScore++;
    }
    for (final k in const ['微信', '零钱', '商户单号', '微信红包', '收款方备注', '已收钱', '扫二维码付款']) {
      if (lower.contains(k)) wechatScore++;
    }
    return alipayScore > wechatScore ? CaptureSource.alipay : CaptureSource.wechat;
  }

  static ParsedPayment? _parseSingleDetail(
    List<String> lines,
    CaptureSource source,
    DateTime now,
  ) {
    final amountInfo = _extractAmount(lines);
    if (amountInfo == null) return null;
    final (sign, cents, amountIndex) = amountInfo;

    final fullText = lines.join('\n');
    final isOtherReceived =
        fullText.contains('对方已收钱') ||
        fullText.contains('待对方收款') ||
        fullText.contains('发出红包');
    final isSelfReceived =
        !isOtherReceived &&
        (fullText.contains('已存入零钱') ||
            fullText.contains('已存入余额') ||
            fullText.contains('已收钱') ||
            fullText.contains('已收款') ||
            fullText.contains('你已收款') ||
            fullText.contains('收款成功') ||
            fullText.contains('已退还') ||
            fullText.contains('退款'));

    final income = switch (sign) {
      '+' => true,
      '-' || '−' || '—' || '–' || '一' => false,
      _ => isSelfReceived,
    };

    final merchant = _extractMerchant(lines, amountIndex, source);
    final paymentMethod = _extractPaymentMethod(lines, source);
    final billDate = _extractBillDate(lines, now);
    final billCategory = _extractLabeledValue(lines, const ['账单分类']);

    return ParsedPayment(
      id: 'ocr-${now.microsecondsSinceEpoch}',
      source: source,
      cents: cents,
      income: income,
      merchant: merchant,
      paymentMethod: paymentMethod,
      rawTitle: '${source.label}截图识别',
      rawText:
          '$merchant · ${income ? '收入' : '支出'} ¥${(cents / 100).toStringAsFixed(2)}'
          '${paymentMethod.isNotEmpty ? '（$paymentMethod）' : ''}'
          '${billCategory.isNotEmpty ? ' · 分类：$billCategory' : ''}',
      capturedAt: billDate,
      suggestedCategory: billCategory.isEmpty ? null : billCategory,
    );
  }

  static List<ParsedPayment> _parseBillList(
    List<String> lines,
    CaptureSource source,
    DateTime now,
  ) {
    final amountIndices = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (_strictSignedRegex.hasMatch(lines[i])) {
        amountIndices.add(i);
      }
    }
    if (amountIndices.length < 2) return const [];

    final items = <ParsedPayment>[];
    for (var idx = 0; idx < amountIndices.length; idx++) {
      final pos = amountIndices[idx];
      final line = lines[pos];
      final match = _strictSignedRegex.firstMatch(line)!;
      final sign = match.group(1)!;
      final cents = _toCents(match.group(2)!);
      if (cents == null || cents <= 0) continue;

      final prevBound = idx == 0 ? 0 : amountIndices[idx - 1] + 1;
      final nextBound = idx + 1 < amountIndices.length
          ? amountIndices[idx + 1]
          : lines.length;

      // Same-row merchant (e.g. "美团外卖 -28.50") first, else line above.
      var merchant = _cleanTitlePrefix(line.substring(0, match.start));
      if (!_isValidMerchant(merchant)) {
        merchant = '';
        for (var i = pos - 1; i >= prevBound && i >= pos - 3; i--) {
          final candidate = _cleanTitlePrefix(lines[i]);
          if (_isValidMerchant(candidate)) {
            merchant = candidate;
            break;
          }
        }
      }
      if (merchant.isEmpty) {
        merchant = source == CaptureSource.wechat ? '微信支付' : '支付宝';
      }

      DateTime date = now;
      for (var i = pos + 1; i < nextBound && i <= pos + 3; i++) {
        final parsed = _parseDateLine(lines[i], now);
        if (parsed != null) {
          date = parsed;
          break;
        }
      }

      final income = sign == '+';
      items.add(
        ParsedPayment(
          id: 'ocr-${now.microsecondsSinceEpoch}-$idx',
          source: source,
          cents: cents,
          income: income,
          merchant: merchant,
          paymentMethod: source.label,
          rawTitle: '${source.label}截图识别',
          rawText:
              '$merchant · ${income ? '收入' : '支出'} ¥${(cents / 100).toStringAsFixed(2)}',
          capturedAt: date,
        ),
      );
    }
    return items;
  }

  static (String, int, int)? _extractAmount(List<String> lines) {
    // 1. Exact signed/decimal line (most reliable on WeChat & Alipay bill detail pages).
    for (var i = 0; i < lines.length; i++) {
      final m = _signedLineRegex.firstMatch(lines[i]);
      if (m != null) {
        final cents = _toCents(m.group(2)!);
        if (cents != null && cents > 0) return (m.group(1) ?? '', cents, i);
      }
    }
    // 2. Adjacent split nodes like ["¥", "32.50"] or ["1.00", "元"].
    for (var i = 0; i < lines.length - 1; i++) {
      final joined = '${lines[i]}${lines[i + 1]}';
      final m = _signedLineRegex.firstMatch(joined);
      if (m != null) {
        final cents = _toCents(m.group(2)!);
        if (cents != null && cents > 0) return (m.group(1) ?? '', cents, i);
      }
    }
    // 3. Inline currency symbol or 元.
    for (var i = 0; i < lines.length; i++) {
      final m =
          _currencyInlineRegex.firstMatch(lines[i]) ??
          _yuanInlineRegex.firstMatch(lines[i]);
      if (m != null) {
        final cents = _toCents(m.group(2)!);
        if (cents != null && cents > 0) return (m.group(1) ?? '', cents, i);
      }
    }
    return null;
  }

  static String _extractLabeledValue(
    List<String> lines,
    List<String> labels,
  ) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      for (final label in labels) {
        if (line == label && i + 1 < lines.length) {
          final next = _cleanTitlePrefix(lines[i + 1]);
          if (_isValidMerchant(next)) return next;
        }
        final match = RegExp(
          '^${RegExp.escape(label)}[：:\\s]+(.+)\$',
        ).firstMatch(line);
        if (match != null) {
          final rest = _cleanTitlePrefix(match.group(1)!);
          if (_isValidMerchant(rest)) return rest;
        }
      }
    }
    return '';
  }

  static String _extractMerchant(
    List<String> lines,
    int amountIndex,
    CaptureSource source,
  ) {
    // 1. Check for "XXX的红包" first (so greeting text like "恭喜发财，大吉大利" isn't mistaken for merchant).
    for (final line in lines) {
      final m = RegExp(r'^(.{1,20})的红包$').firstMatch(line);
      if (m != null && _isValidMerchant(m.group(1)!)) {
        return '${m.group(1)!}红包';
      }
    }

    // 2. Check explicit key-value table rows FIRST ("商户全称", "收款方", "交易对方", "商品说明", etc.)
    //    because they are far more reliable than status-bar/icon noise above the amount line.
    final labeledMerchant = _extractLabeledValue(
      lines,
      const ['商户全称', '收款方全称', '收款方', '交易对方', '对方账户', '付款给', '商户简称'],
    );
    final labeledProduct = _extractLabeledValue(
      lines,
      const ['商品说明', '商品'],
    );

    // 3. Fallback title right above the amount line (WeChat/Alipay prominent header).
    var headerMerchant = '';
    for (var i = amountIndex - 1; i >= 0 && i >= amountIndex - 3; i--) {
      final cleaned = _cleanTitlePrefix(lines[i]);
      if (_isValidMerchant(cleaned)) {
        headerMerchant = cleaned;
        break;
      }
    }

    final bestMerchant =
        labeledMerchant.isNotEmpty ? labeledMerchant : headerMerchant;
    if (bestMerchant.isNotEmpty &&
        labeledProduct.isNotEmpty &&
        !bestMerchant.contains(labeledProduct) &&
        !labeledProduct.contains(bestMerchant)) {
      return '$bestMerchant - $labeledProduct';
    }
    if (bestMerchant.isNotEmpty) return bestMerchant;
    if (labeledProduct.isNotEmpty) return labeledProduct;

    return source == CaptureSource.wechat ? '微信支付' : '支付宝';
  }

  static String _cleanTitlePrefix(String raw) {
    var s = raw.trim();
    s = s.replaceFirst(
      RegExp(
        r'^(?:扫二维码付款[-—–\s]*(?:给)?|二维码收款[-—–\s]*(?:来自)?|转账[-—–\s]*(?:转给|来自)?|微信红包[-—–\s]*(?:发给|来自)?|群收款[-—–\s]*|商户消费[-—–\s]*)',
      ),
      '',
    );
    s = s.replaceFirst(RegExp(r'\s*[>›»]\s*$'), '');
    return s.trim();
  }

  static bool _isValidMerchant(String text) {
    final s = text.trim();
    if (s.length < 2 || s.length > 64) return false;
    if (_uiNoise.contains(s)) return false;
    if (s.startsWith('¥') || s.startsWith('￥')) return false;
    // Filter status-bar artifacts (clock, signal, battery %, carrier).
    if (RegExp(r'^(?:5G|4G|HD|VoLTE|Wi-?Fi|\d{1,3}%|中国移动|中国联通|中国电信|\d{1,2}:\d{2})$', caseSensitive: false)
        .hasMatch(s)) {
      return false;
    }
    if (RegExp(r'^\d{1,2}:\d{2}\s+').hasMatch(s)) return false;
    // Filter single punctuation/ASCII/mixed icon OCR glitches (use Unicode classes so CJK names pass!).
    if (RegExp(r'^[\s0-9\p{P}\p{S}_]+$', unicode: true).hasMatch(s)) return false;
    if (s.contains('单号') || s.contains('投诉') || s.contains('电子回单') ||
        s.contains('联系') || s.contains('疑惑') || s.contains('账单服务')) {
      return false;
    }
    if (RegExp(r'^[+\-−—–一]?\d+(?:,\d{3})*(?:\.\d+)?元?$').hasMatch(s)) {
      return false;
    }
    if (RegExp(r'^\d{4}[-/年]\d{1,2}[-/月]\d{1,2}').hasMatch(s)) return false;
    if (RegExp(r'^\d{8,}$').hasMatch(s)) return false;
    if (s.contains('优惠') || s.contains('立减') || s.contains('广告')) {
      return false;
    }
    return true;
  }

  static String _extractPaymentMethod(List<String> lines, CaptureSource source) {
    final bankRegex = RegExp(
      r'([^\s，,。()（）]{2,12}(?:信用卡|储蓄卡|借记卡|银行卡)(?:[（(]\d{4}[）)])?)',
    );
    for (final line in lines) {
      final m = bankRegex.firstMatch(line);
      if (m != null) return m.group(1)!;
    }
    for (final line in lines) {
      for (final k in const ['花呗', '余额宝', '零钱通', '零钱']) {
        if (line.contains(k)) return k;
      }
    }
    return source.label;
  }

  static DateTime _extractBillDate(List<String> lines, DateTime fallback) {
    const labels = {'支付时间', '创建时间', '付款时间', '转账时间', '收钱时间', '交易时间'};
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (labels.any(
        (l) =>
            line == l ||
            line.startsWith('$l:') ||
            line.startsWith('$l：') ||
            line.startsWith('$l '),
      )) {
        final direct = _parseDateLine(line, fallback);
        if (direct != null) return direct;
        if (i + 1 < lines.length) {
          final next = _parseDateLine(lines[i + 1], fallback);
          if (next != null) return next;
        }
      }
    }
    for (final line in lines) {
      final parsed = _parseDateLine(line, fallback);
      if (parsed != null) return parsed;
    }
    return fallback;
  }

  static DateTime? _parseDateLine(String text, DateTime fallback) {
    final full = RegExp(
      r'(20\d{2})[-/年](\d{1,2})[-/月](\d{1,2})日?(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?',
    ).firstMatch(text);
    if (full != null) {
      final y = int.parse(full.group(1)!);
      final m = int.parse(full.group(2)!);
      final d = int.parse(full.group(3)!);
      final h = full.group(4) == null ? 12 : int.parse(full.group(4)!);
      final min = full.group(5) == null ? 0 : int.parse(full.group(5)!);
      final sec = full.group(6) == null ? 0 : int.parse(full.group(6)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31 && h <= 23 && min <= 59) {
        return DateTime(y, m, d, h, min, sec);
      }
    }
    final short = RegExp(
      r'(?<!\d)(\d{1,2})[-月](\d{1,2})日?\s+(\d{1,2}):(\d{2})',
    ).firstMatch(text);
    if (short != null) {
      final m = int.parse(short.group(1)!);
      final d = int.parse(short.group(2)!);
      final h = int.parse(short.group(3)!);
      final min = int.parse(short.group(4)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31 && h <= 23 && min <= 59) {
        var candidate = DateTime(fallback.year, m, d, h, min);
        if (candidate.isAfter(fallback.add(const Duration(days: 1)))) {
          candidate = DateTime(fallback.year - 1, m, d, h, min);
        }
        return candidate;
      }
    }
    return null;
  }

  static int? _toCents(String raw) {
    final normalized = raw.replaceAll(',', '');
    final parts = normalized.split('.');
    final whole = int.tryParse(parts[0]);
    if (whole == null) return null;
    final frac = parts.length > 1
        ? int.tryParse(parts[1].padRight(2, '0'))
        : 0;
    if (frac == null) return null;
    return whole * 100 + frac;
  }
}
