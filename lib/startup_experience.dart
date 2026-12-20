import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'be_ui.dart';
import 'update_checker.dart';

enum OnboardingGuideAction { later, never, completed }

class StartupPlan {
  final bool shouldCelebrateUpgrade;
  final String fromVersion;
  final bool shouldOpenRegister;
  final bool shouldShowOnboarding;

  const StartupPlan({
    required this.shouldCelebrateUpgrade,
    required this.fromVersion,
    required this.shouldOpenRegister,
    required this.shouldShowOnboarding,
  });
}

class StartupExperienceStore {
  static const prefLastSeenVersion = 'last_seen_app_version_v1';
  static const prefHasSeenInitialAuth = 'has_seen_initial_auth_v1';
  static const prefOnboardingNeverShow = 'onboarding_never_show_v1';
  static const prefOnboardingPending = 'onboarding_pending_v1';

  const StartupExperienceStore();

  /// Compares semantic versions like "1.0.5" vs "1.1.0" (optional leading "v").
  /// Returns < 0 if [left] < [right], 0 if equal, > 0 if [left] > [right].
  static int compareVersions(String left, String right) {
    List<int> parse(String raw) {
      final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final parts = cleaned.split('.');
      return [
        for (var i = 0; i < 3; i++)
          i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
      ];
    }

    final a = parse(left);
    final b = parse(right);
    for (var i = 0; i < 3; i++) {
      final diff = a[i].compareTo(b[i]);
      if (diff != 0) return diff;
    }
    return 0;
  }

  Future<StartupPlan> evaluate({
    required bool isCloudConnected,
    required bool hasExistingLedgerData,
    String currentVersion = appVersion,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final lastSeen = prefs.getString(prefLastSeenVersion);
    final hasSeenAuth = prefs.getBool(prefHasSeenInitialAuth) ?? false;
    final neverShowOnboarding = prefs.getBool(prefOnboardingNeverShow) ?? false;
    final pendingOnboarding = prefs.getBool(prefOnboardingPending) ?? false;

    final isFreshInstall =
        lastSeen == null && !hasSeenAuth && !hasExistingLedgerData;
    final isUpgraded =
        lastSeen != null && compareVersions(currentVersion, lastSeen) > 0;

    if (lastSeen == null || isUpgraded) {
      await prefs.setString(prefLastSeenVersion, currentVersion);
    }

    return StartupPlan(
      shouldCelebrateUpgrade: isUpgraded,
      fromVersion: lastSeen ?? '',
      shouldOpenRegister: isFreshInstall && !isCloudConnected,
      shouldShowOnboarding:
          !neverShowOnboarding && (isFreshInstall || pendingOnboarding),
    );
  }

  Future<void> markInitialAuthSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefHasSeenInitialAuth, true);
  }

  Future<void> recordOnboardingAction(OnboardingGuideAction action) async {
    final prefs = await SharedPreferences.getInstance();
    switch (action) {
      case OnboardingGuideAction.later:
        await prefs.setBool(prefOnboardingPending, true);
        await prefs.setBool(prefOnboardingNeverShow, false);
      case OnboardingGuideAction.never:
      case OnboardingGuideAction.completed:
        await prefs.setBool(prefOnboardingPending, false);
        await prefs.setBool(prefOnboardingNeverShow, true);
    }
  }
}

/// Triggers a full-screen celebratory overlay with parabolic fireworks and
/// smiley emoji particles rising from the bottom and sinking back down.
/// Completes when the animation finishes or the user taps the banner to dismiss.
Future<void> showUpgradeCelebration(
  BuildContext context, {
  String fromVersion = '',
  String toVersion = appVersion,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return Future.value();
  final completer = Completer<void>();
  late final OverlayEntry entry;
  var removed = false;
  void removeOverlay() {
    if (removed) return;
    removed = true;
    entry.remove();
    if (!completer.isCompleted) completer.complete();
  }

  entry = OverlayEntry(
    builder: (_) => _UpgradeCelebrationOverlay(
      fromVersion: fromVersion,
      toVersion: toVersion,
      onDone: removeOverlay,
    ),
  );
  overlay.insert(entry);
  return completer.future;
}

class _FireworkSpark {
  final double originX;
  final double originY;
  final double vx;
  final double vy;
  final double radius;
  final Color color;
  final double delay;
  final double life;

  const _FireworkSpark({
    required this.originX,
    required this.originY,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.color,
    required this.delay,
    required this.life,
  });
}

class _EmojiParticle {
  final String emoji;
  final double startXFraction;
  final double vx;
  final double vy;
  final double gravity;
  final double size;
  final double delay;
  final double spin;

  const _EmojiParticle({
    required this.emoji,
    required this.startXFraction,
    required this.vx,
    required this.vy,
    required this.gravity,
    required this.size,
    required this.delay,
    required this.spin,
  });
}

class _UpgradeCelebrationOverlay extends StatefulWidget {
  final String fromVersion;
  final String toVersion;
  final VoidCallback onDone;

  const _UpgradeCelebrationOverlay({
    required this.fromVersion,
    required this.toVersion,
    required this.onDone,
  });

  @override
  State<_UpgradeCelebrationOverlay> createState() =>
      _UpgradeCelebrationOverlayState();
}

class _UpgradeCelebrationOverlayState extends State<_UpgradeCelebrationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final List<_FireworkSpark> _sparks;
  late final List<_EmojiParticle> _emojis;

  static const _palette = [
    Color(0xFF39C5BB),
    Color(0xFFFF6B6B),
    Color(0xFFFFD166),
    Color(0xFF60A5FA),
    Color(0xFFA78BFA),
    Color(0xFF34D399),
    Color(0xFFF472B6),
  ];

  static const _smileys = ['😊', '😄', '🥳', '🎉', '✨', '🎊', '😁'];

  @override
  void initState() {
    super.initState();
    final rng = math.Random(20261220);

    // Build 7 staggered radial firework bursts across the full 6s celebration.
    _sparks = <_FireworkSpark>[];
    final burstCenters = [
      (0.22, 0.30, 0.05),
      (0.78, 0.27, 0.16),
      (0.50, 0.22, 0.28),
      (0.28, 0.40, 0.42),
      (0.72, 0.38, 0.56),
      (0.45, 0.30, 0.66),
      (0.62, 0.25, 0.74),
    ];
    for (final (bx, by, delay) in burstCenters) {
      final baseColor = _palette[rng.nextInt(_palette.length)];
      for (var i = 0; i < 28; i++) {
        final angle = (math.pi * 2 * i) / 28 + rng.nextDouble() * 0.16;
        final speed = 70 + rng.nextDouble() * 140;
        _sparks.add(
          _FireworkSpark(
            originX: bx,
            originY: by,
            vx: math.cos(angle) * speed,
            vy: math.sin(angle) * speed - 48,
            radius: 3.0 + rng.nextDouble() * 3.0,
            color: i.isEven ? baseColor : _palette[rng.nextInt(_palette.length)],
            delay: delay + rng.nextDouble() * 0.04,
            life: 0.30 + rng.nextDouble() * 0.16,
          ),
        );
      }
    }

    // Build 2 staggered waves of parabolic smiley emoji particles rising slowly
    // from the bottom, lingering near the apex, and drifting gracefully down.
    _emojis = List.generate(30, (i) {
      final isSecondWave = i >= 15;
      final spread = (i % 15) / 14;
      return _EmojiParticle(
        emoji: _smileys[rng.nextInt(_smileys.length)],
        startXFraction: 0.07 + spread * 0.86 + (rng.nextDouble() - 0.5) * 0.05,
        vx: (rng.nextDouble() - 0.5) * 95,
        vy: -(640 + rng.nextDouble() * 190),
        gravity: 470 + rng.nextDouble() * 100,
        size: 28 + rng.nextDouble() * 14,
        delay: (isSecondWave ? 0.34 : 0.0) + rng.nextDouble() * 0.18,
        spin: (rng.nextDouble() - 0.5) * 1.8,
      );
    });

    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6000),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onDone();
        }
      });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final label = widget.fromVersion.isNotEmpty
        ? '已升级至 v${widget.toVersion}（原 v${widget.fromVersion}）'
        : '升级成功 · 欢迎体验 v${widget.toVersion}';
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;
        final bannerOpacity = t < 0.08
            ? (t / 0.08)
            : t > 0.88
            ? ((1 - t) / 0.12).clamp(0.0, 1.0)
            : 1.0;
        final bannerOffset = t < 0.10
            ? (1 - Curves.easeOutBack.transform((t / 0.10).clamp(0.0, 1.0))) *
                -28
            : 0.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: CustomPaint(
                painter: _FireworkPainter(progress: t, sparks: _sparks),
              ),
            ),
            IgnorePointer(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final h = constraints.maxHeight;
                  return Stack(
                    children: [
                      for (final e in _emojis)
                        _buildEmojiParticle(e, t, w, h),
                    ],
                  );
                },
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 56,
              left: 24,
              right: 24,
              child: Opacity(
                opacity: bannerOpacity,
                child: Transform.translate(
                  offset: Offset(0, bannerOffset),
                  child: Center(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: widget.onDone,
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: c.card.withValues(alpha: 0.96),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: c.accent.withValues(alpha: 0.45),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: c.accent.withValues(alpha: 0.22),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('🎉', style: TextStyle(fontSize: 20)),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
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
    );
  }

  Widget _buildEmojiParticle(_EmojiParticle e, double t, double w, double h) {
    final local = t - e.delay;
    if (local <= 0) return const SizedBox.shrink();
    final sec = local * 5.2;
    final x = w * e.startXFraction + e.vx * sec * 0.45;
    final y = h + 32 + e.vy * sec + 0.5 * e.gravity * sec * sec;
    if (y > h + 90 || y < -90) return const SizedBox.shrink();
    final opacity = local > 0.36
        ? (1 - (local - 0.36) / 0.22).clamp(0.0, 1.0)
        : 1.0;
    return Positioned(
      left: x - e.size / 2,
      top: y - e.size / 2,
      child: Opacity(
        opacity: opacity,
        child: Transform.rotate(
          angle: e.spin * sec * 0.5,
          child: Text(e.emoji, style: TextStyle(fontSize: e.size)),
        ),
      ),
    );
  }
}

class _FireworkPainter extends CustomPainter {
  final double progress;
  final List<_FireworkSpark> sparks;

  const _FireworkPainter({required this.progress, required this.sparks});

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in sparks) {
      final local = (progress - s.delay) / s.life;
      if (local <= 0 || local >= 1) continue;
      final t = local * 1.15;
      final x = size.width * s.originX + s.vx * t;
      final y = size.height * s.originY + s.vy * t + 0.5 * 220 * t * t;
      final alpha = (1 - local).clamp(0.0, 1.0);
      final paint = Paint()
        ..color = s.color.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(x, y), s.radius * (1 - local * 0.4), paint);

      // Draw a subtle glowing tail along the parabolic trajectory.
      final pt = math.max(0.0, t - 0.08);
      final px = size.width * s.originX + s.vx * pt;
      final py = size.height * s.originY + s.vy * pt + 0.5 * 220 * pt * pt;
      final tailPaint = Paint()
        ..color = s.color.withValues(alpha: alpha * 0.45)
        ..strokeWidth = s.radius * 0.9
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(px, py), Offset(x, y), tailPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _FireworkPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _GuideStep {
  final IconData icon;
  final Color color;
  final String title;
  final String description;

  const _GuideStep({
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
  });
}

Future<OnboardingGuideAction> showOnboardingGuideDialog(
  BuildContext context,
) async {
  final action = await showDialog<OnboardingGuideAction>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => const _OnboardingGuideDialog(),
  );
  return action ?? OnboardingGuideAction.later;
}

class _OnboardingGuideDialog extends StatefulWidget {
  const _OnboardingGuideDialog();

  @override
  State<_OnboardingGuideDialog> createState() => _OnboardingGuideDialogState();
}

class _OnboardingGuideDialogState extends State<_OnboardingGuideDialog> {
  final _pageCtrl = PageController();
  int _index = 0;

  static const _steps = [
    _GuideStep(
      icon: Icons.calendar_month_rounded,
      color: Color(0xFF39C5BB),
      title: '概览与账单合一',
      description: '顶部总余额展示本月剩余预算与日均可花额度；展开收支月历点击日期即可筛选当日账单。',
    ),
    _GuideStep(
      icon: Icons.credit_card_rounded,
      color: Color(0xFF2563EB),
      title: '多币种账户与 3D 卡包',
      description: '支持五币种精确核算、长按拖动排序、左滑渐变红确认删除，以及可双击翻转查看卡背的 3D 卡包。',
    ),
    _GuideStep(
      icon: Icons.bolt_rounded,
      color: Color(0xFFD97706),
      title: '智能自动与截图记账',
      description: '支持微信 / 支付宝通知捕获与截图一键记账，默认采用本地离线 OCR，也可切换 AI 识别。',
    ),
    _GuideStep(
      icon: Icons.auto_awesome_rounded,
      color: Color(0xFF7C3AED),
      title: 'AI 诊断与安全云同步',
      description: '统计页支持忽略指定分类做 AI 分析；登录后自动同步账本与头像，CVV 与完整卡号仅存本机。',
    ),
  ];

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final isLast = _index == _steps.length - 1;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      backgroundColor: c.card,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  '新用户功能指引',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_index + 1} / ${_steps.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 190,
              child: PageView.builder(
                controller: _pageCtrl,
                itemCount: _steps.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) {
                  final step = _steps[i];
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          color: step.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Icon(step.icon, size: 34, color: step.color),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        step.title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        step.description,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: c.muted,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _steps.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _index ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _index ? c.accent : c.border,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, OnboardingGuideAction.never),
                  style: TextButton.styleFrom(
                    foregroundColor: c.muted,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('不再指引', style: TextStyle(fontSize: 12.5)),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, OnboardingGuideAction.later),
                  style: TextButton.styleFrom(
                    foregroundColor: c.ink,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('以后再说', style: TextStyle(fontSize: 12.5)),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () {
                    if (isLast) {
                      Navigator.pop(context, OnboardingGuideAction.completed);
                    } else {
                      _pageCtrl.nextPage(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                  child: Text(isLast ? '开始体验' : '下一步'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
