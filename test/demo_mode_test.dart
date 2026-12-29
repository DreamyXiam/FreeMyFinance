import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/be_ui.dart';
import 'package:free_my_finance/demo_mode.dart';
import 'package:free_my_finance/ledger.dart';
import 'package:free_my_finance/main.dart';

void main() {
  test('createDemoLedger is strictly in-memory and never touches SharedPreferences', () async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
        'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
    });
    final real = await Ledger.load();
    await real.addAccount(Account(id: 'real-1', name: '真实账户', openingCents: 50000));

    final prefsBefore = (await SharedPreferences.getInstance()).getString('ledger_v1');

    final demo = createDemoLedger();
    expect(demo.isDemo, isTrue);
    expect(demo.accounts.length, greaterThanOrEqualTo(7));
    expect(
      demo.accounts.where((a) => a.imageUrl.startsWith('https://')).length,
      greaterThanOrEqualTo(5),
    );
    expect(demo.entries.length, greaterThanOrEqualTo(15));
    expect(demo.recurring.isNotEmpty, isTrue);
    expect(demo.aiHistory.isNotEmpty, isTrue);
    expect(demo.estimatedCnyCents(), isNotNull);

    await demo.addEntry(
      Entry(
        id: 'demo-temp',
        accountId: demo.accounts.first.id,
        cents: 9900,
        income: false,
        category: '餐饮',
        note: '演示新增',
        date: DateTime.now(),
      ),
    );
    await demo.deleteEntry('demo-temp');

    final prefsAfter = (await SharedPreferences.getInstance()).getString('ledger_v1');
    expect(prefsAfter, equals(prefsBefore));
  });

  testWidgets('entering and exiting demo mode preserves real ledger data', (tester) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
        'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
    });
    final real = await Ledger.load();
    await real.addAccount(Account(id: 'real-1', name: '我的真实金库', openingCents: 123400));

    await tester.pumpWidget(
      MaterialApp(
        theme: beTheme(),
        home: Home(ledger: real),
      ),
    );
    await tester.pumpAndSettle();

    // Open top-right three-dots 「我的」 page and tap 演示模式
    await tester.tap(find.byTooltip('我的'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('演示模式'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await Scrollable.ensureVisible(tester.element(find.text('演示模式')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('演示模式'));
    await tester.pumpAndSettle();

    expect(find.text('演示模式 · 不影响真实数据'), findsOneWidget);
    expect(find.text('退出演示'), findsOneWidget);

    // Exit demo mode via top AppBar button
    await tester.tap(find.text('退出演示'));
    await tester.pumpAndSettle();

    expect(find.text('演示模式 · 不影响真实数据'), findsNothing);
    expect(find.text('我的财务'), findsOneWidget);
    expect(real.accounts.length, 1);
    expect(real.accounts.first.name, '我的真实金库');
    expect(real.balance('real-1'), 123400);
  });
}
