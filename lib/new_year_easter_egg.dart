import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kNewYear2027AutoShownKey = 'new_year_2027_auto_shown_v1';

/// Returns true strictly on January 1, 2027 (local time).
bool isNewYear2027(DateTime date) =>
    date.year == 2027 && date.month == 1 && date.day == 1;

/// Checks whether today is 2027-01-01 and auto-triggers the Easter egg once.
Future<void> maybeAutoTriggerNewYear2027(
  BuildContext context, {
  DateTime? now,
}) async {
  final current = now ?? DateTime.now();
  if (!isNewYear2027(current)) return;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_kNewYear2027AutoShownKey) == true) return;
  await prefs.setBool(_kNewYear2027AutoShownKey, true);
  if (!context.mounted) return;
  await showNewYear2027EasterEgg(context);
}

/// Shows the interactive 2027-01-01 New Year's Day Easter Egg overlay.
Future<void> showNewYear2027EasterEgg(BuildContext context) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭元旦彩蛋',
    barrierColor: const Color(0xCC0D0A18),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, anim, secondaryAnim) => const _NewYear2027Overlay(),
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

class _SparkParticle {
  double x;
  double y;
  final double radius;
  final double speedY;
  final double driftX;
  final double phase;
  final double opacity;
  final Color color;

  _SparkParticle({
    required this.x,
    required this.y,
    required this.radius,
    required this.speedY,
    required this.driftX,
    required this.phase,
    required this.opacity,
    required this.color,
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

class _NewYear2027Overlay extends StatefulWidget {
  const _NewYear2027Overlay();

  @override
  State<_NewYear2027Overlay> createState() => _NewYear2027OverlayState();
}

class _NewYear2027OverlayState extends State<_NewYear2027Overlay>
    with TickerProviderStateMixin {
  static const List<({String title, String body, String tag})> _fortunes = [
    (
      title: '新岁开篇 · 财源广进',
      body: '2027 第一笔好意头已到账！愿你的净资产节节攀升，全年现金流充沛从容。',
      tag: '2027 元旦上上签',
    ),
    (
      title: '收支有度 · 稳稳幸福',
      body: '把每一分预算都花在热爱的生活里，新的一年少一点焦虑，多一份踏实盈余。',
      tag: '2027 元旦安然签',
    ),
    (
      title: '复利生长 · 积微成著',
      body: '像坚持记下的每一笔小账一样，时间会奖励每一个认真规划未来的你。',
      tag: '2027 元旦成长签',
    ),
    (
      title: '鸿运当头 · 惊喜翻倍',
      body: '新年烟花点亮钱包！愿你今年冲动消费归零，加薪与意外惊喜统统加倍！',
      tag: '2027 元旦好运签',
    ),
    (
      title: '焕新出发 · 自由掌控',
      body: '告别过去一年的账本，FreeMyFinance 祝你 2027 元旦快乐，新岁皆坦途！',
      tag: '2027 元旦纪念签',
    ),
  ];

  final math.Random _rng = math.Random();
  final List<_SparkParticle> _ambient = [];
  final List<_BurstSpark> _sparks = [];
  late final Ticker _ticker;
  late final AnimationController _bagBounce;
  Duration _lastTick = Duration.zero;
  double _time = 0;
  bool _opened = false;
  int _fortuneIndex = 0;

  @override
  void initState() {
    super.initState();
    _fortuneIndex = _rng.nextInt(_fortunes.length);
    const ambientColors = [
      Color(0xFFFFD166),
      Color(0xFFFF9F1C),
      Color(0xFFFF595E),
      Color(0xFFFFF3C4),
    ];
    for (var i = 0; i < 64; i++) {
      _ambient.add(
        _SparkParticle(
          x: _rng.nextDouble(),
          y: _rng.nextDouble(),
          radius: 1.5 + _rng.nextDouble() * 3.0,
          speedY: 0.035 + _rng.nextDouble() * 0.085,
          driftX: 0.012 + _rng.nextDouble() * 0.03,
          phase: _rng.nextDouble() * math.pi * 2,
          opacity: 0.35 + _rng.nextDouble() * 0.6,
          color: ambientColors[i % ambientColors.length],
        ),
      );
    }
    _bagBounce = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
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
    for (final p in _ambient) {
      // Gently drift downward like falling golden confetti.
      p.y += p.speedY * dt;
      p.x += math.sin(_time * 1.5 + p.phase) * p.driftX * dt;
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
      s.vy += 240 * dt;
      s.life -= dt * 1.1;
      if (s.life <= 0) {
        _sparks.removeAt(i);
      }
    }
    if (mounted) setState(() {});
  }

  void _spawnBurst(Offset position, {int count = 30}) {
    const palette = [
      Color(0xFFFFD166),
      Color(0xFFFF595E),
      Color(0xFFFF9F1C),
      Color(0xFF06D6A0),
      Color(0xFFFFF8E1),
    ];
    for (var i = 0; i < count; i++) {
      final angle = _rng.nextDouble() * math.pi * 2;
      final speed = 75 + _rng.nextDouble() * 220;
      _sparks.add(
        _BurstSpark(
          origin: position,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - 75,
          color: palette[i % palette.length],
          size: 3.0 + _rng.nextDouble() * 4.2,
        ),
      );
    }
  }

  void _openPacket(Offset globalCenter) {
    HapticFeedback.heavyImpact();
    _spawnBurst(globalCenter, count: 44);
    setState(() => _opened = true);
  }

  void _nextFortune(Offset globalCenter) {
    HapticFeedback.selectionClick();
    _spawnBurst(globalCenter, count: 26);
    setState(() => _fortuneIndex = (_fortuneIndex + 1) % _fortunes.length);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _bagBounce.dispose();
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
          _spawnBurst(d.localPosition, count: 18);
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: CustomPaint(
                painter: _FireworksPainter(
                  ambient: _ambient,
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
                            Color(0xFF36101E),
                            Color(0xFF191534),
                            Color(0xFF3B220C),
                          ],
                        ),
                        border: Border.all(
                          color: const Color(0x77FFD166),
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
                                  '🎆 2027.01.01 元旦彩蛋',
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
                            'Happy New Year 2027!',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '点击屏幕任意位置可燃放金色烟花 ✨',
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
                            child: !_opened
                                ? _buildClosedPacket(size)
                                : _buildOpenedCard(fortune, size),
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

  Widget _buildClosedPacket(Size screenSize) {
    return Column(
      key: const ValueKey('newyear-packet-closed'),
      children: [
        AnimatedBuilder(
          animation: _bagBounce,
          builder: (context, child) {
            final t = _bagBounce.value;
            final dy = -8 * math.sin(t * math.pi);
            final tilt = 0.05 * math.sin(t * math.pi * 2);
            return Transform.translate(
              offset: Offset(0, dy),
              child: Transform.rotate(angle: tilt, child: child),
            );
          },
          child: GestureDetector(
            key: const ValueKey('newyear-open-btn'),
            onTap: () => _openPacket(
              Offset(screenSize.width / 2, screenSize.height / 2),
            ),
            child: Container(
              width: 128,
              height: 128,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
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
                  Icons.celebration_rounded,
                  size: 48,
                  color: Color(0xFFFFD166),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => _openPacket(
            Offset(screenSize.width / 2, screenSize.height / 2),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFFFD166),
            foregroundColor: const Color(0xFF2B1418),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          ),
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: const Text(
            '拆开 2027 元旦福袋',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildOpenedCard(
    ({String title, String body, String tag}) fortune,
    Size screenSize,
  ) {
    return Column(
      key: const ValueKey('newyear-packet-opened'),
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          child: Container(
            key: ValueKey('newyear-fortune-$_fortuneIndex'),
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
                    color: Color(0xFFFFF3E0),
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
                  backgroundColor: const Color(0xFFFF595E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.celebration_rounded, size: 18),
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

class _FireworksPainter extends CustomPainter {
  final List<_SparkParticle> ambient;
  final List<_BurstSpark> sparks;
  final double time;

  const _FireworksPainter({
    required this.ambient,
    required this.sparks,
    required this.time,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final p in ambient) {
      final twinkle = 0.72 + 0.28 * math.sin(time * 3.2 + p.phase);
      paint.color = p.color.withValues(
        alpha: (p.opacity * twinkle).clamp(0.1, 1.0),
      );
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
  bool shouldRepaint(covariant _FireworksPainter oldDelegate) => true;
}
