import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:free_my_finance/main.dart';
import 'package:free_my_finance/ledger.dart';

void main() {
  testWidgets(
    'wallet opens from accounts and vertical swipe changes selected card',
    (t) async {
      t.view.physicalSize = const Size(375, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
        'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
    });
      final l = await Ledger.load();
      for (var i = 0; i < 3; i++) {
        await l.addAccount(
          Account(id: '$i', name: '测试账户$i', openingCents: 100),
        );
      }
      await t.pumpWidget(const FinanceApp());
      await t.pumpAndSettle();
      await t.tap(find.text('账户').last);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('打开卡包'));
      await t.pumpAndSettle();
      expect(find.text('卡包'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      await t.drag(
        find.byKey(const ValueKey('wallet-stack')),
        const Offset(0, -170),
      );
      await t.pumpAndSettle();
      expect(find.text('1 / 3'), findsNothing);
      expect(find.textContaining(' / 3'), findsOneWidget);
    },
  );

  testWidgets('wallet respects hidden account balance toggle', (t) async {
    t.view.physicalSize = const Size(375, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
        'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
    });
    final l = await Ledger.load();
    await l.addAccount(Account(id: 'a1', name: '隐私卡', openingCents: 12345));
    await t.pumpWidget(const FinanceApp());
    await t.pumpAndSettle();
    await t.tap(find.text('账户').last);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('隐藏账户余额'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('打开卡包'));
    await t.pumpAndSettle();
    expect(find.text('****'), findsOneWidget);
    expect(find.text('¥ 123.45'), findsNothing);
  });
}
