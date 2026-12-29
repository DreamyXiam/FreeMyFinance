import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/be_ui.dart';
import 'package:free_my_finance/new_year_easter_egg.dart';
import 'package:free_my_finance/spring_festival_easter_egg.dart';
import 'package:free_my_finance/ledger.dart';
import 'package:free_my_finance/main.dart';
import 'package:free_my_finance/wallet.dart';

void main() {
  test('isNewYear2027 triggers strictly on 2027-01-01', () {
    expect(isNewYear2027(DateTime(2027, 1, 1, 0, 0)), isTrue);
    expect(isNewYear2027(DateTime(2027, 1, 1, 23, 59)), isTrue);
    expect(isNewYear2027(DateTime(2026, 12, 31, 23, 59)), isFalse);
    expect(isNewYear2027(DateTime(2027, 1, 2, 0, 1)), isFalse);
    expect(isNewYear2027(DateTime(2026, 1, 1)), isFalse);
    expect(isNewYear2027(DateTime(2028, 1, 1)), isFalse);
  });

  testWidgets('New Year 2027 auto-triggers only on 2027-01-01 and opens packet', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
      'new_year_2027_auto_shown_v1': true,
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

    // Reset flag so we can deterministically test the 2027-01-01 trigger below
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('new_year_2027_auto_shown_v1');

    await maybeAutoTriggerNewYear2027(
      hostContext,
      now: DateTime(2026, 12, 29, 10, 0),
    );
    await tester.pump();
    expect(find.text('Happy New Year 2027!'), findsNothing);

    // Auto-triggers on 2027-01-01
    maybeAutoTriggerNewYear2027(
      hostContext,
      now: DateTime(2027, 1, 1, 9, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Happy New Year 2027!'), findsOneWidget);
    expect(find.text('拆开 2027 元旦福袋'), findsOneWidget);

    await tester.tap(find.text('拆开 2027 元旦福袋'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('再抽一签'), findsOneWidget);
    expect(find.text('收下祝福'), findsOneWidget);

    await tester.tap(find.text('再抽一签'));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('收下祝福'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Happy New Year 2027!'), findsNothing);

    // Does not repeatedly auto-trigger again on the same day
    await maybeAutoTriggerNewYear2027(
      hostContext,
      now: DateTime(2027, 1, 1, 20, 0),
    );
    await tester.pump();
    expect(find.text('Happy New Year 2027!'), findsNothing);
  });

  test('isSpringFestival2027 triggers strictly on 2027-02-06', () {
    expect(isSpringFestival2027(DateTime(2027, 2, 6, 0, 0)), isTrue);
    expect(isSpringFestival2027(DateTime(2027, 2, 6, 23, 59)), isTrue);
    expect(isSpringFestival2027(DateTime(2027, 2, 5, 23, 59)), isFalse);
    expect(isSpringFestival2027(DateTime(2027, 2, 7, 0, 1)), isFalse);
    expect(isSpringFestival2027(DateTime(2026, 2, 6)), isFalse);
    expect(isSpringFestival2027(DateTime(2028, 2, 6)), isFalse);
  });

  testWidgets('Spring Festival 2027 auto-triggers only on 2027-02-06 and opens red packet', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
      'new_year_2027_auto_shown_v1': true,
      'spring_festival_2027_auto_shown_v1': true,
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

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('spring_festival_2027_auto_shown_v1');

    await maybeAutoTriggerSpringFestival2027(
      hostContext,
      now: DateTime(2027, 2, 5, 20, 0),
    );
    await tester.pump();
    expect(find.text('新春快乐 · 恭喜发财'), findsNothing);

    maybeAutoTriggerSpringFestival2027(
      hostContext,
      now: DateTime(2027, 2, 6, 9, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('新春快乐 · 恭喜发财'), findsOneWidget);
    expect(find.text('拆开 2027 新春祝福'), findsOneWidget);

    await tester.tap(find.text('拆开 2027 新春祝福'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('再抽一签'), findsOneWidget);
    expect(find.text('收下祝福'), findsOneWidget);

    await tester.tap(find.text('收下祝福'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('新春快乐 · 恭喜发财'), findsNothing);

    await maybeAutoTriggerSpringFestival2027(
      hostContext,
      now: DateTime(2027, 2, 6, 21, 0),
    );
    await tester.pump();
    expect(find.text('新春快乐 · 恭喜发财'), findsNothing);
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
