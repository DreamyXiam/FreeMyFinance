import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kChristmas2026AutoShownKey = 'christmas_2026_auto_shown_v1';

/// Returns true strictly on December 25, 2026 (local time).
bool isChristmas2026(DateTime date) =>
    date.year == 2026 && date.month == 12 && date.day == 25;

/// Checks whether today is 2026-12-25 and auto-triggers the Easter egg once.
Future<void> maybeAutoTriggerChristmas2026(
  BuildContext context, {
  DateTime? now,
}) async {
  final current = now ?? DateTime.now();
  if (!isChristmas2026(current)) return;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_kChristmas2026AutoShownKey) == true) return;
  await prefs.setBool(_kChristmas2026AutoShownKey, true);
  if (!context.mounted) return;
  await showChristmas2026EasterEgg(context);
}

/// Shows the interactive 2026-12-25 Christmas Easter Egg overlay.
Future<void> showChristmas2026EasterEgg(BuildContext context) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭圣诞彩蛋',
    barrierColor: const Color(0xCC071320),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, anim, secondaryAnim) => const _Christmas2026Overlay(),
    transitionBuilder: (ctx, anim, secondaryAnim, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _SnowParticle {
  double x;
  double y;
  final double radius;
  final double speedY;
  final double driftX;
  final double phase;
  final double opacity;
  final bool isGold;

  _SnowParticle({
    required this.x,
    required this.y,
    required this.radius,
    required this.speedY,
    required this.driftX,
    required this.phase,
    required this.opacity,
    this.isGold = false,
  });
}

class _BurstSpark {
  Offset origin;
  double vx;
  double vy;
  double life;
  final Color color;
  final double size;

  _BurstSpark({
    required this.origin,
    required this.vx,
    required this.vy,
    required this.color,
    required this.size,
  }) : life = 1.0;
}

class _Christmas2026Overlay extends StatefulWidget {
  const _Christmas2026Overlay();

  @override
  State<_Christmas2026Overlay> createState() => _Christmas2026OverlayState();
}

class _Christmas2026OverlayState extends State<_Christmas2026Overlay>
    with TickerProviderStateMixin {
  static const List<({String title, String body, String tag})> _fortunes = [
    (
      title: '雪落生金 · 岁末盈余',
      body: '愿你的净资产像冬日瑞雪一样越积越厚，每一笔记录都通向更自由的 2027。',
      tag: '2026 圣诞限定上上签',
    ),
    (
      title: '收支有度 · 温暖常伴',
      body: '把每一分钱花在真正热爱的人与事上，账本里装满热红酒、礼物与稳稳的安全感。',
      tag: '2026 圣诞温暖签',
    ),
    (
      title: '财源滚滚 · 预算常绿',
      body: '像永不褪色的圣诞松柏一样，现金流四季常青，预算执行永远从容不迫。',
      tag: '2026 圣诞常青签',
    ),
    (
      title: '心想事成 · 幸运加倍',
      body: '叮叮当！圣诞老人悄悄给你的储蓄罐施了魔法：冲动消费清零，意外惊喜翻倍！',
      tag: '2026 圣诞奇迹签',
    ),
    (
      title: '自由掌控 · 步履不停',
      body: '感谢这一年认真打理生活的自己。FreeMyFinance 祝你 2026 圣诞快乐，新岁皆坦途！',
      tag: '2026 圣诞纪念签',
    ),
  ];

  final math.Random _rng = math.Random();
  final List<_SnowParticle> _snow = [];
  final List<_BurstSpark> _sparks = [];
  late final Ticker _ticker;
  late final AnimationController _giftBounce;
  Duration _lastTick = Duration.zero;
  double _time = 0;
  bool _unwrapped = false;
  int _fortuneIndex = 0;

  @override
  void initState() {
    super.initState();
    _fortuneIndex = _rng.nextInt(_fortunes.length);
    for (var i = 0; i < 72; i++) {
      _snow.add(
        _SnowParticle(
          x: _rng.nextDouble(),
          y: _rng.nextDouble(),
          radius: 1.6 + _rng.nextDouble() * 3.4,
          speedY: 0.045 + _rng.nextDouble() * 0.11,
          driftX: 0.015 + _rng.nextDouble() * 0.035,
          phase: _rng.nextDouble() * math.pi * 2,
          opacity: 0.35 + _rng.nextDouble() * 0.6,
          isGold: i % 7 == 0,
        ),
      );
    }
    _giftBounce = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _ticker = createTicker((elapsed) {
      final dt = _lastTick == Duration.zero
          ? 0.016
          : (elapsed - _lastTick).inMicroseconds / 1000000.0;
      _lastTick = elapsed;
      _stepParticles(dt.clamp(0.0, 0.05));
    })..start();
  }

  void _stepParticles(double dt) {
    _time += dt;
    for (final p in _snow) {
      p.y += p.speedY * dt;
      p.x += math.sin(_time * 1.6 + p.phase) * p.driftX * dt;
      if (p.y > 1.05) {
        p.y = -0.05;
        p.x = _rng.nextDouble();
      }
      if (p.x < -0.05) p.x += 1.1;
      if (p.x > 1.05) p.x -= 1.1;
    }
    for (var i = _sparks.length - 1; i >= 0; i--) {
      final s = _sparks[i];
      s.origin += Offset(s.vx * dt, s.vy * dt);
      s.vy += 260 * dt;
      s.life -= dt * 1.15;
      if (s.life <= 0) {
        _sparks.removeAt(i);
      }
    }
    if (mounted) setState(() {});
  }

  void _spawnBurst(Offset position, {int count = 28}) {
    const palette = [
      Color(0xFFFFD166),
      Color(0xFFEF476F),
      Color(0xFF06D6A0),
      Color(0xFFFFFFFF),
      Color(0xFFFF9F1C),
    ];
    for (var i = 0; i < count; i++) {
      final angle = _rng.nextDouble() * math.pi * 2;
      final speed = 70 + _rng.nextDouble() * 210;
      _sparks.add(
        _BurstSpark(
          origin: position,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - 70,
          color: palette[i % palette.length],
          size: 3.0 + _rng.nextDouble() * 4.5,
        ),
      );
    }
  }

  void _unwrapGift(Offset globalCenter) {
    HapticFeedback.heavyImpact();
    _spawnBurst(globalCenter, count: 42);
    setState(() => _unwrapped = true);
  }

  void _nextFortune(Offset globalCenter) {
    HapticFeedback.selectionClick();
    _spawnBurst(globalCenter, count: 24);
    setState(() => _fortuneIndex = (_fortuneIndex + 1) % _fortunes.length);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _giftBounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fortune = _fortunes[_fortuneIndex];
    final size = MediaQuery.sizeOf(context);
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: (d) {
          HapticFeedback.lightImpact();
          _spawnBurst(d.localPosition, count: 16);
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: CustomPaint(
                painter: _SnowAndSparksPainter(
                  snow: _snow,
                  sparks: _sparks,
                  time: _time,
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF16382C),
                            Color(0xFF0E2433),
                            Color(0xFF2B1626),
                          ],
                        ),
                        border: Border.all(
                          color: const Color(0x66FFD166),
                          width: 1.4,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x88000000),
                            blurRadius: 32,
                            offset: Offset(0, 16),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0x33FFD166),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Text(
                                  '🎄 2026.12.25 节日彩蛋',
                                  style: TextStyle(
                                    color: Color(0xFFFFD166),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: '关闭彩蛋',
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Merry Christmas!',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '点击屏幕任意位置可绽放金币雪花 ✨',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 22),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 420),
                            switchInCurve: Curves.easeOutBack,
                            child: !_unwrapped
                                ? _buildClosedGift(size)
                                : _buildUnwrappedCard(fortune, size),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClosedGift(Size screenSize) {
    return Column(
      key: const ValueKey('christmas-gift-closed'),
      children: [
        AnimatedBuilder(
          animation: _giftBounce,
          builder: (context, child) {
            final t = _giftBounce.value;
            final dy = -8 * math.sin(t * math.pi);
            final tilt = 0.05 * math.sin(t * math.pi * 2);
            return Transform.translate(
              offset: Offset(0, dy),
              child: Transform.rotate(angle: tilt, child: child),
            );
          },
          child: GestureDetector(
            key: const ValueKey('christmas-unwrap-btn'),
            onTap: () => _unwrapGift(
              Offset(screenSize.width / 2, screenSize.height / 2),
            ),
            child: Container(
              width: 128,
              height: 128,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: [Color(0x55FFD166), Color(0x00FFD166)],
                ),
              ),
              alignment: Alignment.center,
              child: Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFE63946), Color(0xFF9B1B30)],
                  ),
                  border: Border.all(
                    color: const Color(0xFFFFD166),
                    width: 2.5,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66E63946),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.card_giftcard_rounded,
                  size: 48,
                  color: Color(0xFFFFD166),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => _unwrapGift(
            Offset(screenSize.width / 2, screenSize.height / 2),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFFFD166),
            foregroundColor: const Color(0xFF1A2421),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          ),
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: const Text(
            '拆开 2026 圣诞礼盒',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildUnwrappedCard(
    ({String title, String body, String tag}) fortune,
    Size screenSize,
  ) {
    return Column(
      key: const ValueKey('christmas-gift-unwrapped'),
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          child: Container(
            key: ValueKey('christmas-fortune-$_fortuneIndex'),
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0x22FFFFFF),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0x44FFD166)),
            ),
            child: Column(
              children: [
                Text(
                  fortune.tag,
                  style: const TextStyle(
                    color: Color(0xFFFFD166),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  fortune.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  fortune.body,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFE6F1F5),
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _nextFortune(
                  Offset(screenSize.width / 2, screenSize.height / 2),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFFD166),
                  side: const BorderSide(color: Color(0x88FFD166)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('再抽一签'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF06D6A0),
                  foregroundColor: const Color(0xFF082019),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.favorite_rounded, size: 18),
                label: const Text(
                  '收下祝福',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SnowAndSparksPainter extends CustomPainter {
  final List<_SnowParticle> snow;
  final List<_BurstSpark> sparks;
  final double time;

  const _SnowAndSparksPainter({
    required this.snow,
    required this.sparks,
    required this.time,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final p in snow) {
      final twinkle = 0.75 + 0.25 * math.sin(time * 3.0 + p.phase);
      paint.color = (p.isGold ? const Color(0xFFFFD166) : Colors.white)
          .withValues(alpha: (p.opacity * twinkle).clamp(0.1, 1.0));
      canvas.drawCircle(
        Offset(p.x * size.width, p.y * size.height),
        p.radius,
        paint,
      );
    }
    for (final s in sparks) {
      paint.color = s.color.withValues(alpha: s.life.clamp(0.0, 1.0));
      canvas.drawCircle(s.origin, s.size * s.life.clamp(0.3, 1.0), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowAndSparksPainter oldDelegate) => true;
}
