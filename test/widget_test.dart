import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:free_my_finance/main.dart';
import 'package:free_my_finance/ledger.dart';

void main() {
  testWidgets('create account and expense updates the balance', (tester) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '99.0.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
        'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
    });
    await tester.pumpWidget(const FinanceApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('${DateTime.now().year}/'), findsWidgets);
    expect(find.byTooltip('添加账户'), findsNothing);
    await tester.tap(find.text('账户').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('储蓄卡'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '账户名称'), '我的银行卡');
    await tester.enterText(
      find.widgetWithText(TextFormField, '初始余额（可为负）'),
      '100',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('¥ 100.00'), findsOneWidget);
    await tester.tap(find.text('记一笔'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '金额'), '12.50');
    await tester.ensureVisible(find.text('保存账单'));
    await tester.tap(find.text('保存账单'));
    await tester.pumpAndSettle();
    expect(find.text('¥ 87.50'), findsOneWidget);
    expect((await Ledger.load()).entries.single.category, '餐饮');
  });
  test('amount parsing uses exact cents', () {
    expect(parseAmount('12.3'), 1230);
    expect(parseAmount('0.01'), 1);
    expect(parseAmount('1.001'), isNull);
    expect(parseSignedAmount('-12.30'), -1230);
  });
}
