import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'be_ui.dart';

const themeModePreferenceKey = 'app_theme_mode';

ThemeMode parseThemeMode(String? stored) => switch (stored) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

class ThemeController extends ChangeNotifier {
  ThemeMode mode = ThemeMode.system;

  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = parseThemeMode(prefs.getString(themeModePreferenceKey));
      if (next != mode) {
        mode = next;
        notifyListeners();
      }
    } catch (_) {
      // Keep system theme default if preferences are unavailable.
    }
  }

  Future<void> setMode(ThemeMode next) async {
    if (next == mode) return;
    mode = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(themeModePreferenceKey, next.name);
    } catch (_) {
      // Ignore persistence errors; in-memory theme stays updated.
    }
  }
}

class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()!.notifier!;

  static ThemeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()?.notifier;
}

class ThemeSettingsPage extends StatelessWidget {
  final ThemeController controller;
  const ThemeSettingsPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('外观与深色模式')),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              '主题模式',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: c.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '默认自动跟随系统深色/浅色模式切换。',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Material(
              color: c.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: c.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: RadioGroup<ThemeMode>(
                groupValue: controller.mode,
                onChanged: (value) {
                  if (value != null) controller.setMode(value);
                },
                child: const Column(
                  children: [
                    RadioListTile<ThemeMode>(
                      value: ThemeMode.system,
                      title: Text('跟随系统（默认）'),
                      subtitle: Text('自动适配系统深色或浅色外观'),
                    ),
                    Divider(height: 1),
                    RadioListTile<ThemeMode>(
                      value: ThemeMode.light,
                      title: Text('浅色模式'),
                      subtitle: Text('始终使用明亮清爽外观'),
                    ),
                    Divider(height: 1),
                    RadioListTile<ThemeMode>(
                      value: ThemeMode.dark,
                      title: Text('深色模式'),
                      subtitle: Text('低眩光暗色外观，夜间更舒适'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
