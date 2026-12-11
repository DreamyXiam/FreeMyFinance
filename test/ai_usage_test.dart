import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/ai_usage.dart';

void main() {
  test('estimates deepseek-flash off-peak and peak pricing accurately', () {
    // 03:00 Beijing time (19:00 UTC previous day) -> off-peak: 0.02 / 1 / 4 per 1M
    final offPeakAt = DateTime.utc(2026, 12, 10, 19, 0);
    expect(AiUsageStore.isOffPeak(offPeakAt), isTrue);
    final offPeakMicro = AiUsageStore.estimateCallMicroYuan(
      cacheHitTokens: 1000000,
      cacheMissTokens: 1000000,
      outputTokens: 1000000,
      at: offPeakAt,
    );
    // 0.02 + 1.0 + 4.0 = 5.02 CNY = 5,020,000 micro-yuan
    expect(offPeakMicro, 5020000);

    // 14:00 Beijing time (06:00 UTC) -> peak: 0.04 / 2 / 8 per 1M
    final peakAt = DateTime.utc(2026, 12, 11, 6, 0);
    expect(AiUsageStore.isOffPeak(peakAt), isFalse);
    final peakMicro = AiUsageStore.estimateCallMicroYuan(
      cacheHitTokens: 1000000,
      cacheMissTokens: 1000000,
      outputTokens: 1000000,
      at: peakAt,
    );
    // 0.04 + 2.0 + 8.0 = 10.04 CNY = 10,040,000 micro-yuan
    expect(peakMicro, 10040000);
  });

  test('AiUsageStore accumulates usage from API response and resets cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    const store = AiUsageStore();
    await store.recordFromResponseBody({
      'usage': {
        'prompt_tokens': 1500,
        'completion_tokens': 500,
        'prompt_cache_hit_tokens': 500,
        'prompt_cache_miss_tokens': 1000,
      },
    }, at: DateTime.utc(2026, 12, 11, 6, 0)); // peak

    final stats = await store.load();
    expect(stats.requests, 1);
    expect(stats.cacheHitTokens, 500);
    expect(stats.cacheMissTokens, 1000);
    expect(stats.outputTokens, 500);
    expect(stats.totalTokens, 2000);
    // (500*0.04 + 1000*2 + 500*8) / 1e6 = 0.00602 CNY = 6020 micro-yuan
    expect(stats.estimatedMicroYuan, 6020);

    await store.reset();
    final cleared = await store.load();
    expect(cleared.requests, 0);
    expect(cleared.totalTokens, 0);
  });
}
