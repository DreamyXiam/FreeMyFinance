import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Flutter implementation of the visual and motion principles in beUI.
const beBackground = Color(0xfff8fbfb);
const beSurface = Color(0xfff1f6f6);
const beInk = Color(0xff1e262b);
const beMuted = Color(0xff6c7880);
const beBorder = Color(0xffe4ecec);
const beBlue = Color(0xff23a99f);
const beMikuTeal = Color(0xff39c5bb);
const beSuccess = Color(0xff189c71);

enum BeSkin {
  mint('mint', '清透薄荷（默认）', '呼应 #39C5BB 主题色，清爽年轻', Color(0xFF39C5BB)),
  classic('classic', '晴空深海', '经典沉稳蓝，清爽利落', Color(0xFF0285F7)),
  peach('peach', '蜜桃珊瑚', '温暖多巴胺粉橘色调', Color(0xFFF26B5B)),
  violet('violet', '星夜紫罗', '灵动电光紫，深色模式尤佳', Color(0xFF7C5CFA));

  final String key;
  final String title;
  final String subtitle;
  final Color preview;
  const BeSkin(this.key, this.title, this.subtitle, this.preview);

  static BeSkin fromKey(String? raw) => BeSkin.values.firstWhere(
    (s) => s.key == raw,
    orElse: () => BeSkin.mint,
  );
}

class BeColors extends ThemeExtension<BeColors> {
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

  static BeColors forSkin(BeSkin skin, {required bool isDark}) {
    if (isDark) {
      return switch (skin) {
        BeSkin.mint => const BeColors(
          background: Color(0xff101216),
          card: Color(0xff171d20),
          surface: Color(0xff1f282c),
          ink: Color(0xfff1f7f7),
          muted: Color(0xff94a3a8),
          border: Color(0xff273338),
          accent: Color(0xff39c5bb),
          accentSoft: Color(0xff143332),
          success: Color(0xff2cc896),
          successSoft: Color(0xff133127),
          danger: Color(0xfff06a6a),
          shadow: Color(0x33000000),
          isDark: true,
        ),
        BeSkin.classic => dark,
        BeSkin.peach => const BeColors(
          background: Color(0xff141113),
          card: Color(0xff1e191c),
          surface: Color(0xff292226),
          ink: Color(0xfffaf3f3),
          muted: Color(0xffa8999e),
          border: Color(0xff362c31),
          accent: Color(0xffff7e6b),
          accentSoft: Color(0xff3a201e),
          success: Color(0xff2cc896),
          successSoft: Color(0xff133127),
          danger: Color(0xfff06a6a),
          shadow: Color(0x33000000),
          isDark: true,
        ),
        BeSkin.violet => const BeColors(
          background: Color(0xff101018),
          card: Color(0xff181824),
          surface: Color(0xff222233),
          ink: Color(0xfff4f3fa),
          muted: Color(0xff9c9ab0),
          border: Color(0xff2d2d42),
          accent: Color(0xff957bff),
          accentSoft: Color(0xff231e42),
          success: Color(0xff2cc896),
          successSoft: Color(0xff133127),
          danger: Color(0xfff06a6a),
          shadow: Color(0x33000000),
          isDark: true,
        ),
      };
    }
    return switch (skin) {
      BeSkin.mint => const BeColors(
        background: Color(0xfff6fbfa),
        card: Colors.white,
        surface: Color(0xffedf6f5),
        ink: Color(0xff1b2728),
        muted: Color(0xff687a7c),
        border: Color(0xffdfeceb),
        accent: Color(0xff1fa89e),
        accentSoft: Color(0xffe1f7f5),
        success: beSuccess,
        successSoft: Color(0xffe7f5ef),
        danger: Color(0xffdc4b4b),
        shadow: Color(0x0a0d3b38),
        isDark: false,
      ),
      BeSkin.classic => light,
      BeSkin.peach => const BeColors(
        background: Color(0xfffff9f8),
        card: Colors.white,
        surface: Color(0xfffcf1ee),
        ink: Color(0xff2b1f1e),
        muted: Color(0xff7d6b69),
        border: Color(0xfff2e2df),
        accent: Color(0xffe85d4a),
        accentSoft: Color(0xffffeae6),
        success: beSuccess,
        successSoft: Color(0xffe7f5ef),
        danger: Color(0xffdc4b4b),
        shadow: Color(0x0a3b140d),
        isDark: false,
      ),
      BeSkin.violet => const BeColors(
        background: Color(0xfff9f8fe),
        card: Colors.white,
        surface: Color(0xfff1effb),
        ink: Color(0xff201d30),
        muted: Color(0xff6f6b85),
        border: Color(0xffe5e2f5),
        accent: Color(0xff6d4aff),
        accentSoft: Color(0xffece8ff),
        success: beSuccess,
        successSoft: Color(0xffe7f5ef),
        danger: Color(0xffdc4b4b),
        shadow: Color(0x0a1c0d3b),
        isDark: false,
      ),
    };
  }

  static const light = BeColors(
    background: Color(0xfffafafa),
    card: Colors.white,
    surface: Color(0xfff5f5f5),
    ink: Color(0xff242424),
    muted: Color(0xff737373),
    border: Color(0xffe9e9e9),
    accent: Color(0xff0285f7),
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

  static BeColors of(BuildContext context) {
    final ext = Theme.of(context).extension<BeColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  BeColors copyWith({
    Color? background,
    Color? card,
    Color? surface,
    Color? ink,
    Color? muted,
    Color? border,
    Color? accent,
    Color? accentSoft,
    Color? success,
    Color? successSoft,
    Color? danger,
    Color? shadow,
    bool? isDark,
  }) => BeColors(
    background: background ?? this.background,
    card: card ?? this.card,
    surface: surface ?? this.surface,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    border: border ?? this.border,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    success: success ?? this.success,
    successSoft: successSoft ?? this.successSoft,
    danger: danger ?? this.danger,
    shadow: shadow ?? this.shadow,
    isDark: isDark ?? this.isDark,
  );

  @override
  BeColors lerp(ThemeExtension<BeColors>? other, double t) {
    if (other is! BeColors) return this;
    return BeColors(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      border: Color.lerp(border, other.border, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

ThemeData beTheme([BeSkin skin = BeSkin.mint]) =>
    _buildBeTheme(BeColors.forSkin(skin, isDark: false));

ThemeData beDarkTheme([BeSkin skin = BeSkin.mint]) =>
    _buildBeTheme(BeColors.forSkin(skin, isDark: true));

ThemeData _buildBeTheme(BeColors c) {
  final scheme = c.isDark
      ? ColorScheme.dark(
          primary: c.accent,
          onPrimary: Colors.white,
          surface: c.card,
          onSurface: c.ink,
          secondary: c.accent,
          onSecondary: Colors.white,
          error: c.danger,
        )
      : ColorScheme.light(
          primary: c.accent,
          onPrimary: Colors.white,
          surface: c.card,
          onSurface: c.ink,
          secondary: c.accent,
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
    extensions: <ThemeExtension<dynamic>>[c],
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
  static const labels = ['概览', '账户', '统计'];
  static const icons = [
    Icons.space_dashboard_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.pie_chart_outline_rounded,
  ];
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final colors = BeColors.of(context);
    return SafeArea(
      top: false,
      child: Align(
        heightFactor: 1,
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            height: 60,
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: colors.border),
              boxShadow: [
                BoxShadow(
                  color: colors.shadow,
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, c) {
                final width = (c.maxWidth - 10) / labels.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      left: 5 + selectedIndex * width,
                      top: 5,
                      bottom: 5,
                      width: width,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.accentSoft,
                          borderRadius: BorderRadius.circular(25),
                        ),
                      ),
                    ),
                    Row(
                      children: List.generate(
                        labels.length,
                        (i) => Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == selectedIndex,
                            label: labels[i],
                            onTap: () => onSelected(i),
                            excludeSemantics: true,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(25),
                              onTap: () => onSelected(i),
                              child: Center(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedScale(
                                      scale: i == selectedIndex ? 1.08 : 1,
                                      duration: reduce
                                          ? Duration.zero
                                          : const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      child: Icon(
                                        icons[i],
                                        size: 19,
                                        color: i == selectedIndex
                                            ? colors.accent
                                            : colors.muted,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    AnimatedDefaultTextStyle(
                                      duration: reduce
                                          ? Duration.zero
                                          : const Duration(milliseconds: 220),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: i == selectedIndex
                                            ? FontWeight.w800
                                            : FontWeight.w600,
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
                    ),
                  ],
                );
              },
            ),
          ),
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
  final String? budgetHint;
  final bool budgetOverrun;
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
    this.budgetHint,
    this.budgetOverrun = false,
  });
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final colors = BeColors.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.border),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -36,
            top: -42,
            child: IgnorePointer(
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      colors.accent.withValues(
                        alpha: colors.isDark ? 0.20 : 0.14,
                      ),
                      colors.accent.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.accentSoft,
                        borderRadius: BorderRadius.circular(12),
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
                const SizedBox(height: 20),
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
                  const SizedBox(height: 6),
                  Text(
                    showBalance ? estimate! : '总余额已隐藏',
                    style: TextStyle(color: colors.muted, fontSize: 11),
                  ),
                ],
                if (budgetHint != null && showBalance) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: budgetOverrun
                          ? colors.danger.withValues(alpha: 0.12)
                          : colors.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          budgetOverrun
                              ? Icons.warning_amber_rounded
                              : Icons.auto_awesome_rounded,
                          size: 14,
                          color: budgetOverrun ? colors.danger : colors.accent,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            budgetHint!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: budgetOverrun
                                  ? colors.danger
                                  : colors.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: colors.successSoft.withValues(
                            alpha: colors.isDark ? 0.55 : 0.75,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: _BalanceStat(
                          label: '本月收入',
                          value: income,
                          icon: Icons.south_west_rounded,
                          color: colors.success,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: _BalanceStat(
                          label: '本月支出',
                          value: expense,
                          icon: Icons.north_east_rounded,
                          color: colors.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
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
