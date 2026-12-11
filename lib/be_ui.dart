import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Flutter implementation of the visual and motion principles in beUI.
const beBackground = Color(0xfffafafa);
const beSurface = Color(0xfff5f5f5);
const beInk = Color(0xff242424);
const beMuted = Color(0xff737373);
const beBorder = Color(0xffe9e9e9);
const beBlue = Color(0xff0285f7);
const beSuccess = Color(0xff189c71);

class BeColors {
  final Color background;
  final Color card;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color border;
  final Color accent;
  final Color accentSoft;
  final Color success;
  final Color successSoft;
  final Color danger;
  final Color shadow;
  final bool isDark;

  const BeColors({
    required this.background,
    required this.card,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.border,
    required this.accent,
    required this.accentSoft,
    required this.success,
    required this.successSoft,
    required this.danger,
    required this.shadow,
    required this.isDark,
  });

  static const light = BeColors(
    background: beBackground,
    card: Colors.white,
    surface: beSurface,
    ink: beInk,
    muted: beMuted,
    border: beBorder,
    accent: beBlue,
    accentSoft: Color(0xffeaf4ff),
    success: beSuccess,
    successSoft: Color(0xffe7f5ef),
    danger: Color(0xffdc4b4b),
    shadow: Color(0x0a000000),
    isDark: false,
  );

  static const dark = BeColors(
    background: Color(0xff101216),
    card: Color(0xff181b21),
    surface: Color(0xff22262f),
    ink: Color(0xfff2f4f8),
    muted: Color(0xff9ca3af),
    border: Color(0xff2b303b),
    accent: Color(0xff3b9eff),
    accentSoft: Color(0xff162a42),
    success: Color(0xff2cc896),
    successSoft: Color(0xff133127),
    danger: Color(0xfff06a6a),
    shadow: Color(0x33000000),
    isDark: true,
  );

  static BeColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData beTheme() => _buildBeTheme(BeColors.light);

ThemeData beDarkTheme() => _buildBeTheme(BeColors.dark);

ThemeData _buildBeTheme(BeColors c) {
  final scheme = c.isDark
      ? ColorScheme.dark(
          primary: c.accent,
          onPrimary: Colors.white,
          surface: c.card,
          onSurface: c.ink,
          secondary: c.ink,
          onSecondary: c.background,
          error: c.danger,
        )
      : ColorScheme.light(
          primary: c.accent,
          onPrimary: Colors.white,
          surface: c.card,
          onSurface: c.ink,
          secondary: c.ink,
          onSecondary: Colors.white,
          error: c.danger,
        );
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: c.border),
  );
  final overlayStyle = c.isDark
      ? SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: c.background,
          systemNavigationBarIconBrightness: Brightness.light,
        )
      : SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: c.background,
          systemNavigationBarIconBrightness: Brightness.dark,
        );
  return ThemeData(
    useMaterial3: true,
    brightness: c.isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.background,
    fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC'],
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      foregroundColor: c.ink,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: overlayStyle,
      centerTitle: false,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: c.ink,
        letterSpacing: -.4,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.border),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      dragHandleColor: c.isDark
          ? const Color(0xff4a5160)
          : const Color(0xffc9c9c9),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: outline,
      enabledBorder: outline,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
      labelStyle: TextStyle(color: c.muted),
      hintStyle: TextStyle(
        color: c.isDark ? const Color(0xff6b7280) : const Color(0xffa3a3a3),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 3,
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1),
  );
}

class BeNavigationBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  const BeNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });
  static const labels = ['概览', '账单', '账户', '统计'];
  static const icons = [
    Icons.grid_view_rounded,
    Icons.receipt_long_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.bar_chart_rounded,
  ];
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final colors = BeColors.of(context);
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        height: 64,
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.border),
          boxShadow: [
            BoxShadow(
              color: colors.shadow,
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, c) {
            final width = (c.maxWidth - 8) / 4;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  left: 4 + selectedIndex * width,
                  top: 4,
                  bottom: 4,
                  width: width,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.accentSoft,
                      borderRadius: BorderRadius.circular(17),
                    ),
                  ),
                ),
                Row(
                  children: List.generate(
                    4,
                    (i) => Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == selectedIndex,
                        label: labels[i],
                        onTap: () => onSelected(i),
                        excludeSemantics: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => onSelected(i),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedScale(
                                scale: i == selectedIndex ? 1.08 : 1,
                                duration: reduce
                                    ? Duration.zero
                                    : const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                child: Icon(
                                  icons[i],
                                  size: 21,
                                  color: i == selectedIndex
                                      ? colors.accent
                                      : colors.muted,
                                ),
                              ),
                              const SizedBox(height: 3),
                              AnimatedDefaultTextStyle(
                                duration: reduce
                                    ? Duration.zero
                                    : const Duration(milliseconds: 220),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: i == selectedIndex
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: i == selectedIndex
                                      ? colors.accent
                                      : colors.muted,
                                ),
                                child: Text(labels[i]),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class BeBalanceCard extends StatelessWidget {
  final String currency, balance, income, expense;
  final List<String> currencies;
  final ValueChanged<String> onCurrencyChanged;
  final bool showBalance;
  final VoidCallback? onToggleBalance;
  final String? estimate;
  const BeBalanceCard({
    super.key,
    required this.currency,
    required this.balance,
    required this.income,
    required this.expense,
    required this.currencies,
    required this.onCurrencyChanged,
    this.showBalance = true,
    this.onToggleBalance,
    this.estimate,
  });
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final colors = BeColors.of(context);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.border),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 18,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '账户总余额',
                      style: TextStyle(
                        color: colors.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '仅统计纳入总览的账户',
                      style: TextStyle(color: colors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (onToggleBalance != null)
                IconButton(
                  onPressed: onToggleBalance,
                  tooltip: showBalance ? '隐藏账户余额' : '显示账户余额',
                  icon: Icon(
                    showBalance
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: currency,
                    isDense: true,
                    dropdownColor: colors.card,
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                    ),
                    items: currencies
                        .map(
                          (c) => DropdownMenuItem(
                            value: c,
                            child: Text(
                              c,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) onCurrencyChanged(v);
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AnimatedSwitcher(
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            child: FittedBox(
              key: ValueKey(showBalance ? balance : 'hidden'),
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                showBalance ? balance : '••••••',
                style: TextStyle(
                  fontSize: 34,
                  letterSpacing: -1,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                ),
              ),
            ),
          ),
          if (estimate != null) ...[
            const SizedBox(height: 8),
            Text(
              showBalance ? estimate! : '总余额已隐藏',
              style: TextStyle(color: colors.muted, fontSize: 11),
            ),
          ],
          const SizedBox(height: 22),
          const Divider(height: 1),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _BalanceStat(
                  label: '本月收入',
                  value: income,
                  icon: Icons.south_west_rounded,
                  color: colors.success,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BalanceStat(
                  label: '本月支出',
                  value: expense,
                  icon: Icons.north_east_rounded,
                  color: colors.accent,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BalanceStat extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  const _BalanceStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  @override
  Widget build(BuildContext c) {
    final colors = BeColors.of(c);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color.withValues(alpha: colors.isDark ? .18 : .09),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 16),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: colors.muted, fontSize: 11)),
              const SizedBox(height: 3),
              FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: TextStyle(
                    color: colors.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Small touch feedback that leaves the child's normal tap and semantics intact.
class BePressFeedback extends StatefulWidget {
  final Widget child;
  const BePressFeedback({super.key, required this.child});
  @override
  State<BePressFeedback> createState() => _BePressFeedbackState();
}

class _BePressFeedbackState extends State<BePressFeedback> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (_) => setState(() => pressed = true),
      onPointerUp: (_) => setState(() => pressed = false),
      onPointerCancel: (_) => setState(() => pressed = false),
      child: AnimatedScale(
        scale: pressed && !reduce ? .96 : 1,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
