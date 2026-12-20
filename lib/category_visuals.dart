import 'package:flutter/material.dart';

class CategoryVisual {
  final IconData icon;
  final Color foreground;
  final Color background;

  const CategoryVisual({
    required this.icon,
    required this.foreground,
    required this.background,
  });
}

class _PaletteSeed {
  final Color lightFg;
  final Color lightBg;
  final Color darkFg;
  final Color darkBg;
  const _PaletteSeed(this.lightFg, this.lightBg, this.darkFg, this.darkBg);

  CategoryVisual toVisual(IconData icon, {required bool isDark}) =>
      CategoryVisual(
        icon: icon,
        foreground: isDark ? darkFg : lightFg,
        background: isDark ? darkBg : lightBg,
      );
}

class CategoryVisuals {
  static const _coral = _PaletteSeed(
    Color(0xFFE0533C),
    Color(0xFFFFECE8),
    Color(0xFFFF8B78),
    Color(0xFF3B1F1C),
  );
  static const _amber = _PaletteSeed(
    Color(0xFFD97706),
    Color(0xFFFEF3C7),
    Color(0xFFFBBF24),
    Color(0xFF382A14),
  );
  static const _mint = _PaletteSeed(
    Color(0xFF139A90),
    Color(0xFFE2F8F6),
    Color(0xFF4FD8CE),
    Color(0xFF133332),
  );
  static const _sky = _PaletteSeed(
    Color(0xFF0284C7),
    Color(0xFFE0F2FE),
    Color(0xFF38BDF8),
    Color(0xFF132A3E),
  );
  static const _violet = _PaletteSeed(
    Color(0xFF7C3AED),
    Color(0xFFEDE9FE),
    Color(0xFFA78BFA),
    Color(0xFF271B42),
  );
  static const _pink = _PaletteSeed(
    Color(0xFFDB2777),
    Color(0xFFFCE7F3),
    Color(0xFFF472B6),
    Color(0xFF3A1A2D),
  );
  static const _emerald = _PaletteSeed(
    Color(0xFF059669),
    Color(0xFFD1FAE5),
    Color(0xFF34D399),
    Color(0xFF113226),
  );
  static const _indigo = _PaletteSeed(
    Color(0xFF4F46E5),
    Color(0xFFE0E7FF),
    Color(0xFF818CF8),
    Color(0xFF1E2046),
  );

  static const _fallbackPalettes = [
    _mint,
    _coral,
    _sky,
    _violet,
    _amber,
    _pink,
    _indigo,
    _emerald,
  ];

  static CategoryVisual resolve(
    String category, {
    required bool income,
    required bool isDark,
  }) {
    final c = category.trim();

    if (c.contains('转') && (c.contains('账') || c.contains('入') || c.contains('出'))) {
      return _sky.toVisual(Icons.swap_horiz_rounded, isDark: isDark);
    }

    if (income) {
      if (c.contains('工资') || c.contains('薪')) {
        return _emerald.toVisual(Icons.payments_outlined, isDark: isDark);
      }
      if (c.contains('奖') || c.contains('绩效') || c.contains('补贴')) {
        return _amber.toVisual(Icons.workspace_premium_outlined, isDark: isDark);
      }
      if (c.contains('红包') || c.contains('礼')) {
        return _coral.toVisual(Icons.redeem_rounded, isDark: isDark);
      }
      if (c.contains('理财') || c.contains('分红') || c.contains('利息') || c.contains('股')) {
        return _mint.toVisual(Icons.trending_up_rounded, isDark: isDark);
      }
      if (c.contains('兼职') || c.contains('副业') || c.contains('稿费')) {
        return _violet.toVisual(Icons.laptop_mac_rounded, isDark: isDark);
      }
      if (c.contains('报销') || c.contains('退')) {
        return _sky.toVisual(Icons.assignment_return_outlined, isDark: isDark);
      }
      return _emerald.toVisual(Icons.savings_outlined, isDark: isDark);
    }

    // Expense matching
    if (c.contains('奶茶') || c.contains('咖啡') || c.contains('饮品') || c.contains('饮料')) {
      return _amber.toVisual(Icons.local_cafe_outlined, isDark: isDark);
    }
    if (c.contains('餐') || c.contains('饭') || c.contains('外卖') || c.contains('食') || c.contains('火锅')) {
      return _coral.toVisual(Icons.restaurant_rounded, isDark: isDark);
    }
    if (c.contains('果') || c.contains('零食') || c.contains('甜')) {
      return _pink.toVisual(Icons.icecream_outlined, isDark: isDark);
    }
    if (c.contains('购') || c.contains('超市') || c.contains('日用') || c.contains('网购')) {
      return _pink.toVisual(Icons.shopping_bag_outlined, isDark: isDark);
    }
    if (c.contains('衣') || c.contains('服') || c.contains('鞋') || c.contains('美妆') || c.contains('护肤')) {
      return _violet.toVisual(Icons.checkroom_rounded, isDark: isDark);
    }
    if (c.contains('交通') || c.contains('地铁') || c.contains('公交') || c.contains('打车') || c.contains('高铁') || c.contains('油')) {
      return _sky.toVisual(Icons.directions_transit_outlined, isDark: isDark);
    }
    if (c.contains('住') || c.contains('房') || c.contains('物业') || c.contains('水电') || c.contains('宽带')) {
      return _indigo.toVisual(Icons.home_outlined, isDark: isDark);
    }
    if (c.contains('娱') || c.contains('电影') || c.contains('游戏') || c.contains('会员') || c.contains('订阅')) {
      return _violet.toVisual(Icons.sports_esports_outlined, isDark: isDark);
    }
    if (c.contains('医') || c.contains('药') || c.contains('体检')) {
      return _mint.toVisual(Icons.medical_services_outlined, isDark: isDark);
    }
    if (c.contains('学') || c.contains('书') || c.contains('课') || c.contains('考') || c.contains('教育')) {
      return _sky.toVisual(Icons.menu_book_rounded, isDark: isDark);
    }
    if (c.contains('数码') || c.contains('电子') || c.contains('电脑') || c.contains('手机')) {
      return _indigo.toVisual(Icons.devices_rounded, isDark: isDark);
    }
    if (c.contains('运动') || c.contains('健身') || c.contains('球')) {
      return _emerald.toVisual(Icons.fitness_center_rounded, isDark: isDark);
    }
    if (c.contains('旅') || c.contains('酒店') || c.contains('机票')) {
      return _mint.toVisual(Icons.flight_takeoff_rounded, isDark: isDark);
    }
    if (c.contains('红包') || c.contains('人情') || c.contains('礼物')) {
      return _coral.toVisual(Icons.card_giftcard_rounded, isDark: isDark);
    }
    if (c.contains('话费') || c.contains('通讯') || c.contains('流量')) {
      return _sky.toVisual(Icons.wifi_rounded, isDark: isDark);
    }
    if (c.contains('宠') || c.contains('猫') || c.contains('狗')) {
      return _amber.toVisual(Icons.pets_rounded, isDark: isDark);
    }

    // Deterministic colorful fallback for custom categories
    var hash = 0;
    for (final unit in c.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final seed = _fallbackPalettes[hash % _fallbackPalettes.length];
    return seed.toVisual(Icons.local_offer_outlined, isDark: isDark);
  }
}
