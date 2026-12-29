import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kSpringFestival2027AutoShownKey =
    'spring_festival_2027_auto_shown_v1';

/// Returns true strictly on Chinese New Year's Day 2027 (2027-02-06, Year of the Goat).
bool isSpringFestival2027(DateTime date) =>
    date.year == 2027 && date.month == 2 && date.day == 6;

/// Checks whether today is 2027-02-06 and auto-triggers the Easter egg once.
Future<void> maybeAutoTriggerSpringFestival2027(
  BuildContext context, {
  DateTime? now,
}) async {
  final current = now ?? DateTime.now();
  if (!isSpringFestival2027(current)) return;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_kSpringFestival2027AutoShownKey) == true) return;
  await prefs.setBool(_kSpringFestival2027AutoShownKey, true);
  if (!context.mounted) return;
  await showSpringFestival2027EasterEgg(context);
}

/// Shows the interactive 2027-02-06 Spring Festival Easter Egg overlay.
Future<void> showSpringFestival2027EasterEgg(BuildContext context) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭春节彩蛋',
    barrierColor: const Color(0xCC1E070A),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, anim, secondaryAnim) =>
        const _SpringFestival2027Overlay(),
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

class _LanternSpark {
  double x;
  double y;
  final double radius;
  final double speedY;
  final double driftX;
  final double phase;
  final double opacity;
  final Color color;

  _LanternSpark({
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

class _SpringFestival2027Overlay extends StatefulWidget {
  const _SpringFestival2027Overlay();

  @override
  State<_SpringFestival2027Overlay> createState() =>
      _SpringFestival2027OverlayState();
}

class _SpringFestival2027OverlayState extends State<_SpringFestival2027Overlay>
    with TickerProviderStateMixin {
  static const List<({String title, String body, String tag})> _fortunes = [
    (
      title: '吉羊启岁 · 财源广进',
      body: '丁未羊年万象更新！愿你新岁收入蒸蒸日上，每一笔储蓄都开花结果。',
      tag: '2027 新春上上签',
    ),
    (
      title: '福满乾坤 · 岁岁盈余',
      body: '灯火可亲，钱包鼓鼓。愿你今年账账清晰，年年有余、岁岁安康。',
      tag: '2027 新春纳福签',
    ),
    (
      title: '红包滚滚 · 惊喜连连',
      body: '恭喜发财！愿你的红包只进不出，理财稳健向好，意外好运常敲门！',
      tag: '2027 新春财运签',
    ),
    (
      title: '红火纳福 · 收支皆喜',
      body: '把钱花在团圆、美食与热爱上，每一次支出都值得被温柔记录。',
      tag: '2027 新春团圆签',
    ),
    (
      title: '阖家安康 · 自由富足',
      body: 'FreeMyFinance 祝你与家人 2027 春节快乐，身体健康，财智双丰收！',
      tag: '2027 新春纪念签',
    ),
  ];

  final math.Random _rng = math.Random();
  final List<_LanternSpark> _ambient = [];
  final List<_BurstSpark> _sparks = [];
  late final Ticker _ticker;
  late final AnimationController _packetBounce;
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
      Color(0xFFFF4D4F),
      Color(0xFFFFF1B8),
    ];
    for (var i = 0; i < 64; i++) {
      _ambient.add(
        _LanternSpark(
          x: _rng.nextDouble(),
          y: _rng.nextDouble(),
          radius: 1.6 + _rng.nextDouble() * 3.0,
          speedY: 0.032 + _rng.nextDouble() * 0.075,
          driftX: 0.014 + _rng.nextDouble() * 0.03,
          phase: _rng.nextDouble() * math.pi * 2,
          opacity: 0.35 + _rng.nextDouble() * 0.6,
          color: ambientColors[i % ambientColors.length],
        ),
      );
    }
    _packetBounce = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1320),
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
      p.y += p.speedY * dt;
      p.x += math.sin(_time * 1.4 + p.phase) * p.driftX * dt;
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
      s.vy += 235 * dt;
      s.life -= dt * 1.08;
      if (s.life <= 0) {
        _sparks.removeAt(i);
      }
    }
    if (mounted) setState(() {});
  }

  void _spawnBurst(Offset position, {int count = 32}) {
    const palette = [
      Color(0xFFFFD166),
      Color(0xFFFF4D4F),
      Color(0xFFFF9F1C),
      Color(0xFFFFF1B8),
      Color(0xFFE63946),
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
          size: 3.0 + _rng.nextDouble() * 4.4,
        ),
      );
    }
  }

  void _openRedPacket(Offset globalCenter) {
    HapticFeedback.heavyImpact();
    _spawnBurst(globalCenter, count: 48);
    setState(() => _opened = true);
  }

  void _nextFortune(Offset globalCenter) {
    HapticFeedback.selectionClick();
    _spawnBurst(globalCenter, count: 28);
    setState(() => _fortuneIndex = (_fortuneIndex + 1) % _fortunes.length);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _packetBounce.dispose();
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
                painter: _SpringSparksPainter(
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
                            Color(0xFF5C0E14),
                            Color(0xFF3A0A10),
                            Color(0xFF5E280A),
                          ],
                        ),
                        border: Border.all(
                          color: const Color(0x88FFD166),
                          width: 1.5,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x99000000),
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
                                  '🧧 2027.02.06 羊年春节',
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
                            '新春快乐 · 恭喜发财',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFFFFF1B8),
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '点击屏幕任意位置燃放红金烟花 ✨',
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
      key: const ValueKey('spring-packet-closed'),
      children: [
        AnimatedBuilder(
          animation: _packetBounce,
          builder: (context, child) {
            final t = _packetBounce.value;
            final dy = -8 * math.sin(t * math.pi);
            final tilt = 0.05 * math.sin(t * math.pi * 2);
            return Transform.translate(
              offset: Offset(0, dy),
              child: Transform.rotate(angle: tilt, child: child),
            );
          },
          child: GestureDetector(
            key: const ValueKey('spring-open-btn'),
            onTap: () => _openRedPacket(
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
                width: 88,
                height: 102,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFFF4D4F), Color(0xFFA8071A)],
                  ),
                  border: Border.all(
                    color: const Color(0xFFFFD166),
                    width: 2.5,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x77E63946),
                      blurRadius: 22,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFFFD166),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    '福',
                    style: TextStyle(
                      color: Color(0xFFA8071A),
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => _openRedPacket(
            Offset(screenSize.width / 2, screenSize.height / 2),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFFFD166),
            foregroundColor: const Color(0xFF5C0E14),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          ),
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: const Text(
            '拆开 2027 新春祝福',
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
      key: const ValueKey('spring-packet-opened'),
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          child: Container(
            key: ValueKey('spring-fortune-$_fortuneIndex'),
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0x26FFFFFF),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0x55FFD166)),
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
                    color: Color(0xFFFFF8E1),
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  fortune.body,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFFFF1B8),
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
                  backgroundColor: const Color(0xFFFFD166),
                  foregroundColor: const Color(0xFF5C0E14),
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

class _SpringSparksPainter extends CustomPainter {
  final List<_LanternSpark> ambient;
  final List<_BurstSpark> sparks;
  final double time;

  const _SpringSparksPainter({
    required this.ambient,
    required this.sparks,
    required this.time,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final p in ambient) {
      final twinkle = 0.72 + 0.28 * math.sin(time * 3.0 + p.phase);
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
  bool shouldRepaint(covariant _SpringSparksPainter oldDelegate) => true;
}
