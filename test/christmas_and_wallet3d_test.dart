import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/be_ui.dart';
import 'package:free_my_finance/christmas_easter_egg.dart';
import 'package:free_my_finance/ledger.dart';
import 'package:free_my_finance/main.dart';
import 'package:free_my_finance/wallet.dart';

void main() {
  test('isChristmas2026 triggers strictly on 2026-12-25', () {
    expect(isChristmas2026(DateTime(2026, 12, 25, 0, 0)), isTrue);
    expect(isChristmas2026(DateTime(2026, 12, 25, 23, 59)), isTrue);
    expect(isChristmas2026(DateTime(2026, 12, 24, 23, 59)), isFalse);
    expect(isChristmas2026(DateTime(2026, 12, 26, 0, 1)), isFalse);
    expect(isChristmas2026(DateTime(2025, 12, 25)), isFalse);
    expect(isChristmas2026(DateTime(2027, 12, 25)), isFalse);
  });

  testWidgets('Christmas 2026 auto-triggers only on 2026-12-25 and unwraps fortune', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
      'christmas_2026_auto_shown_v1': true,
    });
    final ledger = await Ledger.load();
    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: beTheme(),
        home: Builder(
          builder: (context) {
            hostContext = context;
            return Home(ledger: ledger);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Reset flag so we can deterministically test the 2026-12-25 trigger below
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('christmas_2026_auto_shown_v1');

    // No visible test buttons or menu entries on normal days
    expect(find.byTooltip('2026 圣诞彩蛋测试'), findsNothing);
    await maybeAutoTriggerChristmas2026(
      hostContext,
      now: DateTime(2026, 12, 11, 10, 0),
    );
    await tester.pump();
    expect(find.text('Merry Christmas!'), findsNothing);

    // Auto-triggers on 2026-12-25
    maybeAutoTriggerChristmas2026(
      hostContext,
      now: DateTime(2026, 12, 25, 9, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Merry Christmas!'), findsOneWidget);
    expect(find.text('拆开 2026 圣诞礼盒'), findsOneWidget);

    await tester.tap(find.text('拆开 2026 圣诞礼盒'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('再抽一签'), findsOneWidget);
    expect(find.text('收下祝福'), findsOneWidget);

    await tester.tap(find.text('再抽一签'));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('收下祝福'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Merry Christmas!'), findsNothing);

    // Does not repeatedly auto-trigger again on the same day
    await maybeAutoTriggerChristmas2026(
      hostContext,
      now: DateTime(2026, 12, 25, 20, 0),
    );
    await tester.pump();
    expect(find.text('Merry Christmas!'), findsNothing);
  });

  testWidgets('WalletPage supports 3D deck styles, 3D card flip, and shuffle', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final ledger = await Ledger.load();
    await ledger.addAccount(
      Account(
        id: 'c1',
        name: '招行信用卡',
        openingCents: -12000,
        kind: 'credit',
        lastFour: '9527',
        expiry: '11/2029',
        creditLimitCents: 5000000,
        statementDay: 5,
        paymentDay: 23,
      ),
    );
    await ledger.addAccount(
      Account(id: 'c2', name: '汇丰扣账卡', openingCents: 88000, currency: 'HKD'),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: beTheme(),
        home: WalletPage(ledger: ledger),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Wallet 叠层'), findsOneWidget);
    await tester.tap(find.text('Wallet 叠层'));
    await tester.pumpAndSettle();
    expect(find.text('3D 滚轮'), findsOneWidget);

    await tester.tap(find.text('3D 滚轮'));
    await tester.pumpAndSettle();
    expect(find.text('扑克扇形'), findsOneWidget);

    await tester.tap(find.text('扑克扇形'));
    await tester.pumpAndSettle();
    expect(find.text('螺旋画廊'), findsOneWidget);

    // Flip 180 degrees to 3D card back
    await tester.tap(find.byTooltip('3D 翻转卡背'));
    await tester.pumpAndSettle();
    expect(find.text('尾号 9527'), findsOneWidget);

    // Shuffle to another card
    await tester.tap(find.byTooltip('随机抽卡'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });
}
