import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const launcherIconPreferenceKey = 'selected_launcher_icon';

class LauncherIconOption {
  final int index;
  final String title;
  final String subtitle;
  final String assetPath;

  const LauncherIconOption({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.assetPath,
  });
}

class LauncherIconSwitcher {
  static const _channel = MethodChannel(
    'org.freemyfinance.free_my_finance/app_icons',
  );

  static const options = <LauncherIconOption>[
    LauncherIconOption(
      index: 1,
      title: '斜角磨砂卡夹（默认）',
      subtitle: '#39C5BB · 3D 磨砂玻璃卡包与金币',
      assetPath: 'assets/icons/app_icon_1.png',
    ),
    LauncherIconOption(
      index: 2,
      title: '透明穹顶储蓄罐',
      subtitle: '#39C5BB · 半透明胶囊玻璃攒钱罐',
      assetPath: 'assets/icons/app_icon_2.png',
    ),
    LauncherIconOption(
      index: 3,
      title: '白瓷猫耳招财罐',
      subtitle: '#39C5BB · 极简潮玩白瓷招财储蓄罐',
      assetPath: 'assets/icons/app_icon_3.png',
    ),
    LauncherIconOption(
      index: 4,
      title: '磨砂金扣手账本',
      subtitle: '#39C5BB · 3D 玻璃封皮与金币星芒书签',
      assetPath: 'assets/icons/app_icon_4.png',
    ),
  ];

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static LauncherIconOption optionFor(int index) =>
      options.firstWhere((o) => o.index == index, orElse: () => options.first);

  static Future<int> currentIconIndex() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(launcherIconPreferenceKey);
      if (saved != null && saved >= 1 && saved <= 4) return saved;
    } catch (_) {
      // Fallback to default icon 1.
    }
    return 1;
  }

  static Future<void> setIconIndex(int index) async {
    if (index < 1 || index > 4) throw ArgumentError('图标编号无效');
    if (isSupported) {
      await _channel.invokeMethod<int>('setLauncherIcon', {'index': index});
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(launcherIconPreferenceKey, index);
  }
}
