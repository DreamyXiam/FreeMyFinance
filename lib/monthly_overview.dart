import 'package:flutter/material.dart';

import 'be_ui.dart';
import 'ledger.dart';

class MonthlyOverview extends StatefulWidget {
  final Ledger ledger;
  final String currency;
  final DateTime today;
  final DateTime? selectedDay;
  final ValueChanged<DateTime>? onDaySelected;
  const MonthlyOverview({
    super.key,
    required this.ledger,
    required this.currency,
    required this.today,
    this.selectedDay,
    this.onDaySelected,
  });

  @override
  State<MonthlyOverview> createState() => _MonthlyOverviewState();
}

class _MonthlyOverviewState extends State<MonthlyOverview> {
  late DateTime visibleMonth;
  bool collapsed = false;

  @override
  void initState() {
    super.initState();
    visibleMonth = DateTime(widget.today.year, widget.today.month);
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final first = DateTime(visibleMonth.year, visibleMonth.month);
    final leading = first.weekday - 1;
    final days = DateTime(visibleMonth.year, visibleMonth.month + 1, 0).day;
    final cellCount = ((leading + days + 6) ~/ 7) * 7;
    final accountCurrencies = {
      for (final account in widget.ledger.accounts)
        account.id: account.currency,
    };
    final incomes = <int, int>{};
    final expenses = <int, int>{};
    for (final entry in widget.ledger.entries) {
      if (entry.pending) continue;
      if (entry.transferId.isNotEmpty ||
          accountCurrencies[entry.accountId] != widget.currency ||
          entry.date.year != visibleMonth.year ||
          entry.date.month != visibleMonth.month) {
        continue;
      }
      final target = entry.income ? incomes : expenses;
      target[entry.date.day] = (target[entry.date.day] ?? 0) + entry.cents;
    }
    String money(int cents) => (cents / 100).toStringAsFixed(2);
    Widget dayAmount(int? cents, Color color) => SizedBox(
      height: 13,
      child: cents == null
          ? null
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                money(cents),
                style: TextStyle(
                  color: color,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
    );
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.border),
        boxShadow: [
          BoxShadow(
            color: c.shadow,
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.calendar_month_rounded, size: 18, color: c.accent),
                const SizedBox(width: 8),
                Text(
                  '${visibleMonth.year}/${visibleMonth.month.toString().padLeft(2, '0')}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => collapsed = !collapsed),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      collapsed ? '展开日历' : '收起',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: c.muted,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: const Key('previous-month'),
                  tooltip: '上个月',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(
                    () => visibleMonth = DateTime(
                      visibleMonth.year,
                      visibleMonth.month - 1,
                    ),
                  ),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  key: const Key('next-month'),
                  tooltip: '下个月',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(
                    () => visibleMonth = DateTime(
                      visibleMonth.year,
                      visibleMonth.month + 1,
                    ),
                  ),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            if (!collapsed) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final label in const [
                    '一',
                    '二',
                    '三',
                    '四',
                    '五',
                    '六',
                    '日',
                  ])
                    Expanded(
                      child: Center(
                        child: Text(
                          label,
                          style: TextStyle(
                            color: c.muted,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: cellCount,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: 58,
                ),
                itemBuilder: (context, index) {
                  final date = DateTime(
                    visibleMonth.year,
                    visibleMonth.month,
                    index - leading + 1,
                  );
                  final current = date.month == visibleMonth.month;
                  final isToday =
                      date.year == widget.today.year &&
                      date.month == widget.today.month &&
                      date.day == widget.today.day;
                  final isSelected =
                      widget.selectedDay != null &&
                      date.year == widget.selectedDay!.year &&
                      date.month == widget.selectedDay!.month &&
                      date.day == widget.selectedDay!.day;
                  return InkWell(
                    key: Key(
                      'calendar-day-${date.year}-${date.month}-${date.day}',
                    ),
                    onTap: widget.onDaySelected == null
                        ? null
                        : () => widget.onDaySelected!(date),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      decoration: isSelected
                          ? BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: c.accent, width: 1.3),
                            )
                          : null,
                      padding: const EdgeInsets.only(top: 2),
                      child: Column(
                        children: [
                          Container(
                            width: 28,
                            height: 25,
                            decoration: BoxDecoration(
                              color: isToday ? c.accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              isToday ? '今' : '${date.day}',
                              style: TextStyle(
                                color: isToday
                                    ? Colors.white
                                    : isSelected
                                    ? c.accent
                                    : current
                                    ? c.ink
                                    : c.muted.withValues(alpha: 0.4),
                                fontWeight: isToday || isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          if (current) ...[
                            dayAmount(incomes[date.day], c.success),
                            dayAmount(
                              expenses[date.day],
                              const Color(0xFFEA795D),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    '● 收入',
                    style: TextStyle(
                      color: c.success,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 16),
                  const Text(
                    '● 支出',
                    style: TextStyle(
                      color: Color(0xFFEA795D),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '点击日期可筛选当日账单',
                    style: TextStyle(color: c.muted, fontSize: 11),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
