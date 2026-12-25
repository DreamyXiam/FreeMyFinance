import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:free_my_finance/home_widget_bridge.dart';
import 'package:free_my_finance/ledger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('HomeWidgetSnapshot computes monthly totals, budget, and masks hidden balances', () async {
    final ledger = await Ledger.load();
    await ledger.addAccount(
      Account(
        id: 'acc-1',
        name: '微信',
        openingCents: 100000,
        currency: 'CNY',
      ),
    );
    final now = DateTime(2026, 12, 25, 20, 15);
    await ledger.addEntry(
      Entry(
        id: 'e-1',
        accountId: 'acc-1',
        cents: 50000,
        income: true,
        category: '工资',
        note: '兼职',
        date: now,
      ),
    );
    await ledger.addEntry(
      Entry(
        id: 'e-2',
        accountId: 'acc-1',
        cents: 20050,
        income: false,
        category: '餐饮',
        note: '晚餐',
        date: DateTime(2026, 12, 24, 19, 0),
      ),
    );
    await ledger.setMonthlyBudget(40000);

    final visible = HomeWidgetSnapshot.fromLedger(
      ledger,
      showBalances: true,
      now: now,
    );
    expect(visible.balanceText, '¥ 1,299.50');
    expect(visible.monthIncomeText, '+¥500.00');
    expect(visible.monthExpenseText, '-¥200.50');
    expect(visible.todayIncomeText, '+¥500.00');
    expect(visible.todayExpenseText, '-¥0.00');
    expect(visible.todayLabel, '12月25日');
    expect(visible.budgetText, '预算剩 ¥199.50');
    expect(visible.budgetOverrun, isFalse);
    expect(visible.monthLabel, '12月');
    expect(visible.bookkeepingDays, 2);
    expect(visible.entryCount, 2);
    expect(visible.updatedAtText, '20:15 更新');

    final masked = HomeWidgetSnapshot.fromLedger(
      ledger,
      showBalances: false,
      now: now,
    );
    expect(masked.balanceText, '¥ ****');
    expect(masked.monthIncomeText, '+¥****');
    expect(masked.monthExpenseText, '-¥****');
    expect(masked.budgetText, '月预算剩余 ****');
    expect(masked.hideBalances, isTrue);

    await ledger.setMonthlyBudget(10000);
    final overrun = HomeWidgetSnapshot.fromLedger(
      ledger,
      showBalances: true,
      now: now,
    );
    expect(overrun.budgetOverrun, isTrue);
    expect(overrun.budgetText, '超支 ¥100.50');
  });

  test('HomeWidgetBridge fails silently without native channel', () async {
    const bridge = HomeWidgetBridge();
    final ledger = await Ledger.load();
    final snapshot = HomeWidgetSnapshot.fromLedger(
      ledger,
      showBalances: true,
      now: DateTime(2026, 12, 25, 9, 5),
    );
    await expectLater(bridge.updateSnapshot(snapshot), completes);
    expect(await bridge.consumeLaunchAction(), isNull);
  });
}
