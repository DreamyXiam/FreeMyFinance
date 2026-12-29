import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/be_ui.dart';
import 'package:free_my_finance/main.dart';
import 'package:free_my_finance/theme_controller.dart';

void main() {
  test('ThemeController defaults to system mode and persists changes', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController();
    await controller.initialize();
    expect(controller.mode, ThemeMode.system);

    await controller.setMode(ThemeMode.dark);
    expect(controller.mode, ThemeMode.dark);

    final reloaded = ThemeController();
    await reloaded.initialize();
    expect(reloaded.mode, ThemeMode.dark);

    await reloaded.setMode(ThemeMode.light);
    final lightReloaded = ThemeController();
    await lightReloaded.initialize();
    expect(lightReloaded.mode, ThemeMode.light);
  });

  testWidgets('FinanceApp automatically follows system dark mode', (t) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
      'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);

    await t.pumpWidget(const FinanceApp());
    await t.pumpAndSettle();

    final scaffold = t.widget<Scaffold>(find.byType(Scaffold).first);
    final context = t.element(find.byWidget(scaffold));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(Theme.of(context).scaffoldBackgroundColor, BeColors.dark.background);
    final appBar = t.widget<AppBar>(find.byType(AppBar).first);
    expect(appBar.backgroundColor, BeColors.dark.background);
  });

  testWidgets('ThemeSettingsPage updates ThemeController mode', (t) async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController();
    await controller.initialize();

    await t.pumpWidget(
      MaterialApp(
        theme: beTheme(),
        darkTheme: beDarkTheme(),
        home: ThemeSettingsPage(controller: controller),
      ),
    );
    await t.pumpAndSettle();

    await t.tap(find.text('深色模式'));
    await t.pumpAndSettle();
    expect(controller.mode, ThemeMode.dark);

    await t.tap(find.text('跟随系统（默认）'));
    await t.pumpAndSettle();
    expect(controller.mode, ThemeMode.system);
  });
}
