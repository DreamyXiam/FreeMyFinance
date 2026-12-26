import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ledger.dart';

class HomeWidgetSnapshot {
  final String balanceText;
  final String monthIncomeText;
  final String monthExpenseText;
  final String todayIncomeText;
  final String todayExpenseText;
  final String todayLabel;
  final String budgetText;
  final bool budgetOverrun;
  final int budgetProgress;
  final String monthLabel;
  final int bookkeepingDays;
  final int entryCount;
  final bool hideBalances;
  final String updatedAtText;

  const HomeWidgetSnapshot({
    required this.balanceText,
    required this.monthIncomeText,
    required this.monthExpenseText,
    required this.todayIncomeText,
    required this.todayExpenseText,
    required this.todayLabel,
    required this.budgetText,
    required this.budgetOverrun,
    required this.budgetProgress,
    required this.monthLabel,
    required this.bookkeepingDays,
    required this.entryCount,
    required this.hideBalances,
    required this.updatedAtText,
  });

  static String _symbol(String currency) => switch (currency) {
    'HKD' => 'HK\$',
    'USD' => '\$',
    'EUR' => '€',
    'GBP' => '£',
    _ => '¥',
  };

  static String _formatCents(int cents) {
    final abs = cents.abs();
    final whole = (abs ~/ 100).toString();
    final frac = (abs % 100).toString().padLeft(2, '0');
    final buf = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) {
        buf.write(',');
      }
      buf.write(whole[i]);
    }
    final sign = cents < 0 ? '-' : '';
    return '$sign$buf.$frac';
  }

  factory HomeWidgetSnapshot.fromLedger(
    Ledger ledger, {
    required bool showBalances,
    String currency = 'CNY',
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final sym = _symbol(currency);

    final int totalCents;
    if (currency == 'CNY') {
      final estimated = ledger.estimatedCnyCents();
      if (estimated != null) {
        totalCents = estimated;
      } else {
        totalCents = ledger.accounts
            .where((a) => a.currency == 'CNY' && a.includeInNetWorth)
            .fold(0, (sum, a) => sum + ledger.balance(a.id));
      }
    } else {
      totalCents = ledger.accounts
          .where((a) => a.currency == currency && a.includeInNetWorth)
          .fold(0, (sum, a) => sum + ledger.balance(a.id));
    }

    final incomeCents = ledger.incomeFor(current, currency: currency);
    final expenseCents = ledger.expenseFor(current, currency: currency);
    final accountCurrencies = {
      for (final a in ledger.accounts) a.id: a.currency,
    };
    var todayIncomeCents = 0;
    var todayExpenseCents = 0;
    for (final entry in ledger.entries) {
      if (entry.pending || entry.transferId.isNotEmpty) continue;
      if (accountCurrencies[entry.accountId] != currency) continue;
      if (entry.date.year == current.year &&
          entry.date.month == current.month &&
          entry.date.day == current.day) {
        if (entry.income) {
          todayIncomeCents += entry.cents;
        } else {
          todayExpenseCents += entry.cents;
        }
      }
    }
    final budgetCents = ledger.monthlyBudgetCents;
    final budgetOverrun = budgetCents > 0 && expenseCents > budgetCents;
    final budgetProgress = budgetCents <= 0
        ? 0
        : ((expenseCents * 100) ~/ budgetCents).clamp(0, 100);

    final String budgetText;
    if (budgetCents <= 0) {
      budgetText = '未设月预算';
    } else if (!showBalances) {
      budgetText = budgetOverrun ? '月预算已超支' : '月预算剩余 ****';
    } else {
      final remain = budgetCents - expenseCents;
      budgetText = remain >= 0
          ? '预算剩 $sym${_formatCents(remain)}'
          : '超支 $sym${_formatCents(-remain)}';
    }

    final dayKeys = <String>{};
    for (final entry in ledger.entries) {
      if (entry.pending) continue;
      dayKeys.add(
        '${entry.date.year}-${entry.date.month}-${entry.date.day}',
      );
    }

    final hh = current.hour.toString().padLeft(2, '0');
    final mm = current.minute.toString().padLeft(2, '0');

    return HomeWidgetSnapshot(
      balanceText: showBalances ? '$sym ${_formatCents(totalCents)}' : '$sym ****',
      monthIncomeText:
          showBalances ? '+$sym${_formatCents(incomeCents)}' : '+$sym****',
      monthExpenseText:
          showBalances ? '-$sym${_formatCents(expenseCents)}' : '-$sym****',
      todayIncomeText:
          showBalances ? '+$sym${_formatCents(todayIncomeCents)}' : '+$sym****',
      todayExpenseText: showBalances
          ? '-$sym${_formatCents(todayExpenseCents)}'
          : '-$sym****',
      todayLabel: '${current.month}月${current.day}日',
      budgetText: budgetText,
      budgetOverrun: budgetOverrun,
      budgetProgress: budgetProgress,
      monthLabel: '${current.month}月',
      bookkeepingDays: dayKeys.length,
      entryCount: ledger.entries.where((e) => !e.pending).length,
      hideBalances: !showBalances,
      updatedAtText: '$hh:$mm 更新',
    );
  }

  Map<String, Object> toMap() => {
    'balanceText': balanceText,
    'monthIncomeText': monthIncomeText,
    'monthExpenseText': monthExpenseText,
    'todayIncomeText': todayIncomeText,
    'todayExpenseText': todayExpenseText,
    'todayLabel': todayLabel,
    'budgetText': budgetText,
    'budgetOverrun': budgetOverrun,
    'budgetProgress': budgetProgress,
    'monthLabel': monthLabel,
    'bookkeepingDays': bookkeepingDays,
    'entryCount': entryCount,
    'hideBalances': hideBalances,
    'updatedAtText': updatedAtText,
  };
}

class HomeWidgetBridge {
  static const channelName = 'org.freemyfinance.free_my_finance/home_widget';
  final MethodChannel _channel;

  const HomeWidgetBridge({
    this._channel = const MethodChannel(channelName),
  });

  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void setLaunchActionHandler(void Function(String action) onAction) {
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWidgetAction' && call.arguments is String) {
        final action = (call.arguments as String).trim().toLowerCase();
        if (action.isNotEmpty) {
          onAction(action);
        }
      }
    });
  }

  Future<String?> consumeLaunchAction() async {
    if (!isSupported) return null;
    try {
      final raw = await _channel.invokeMethod<String>('consumeLaunchAction');
      final action = raw?.trim().toLowerCase();
      return (action == null || action.isEmpty) ? null : action;
    } catch (_) {
      return null;
    }
  }

  Future<void> updateSnapshot(HomeWidgetSnapshot snapshot) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('updateSnapshot', snapshot.toMap());
    } catch (_) {
      // Widget updates are best-effort and must never interrupt the ledger UI.
    }
  }
}
