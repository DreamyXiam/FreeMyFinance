import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:free_my_finance/ledger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('computeNextRecurringDate respects monthly, quarterly, yearly intervals and clamps short months', () {
    expect(
      computeNextRecurringDate(
        start: DateTime(2026, 12, 26),
        day: 15,
        frequency: 'monthly',
      ),
      DateTime(2027, 1, 15),
    );
    expect(
      computeNextRecurringDate(
        start: DateTime(2026, 12, 26),
        day: 15,
        frequency: 'quarterly',
      ),
      DateTime(2027, 3, 15),
    );
    expect(
      computeNextRecurringDate(
        start: DateTime(2026, 12, 26),
        day: 15,
        frequency: 'yearly',
      ),
      DateTime(2027, 12, 15),
    );
    expect(
      computeNextRecurringDate(
        start: DateTime(2026, 1, 31),
        day: 31,
        frequency: 'monthly',
      ),
      DateTime(2026, 1, 31),
    );
    expect(
      computeNextRecurringDate(
        start: DateTime(2026, 2, 1),
        day: 31,
        frequency: 'monthly',
      ),
      DateTime(2026, 2, 28),
    );
    expect(
      computeNextRecurringDate(
        start: DateTime(2028, 2, 1),
        day: 31,
        frequency: 'monthly',
      ),
      DateTime(2028, 2, 29),
    );
  });

  test('Recurring normalizes timestamps to pure calendar dates and advances weekly without drift', () {
    final r = Recurring(
      id: 'r-1',
      accountId: 'a-1',
      cents: 1000,
      income: false,
      category: '订阅',
      note: '周卡',
      day: 25,
      startDate: DateTime(2026, 12, 25, 14, 30, 59),
      nextDate: DateTime(2026, 12, 25, 0, 0, 0),
      endDate: DateTime(2027, 1, 1, 23, 59, 59),
      frequency: 'weekly',
    );
    expect(r.startDate, DateTime(2026, 12, 25));
    expect(r.nextDate, DateTime(2026, 12, 25));
    expect(r.endDate, DateTime(2027, 1, 1));
    expect(r.isExpired, isFalse);

    final next = r.advance();
    expect(next.nextDate, DateTime(2027, 1, 1));
    expect(next.isExpired, isFalse);

    final pastEnd = next.advance();
    expect(pastEnd.nextDate, DateTime(2027, 1, 8));
    expect(pastEnd.isExpired, isTrue);
  });

  test('Ledger supports updateRecurring, idempotent applyRecurring, and stops at endDate', () async {
    final ledger = await Ledger.load();
    await ledger.addAccount(Account(id: 'a-1', name: '微信', openingCents: 100000));

    final rule = Recurring(
      id: 'r-sub',
      accountId: 'a-1',
      cents: 2500,
      income: false,
      category: '订阅',
      note: '云盘',
      day: 31,
      startDate: DateTime(2026, 1, 31, 18, 0),
      nextDate: DateTime(2026, 1, 31, 0, 0),
      endDate: DateTime(2026, 3, 31),
      frequency: 'monthly',
    );
    await ledger.addRecurring(rule);

    // Update amount and note
    await ledger.updateRecurring(
      Recurring(
        id: 'r-sub',
        accountId: 'a-1',
        cents: 3000,
        income: false,
        category: '订阅',
        note: '云盘Pro',
        day: 31,
        startDate: DateTime(2026, 1, 31),
        nextDate: DateTime(2026, 1, 31),
        endDate: DateTime(2026, 3, 31),
        frequency: 'monthly',
      ),
    );
    expect(ledger.recurring.single.cents, 3000);
    expect(ledger.recurring.single.note, '云盘Pro');

    // Apply up to April 2026 -> generates Jan 31, Feb 28, Mar 31 only (3 bills)
    final generated = await ledger.applyRecurring(DateTime(2026, 4, 15));
    expect(generated, 3);
    expect(ledger.entries.map((e) => e.date).toList(), [
      DateTime(2026, 1, 31),
      DateTime(2026, 2, 28),
      DateTime(2026, 3, 31),
    ]);
    expect(ledger.recurring.single.isExpired, isTrue);

    // Re-running applyRecurring is strictly idempotent
    final again = await ledger.applyRecurring(DateTime(2026, 5, 1));
    expect(again, 0);
    expect(ledger.entries.length, 3);
  });
}
