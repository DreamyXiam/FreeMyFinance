import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class AiUsageStats {
  final int requests;
  final int cacheHitTokens;
  final int cacheMissTokens;
  final int outputTokens;
  final int estimatedMicroYuan;

  const AiUsageStats({
    this.requests = 0,
    this.cacheHitTokens = 0,
    this.cacheMissTokens = 0,
    this.outputTokens = 0,
    this.estimatedMicroYuan = 0,
  });

  int get inputTokens => cacheHitTokens + cacheMissTokens;
  int get totalTokens => inputTokens + outputTokens;
  double get estimatedYuan => estimatedMicroYuan / 1000000.0;

  Map<String, dynamic> toJson() => {
    'requests': requests,
    'cacheHitTokens': cacheHitTokens,
    'cacheMissTokens': cacheMissTokens,
    'outputTokens': outputTokens,
    'estimatedMicroYuan': estimatedMicroYuan,
  };

  factory AiUsageStats.fromJson(Map<String, dynamic> json) => AiUsageStats(
    requests: (json['requests'] as num?)?.toInt() ?? 0,
    cacheHitTokens: (json['cacheHitTokens'] as num?)?.toInt() ?? 0,
    cacheMissTokens: (json['cacheMissTokens'] as num?)?.toInt() ?? 0,
    outputTokens: (json['outputTokens'] as num?)?.toInt() ?? 0,
    estimatedMicroYuan: (json['estimatedMicroYuan'] as num?)?.toInt() ?? 0,
  );
}

class AiUsageStore {
  static const _prefsKey = 'ai_usage_stats_v1';

  const AiUsageStore();

  /// DeepSeek off-peak window: 00:30 - 08:30 Beijing Time (UTC+8).
  static bool isOffPeak(DateTime time) {
    final bj = time.toUtc().add(const Duration(hours: 8));
    final minutes = bj.hour * 60 + bj.minute;
    return minutes >= 30 && minutes < 8 * 60 + 30;
  }

  /// Official deepseek-flash pricing (CNY per 1M tokens):
  /// Off-peak: hit 0.02, miss 1.0, output 4.0
  /// Peak:     hit 0.04, miss 2.0, output 8.0
  static int estimateCallMicroYuan({
    required int cacheHitTokens,
    required int cacheMissTokens,
    required int outputTokens,
    required DateTime at,
  }) {
    final offPeak = isOffPeak(at);
    final hitPerM = offPeak ? 0.02 : 0.04;
    final missPerM = offPeak ? 1.0 : 2.0;
    final outPerM = offPeak ? 4.0 : 8.0;
    final yuan =
        (cacheHitTokens * hitPerM +
            cacheMissTokens * missPerM +
            outputTokens * outPerM) /
        1000000.0;
    return (yuan * 1000000.0).round();
  }

  Future<AiUsageStats> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return const AiUsageStats();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const AiUsageStats();
      return AiUsageStats.fromJson(decoded);
    } catch (_) {
      return const AiUsageStats();
    }
  }

  Future<void> recordFromResponseBody(
    Map<String, dynamic> body, {
    DateTime? at,
  }) async {
    final usage = body['usage'];
    if (usage is! Map) return;
    final promptTokens = (usage['prompt_tokens'] as num?)?.toInt() ?? 0;
    final completionTokens = (usage['completion_tokens'] as num?)?.toInt() ?? 0;
    final rawHit = (usage['prompt_cache_hit_tokens'] as num?)?.toInt() ?? 0;
    final rawMiss = (usage['prompt_cache_miss_tokens'] as num?)?.toInt();
    final cacheHit = rawHit.clamp(0, promptTokens > 0 ? promptTokens : rawHit);
    final cacheMiss = rawMiss != null
        ? rawMiss.clamp(0, 1 << 30)
        : (promptTokens - cacheHit).clamp(0, 1 << 30);
    if (cacheHit == 0 && cacheMiss == 0 && completionTokens == 0) return;

    final callMicroYuan = estimateCallMicroYuan(
      cacheHitTokens: cacheHit,
      cacheMissTokens: cacheMiss,
      outputTokens: completionTokens,
      at: at ?? DateTime.now(),
    );

    try {
      final current = await load();
      final next = AiUsageStats(
        requests: current.requests + 1,
        cacheHitTokens: current.cacheHitTokens + cacheHit,
        cacheMissTokens: current.cacheMissTokens + cacheMiss,
        outputTokens: current.outputTokens + completionTokens,
        estimatedMicroYuan: current.estimatedMicroYuan + callMicroYuan,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
    } catch (_) {
      // Usage tracking is best-effort and must never break AI calls.
    }
  }

  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }
}
