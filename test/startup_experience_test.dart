import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/be_ui.dart';
import 'package:free_my_finance/startup_experience.dart';
import 'package:free_my_finance/theme_controller.dart';

void main() {
  test('StartupExperienceStore detects fresh install, upgrades, and onboarding actions', () async {
    SharedPreferences.setMockInitialValues({});
    const store = StartupExperienceStore();

    expect(StartupExperienceStore.compareVersions('1.0.5', '1.1.0'), lessThan(0));
    expect(StartupExperienceStore.compareVersions('v1.1.0', '1.1.0'), 0);
    expect(StartupExperienceStore.compareVersions('1.2.0', '1.1.9'), greaterThan(0));

    // Fresh install & unauthenticated -> onboarding + register prompt + welcome animation
    final freshPlan = await store.evaluate(
      isCloudConnected: false,
      hasExistingLedgerData: false,
      currentVersion: '1.1.0',
    );
    expect(freshPlan.shouldOpenRegister, isTrue);
    expect(freshPlan.shouldShowOnboarding, isTrue);
    expect(freshPlan.shouldCelebrateUpgrade, isTrue);
    expect(freshPlan.isWelcome, isTrue);

    // User clicks "以后再说" -> onboarding should remind again next launch
    await store.markInitialAuthSeen();
    await store.recordOnboardingAction(OnboardingGuideAction.later);
    final laterPlan = await store.evaluate(
      isCloudConnected: false,
      hasExistingLedgerData: false,
      currentVersion: '1.1.0',
    );
    expect(laterPlan.shouldOpenRegister, isFalse);
    expect(laterPlan.shouldShowOnboarding, isTrue);
    expect(laterPlan.shouldCelebrateUpgrade, isFalse);

    // User clicks "不再指引" -> onboarding never shows again
    await store.recordOnboardingAction(OnboardingGuideAction.never);
    final neverPlan = await store.evaluate(
      isCloudConnected: false,
      hasExistingLedgerData: false,
      currentVersion: '1.1.0',
    );
    expect(neverPlan.shouldShowOnboarding, isFalse);

    // Upgrading from 1.1.0 -> 1.2.0 triggers upgrade celebration
    final upgradePlan = await store.evaluate(
      isCloudConnected: true,
      hasExistingLedgerData: true,
      currentVersion: '1.2.0',
    );
    expect(upgradePlan.shouldCelebrateUpgrade, isTrue);
    expect(upgradePlan.fromVersion, '1.1.0');
    expect(upgradePlan.shouldOpenRegister, isFalse);

    // Legacy upgrade from v1.0.4 (no last_seen_app_version_v1, existing data)
    SharedPreferences.setMockInitialValues({});
    final legacyUpgradePlan = await store.evaluate(
      isCloudConnected: false,
      hasExistingLedgerData: true,
      currentVersion: '1.1.0',
    );
    expect(legacyUpgradePlan.shouldCelebrateUpgrade, isTrue);
    expect(legacyUpgradePlan.fromVersion, '');
    expect(legacyUpgradePlan.shouldShowOnboarding, isTrue);
    expect(legacyUpgradePlan.shouldOpenRegister, isTrue);
  });

  testWidgets('OnboardingGuideDialog returns later and never actions properly', (
    tester,
  ) async {
    OnboardingGuideAction? result;
    final themeCtrl = ThemeController();
    await tester.pumpWidget(
      ThemeScope(
        controller: themeCtrl,
        child: MaterialApp(
          theme: beTheme(themeCtrl.skin),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showOnboardingGuideDialog(ctx);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('新用户功能指引'), findsOneWidget);
    expect(find.text('以后再说'), findsOneWidget);
    expect(find.text('不再指引'), findsNothing);

    await tester.tap(find.text('以后再说'));
    await tester.pumpAndSettle();
    expect(result, OnboardingGuideAction.later);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('开始体验'));
    await tester.pumpAndSettle();
    expect(result, OnboardingGuideAction.completed);
  });

  testWidgets('Upgrade celebration overlay displays banner and auto-dismisses', (
    tester,
  ) async {
    final themeCtrl = ThemeController();
    await tester.pumpWidget(
      ThemeScope(
        controller: themeCtrl,
        child: MaterialApp(
          theme: beTheme(themeCtrl.skin),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showUpgradeCelebration(
                  ctx,
                  fromVersion: '1.0.5',
                  toVersion: '1.1.0',
                ),
                child: const Text('celebrate'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('celebrate'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('已升级至 v1.1.0（原 v1.0.5）'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 6200));
    expect(find.text('已升级至 v1.1.0（原 v1.0.5）'), findsNothing);
  });
}
