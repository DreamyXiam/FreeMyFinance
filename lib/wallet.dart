import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'account_icon.dart';
import 'be_ui.dart';
import 'card_artwork_cache.dart';
import 'ledger.dart';

String _symbol(String c) => switch (c) {
  'CNY' => '¥',
  'HKD' => 'HK\$',
  'USD' => 'US\$',
  'EUR' => '€',
  'GBP' => '£',
  _ => c,
};
String _money(int cents) => (cents / 100).toStringAsFixed(2);
String _valueLabel(String kind) => switch (kind) {
  'cash' => '现金余额',
  'stock' => '股票市值',
  'fund' => '基金价值',
  'metals' || 'crypto' => '资产市值',
  'liability' => '负债余额',
  'receivable' => '应收余额',
  _ => '余额',
};
List<Color> _palette(String kind) => switch (kind) {
  'cash' => [const Color(0xff5d7180), const Color(0xff29364a)],
  'debit' => [const Color(0xff3c86a8), const Color(0xff193d68)],
  'credit' => [const Color(0xff515464), const Color(0xff22232e)],
  'stock' => [const Color(0xff4d79c5), const Color(0xff253758)],
  'fund' => [const Color(0xff578f81), const Color(0xff294f57)],
  'metals' => [const Color(0xffb0925c), const Color(0xff6a503b)],
  'crypto' => [const Color(0xffa36c44), const Color(0xff5b3345)],
  'virtual' => [const Color(0xff7b7bb6), const Color(0xff414872)],
  'liability' => [const Color(0xffa36b6b), const Color(0xff5b3545)],
  'receivable' => [const Color(0xff4b9a86), const Color(0xff27565d)],
  _ => [const Color(0xff527188), const Color(0xff293c50)],
};

enum _DeckStyle {
  rolodex('3D 滚轮', Icons.view_carousel_outlined),
  fan('扑克扇形', Icons.style_outlined),
  helix('螺旋画廊', Icons.auto_awesome_motion_rounded);

  final String label;
  final IconData icon;
  const _DeckStyle(this.label, this.icon);
}

class WalletPage extends StatefulWidget {
  final Ledger ledger;
  final bool showBalance;
  const WalletPage({super.key, required this.ledger, this.showBalance = true});
  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  late final AnimationController _flipController;
  late final AnimationController _tiltResetController;
  Animation<double>? _animation;
  final Map<String, Widget> _cardCache = {};
  final math.Random _rng = math.Random();
  double _position = 0;
  int _lastHapticIndex = 0;
  String _currency = '全部';
  bool _sortByName = false;
  bool _flipped = false;
  _DeckStyle _deckStyle = _DeckStyle.rolodex;
  Offset _tilt = Offset.zero;
  Offset _tiltReleaseStart = Offset.zero;

  List<Account> get _items {
    final list = widget.ledger.accounts
        .where((a) => _currency == '全部' || a.currency == _currency)
        .toList();
    if (_sortByName) list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 520),
        )..addListener(() {
          if (_animation != null && mounted) {
            final next = _animation!.value;
            _checkHaptic(next);
            setState(() => _position = next);
          }
        });
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    )..addListener(() {
      if (mounted) setState(() {});
    });
    _tiltResetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..addListener(() {
      if (mounted) {
        final t = Curves.easeOutBack.transform(_tiltResetController.value);
        setState(() {
          _tilt = Offset.lerp(_tiltReleaseStart, Offset.zero, t) ?? Offset.zero;
        });
      }
    });
    widget.ledger.addListener(_refresh);
  }

  void _checkHaptic(double pos) {
    final items = _items;
    if (items.isEmpty) return;
    final idx = pos.round().clamp(0, items.length - 1);
    if (idx != _lastHapticIndex) {
      _lastHapticIndex = idx;
      HapticFeedback.selectionClick();
    }
  }

  @override
  void dispose() {
    widget.ledger.removeListener(_refresh);
    _controller.dispose();
    _flipController.dispose();
    _tiltResetController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _cardCache.clear();
        final n = _items.length;
        _position = n == 0 ? 0 : _position.clamp(0.0, (n - 1).toDouble());
        _lastHapticIndex = _position.round();
      });
    }
  }

  Widget _cachedCard(Account account) => _cardCache.putIfAbsent(
    account.id,
    () => RepaintBoundary(
      child: WalletCard(
        account: account,
        balance: widget.ledger.balance(account.id),
        showBalance: widget.showBalance,
      ),
    ),
  );

  void _resetFlipIfNeeded() {
    if (_flipped) {
      _flipped = false;
      _flipController.reverse();
    }
  }

  void _toggleFlip() {
    if (_items.isEmpty) return;
    HapticFeedback.mediumImpact();
    _flipped = !_flipped;
    if (_flipped) {
      _flipController.forward();
    } else {
      _flipController.reverse();
    }
  }

  void _cycleDeckStyle() {
    HapticFeedback.lightImpact();
    _resetFlipIfNeeded();
    setState(() {
      final values = _DeckStyle.values;
      _deckStyle = values[(_deckStyle.index + 1) % values.length];
    });
  }

  void _shufflePick() {
    final items = _items;
    if (items.length <= 1) {
      _toggleFlip();
      return;
    }
    HapticFeedback.mediumImpact();
    _resetFlipIfNeeded();
    final current = _position.round().clamp(0, items.length - 1);
    var next = _rng.nextInt(items.length);
    if (next == current) {
      next = (current + 1) % items.length;
    }
    _goTo(next, durationMs: 680);
  }

  void _releaseTilt() {
    if (_tilt == Offset.zero) return;
    _tiltReleaseStart = _tilt;
    _tiltResetController.forward(from: 0);
  }

  void _goTo(int value, {int durationMs = 520}) {
    final items = _items;
    if (items.isEmpty) return;
    final index = value.clamp(0, items.length - 1);
    if (index != _position.round()) {
      _resetFlipIfNeeded();
    }
    _controller.stop();
    _controller.duration = Duration(milliseconds: durationMs);
    if (MediaQuery.disableAnimationsOf(context)) {
      _checkHaptic(index.toDouble());
      setState(() => _position = index.toDouble());
      return;
    }
    _animation = Tween<double>(
      begin: _position,
      end: index.toDouble(),
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));
    _controller.forward(from: 0);
  }

  double _rubberBandPosition(double raw, int count) {
    if (count <= 0) return 0;
    final maxIdx = (count - 1).toDouble();
    if (raw < 0) {
      return -0.42 * (1 - math.exp(raw * 1.8));
    }
    if (raw > maxIdx) {
      final over = raw - maxIdx;
      return maxIdx + 0.42 * (1 - math.exp(-over * 1.8));
    }
    return raw;
  }

  void _showAccount(Account account) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                account.name,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 20),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('账户余额'),
                trailing: Text(
                  widget.showBalance
                      ? '${_symbol(account.currency)} ${_money(widget.ledger.balance(account.id))}'
                      : '****',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('币种'),
                trailing: Text(account.currency),
              ),
              if (account.creditLimitCents != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('信用额度'),
                  trailing: Text(
                    '${_symbol(account.currency)} ${_money(account.creditLimitCents!)}',
                  ),
                ),
              if (account.statementDay != null || account.paymentDay != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('账单日 / 还款日'),
                  trailing: Text(
                    '${account.statementDay ?? '-'} 日 / ${account.paymentDay ?? '-'} 日',
                  ),
                ),
              const SizedBox(height: 8),
              const Text(
                '提示：双击卡片或点击底部“翻转”可查看 3D 卡背。',
                style: TextStyle(color: Colors.blueGrey, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _cardTopOffset(double delta, double step) {
    final sign = delta.sign;
    final abs = delta.abs();
    return switch (_deckStyle) {
      _DeckStyle.rolodex => sign * math.pow(abs, 0.84).toDouble() * step,
      _DeckStyle.fan =>
        sign * math.pow(abs, 0.78).toDouble() * (step * 0.74) +
            (abs * abs * 6.0),
      _DeckStyle.helix => sign * math.pow(abs, 0.86).toDouble() * (step * 0.9),
    };
  }

  Matrix4 _build3DTransform({
    required double delta,
    required bool isSelected,
    required double flipAngle,
  }) {
    final abs = delta.abs();
    final clamped = delta.clamp(-3.2, 3.2);

    var dx = 0.0;
    var rotX = 0.0;
    var rotY = 0.0;
    var rotZ = 0.0;
    var scale = 1.0;

    switch (_deckStyle) {
      case _DeckStyle.rolodex:
        dx = math.sin(clamped * 0.6) * 8.0;
        rotX = -clamped * 0.22;
        rotY = clamped * 0.045;
        rotZ = clamped * 0.016;
        scale = 1.0 - math.min(abs * 0.062, 0.22);
      case _DeckStyle.fan:
        dx = clamped * 30.0;
        rotX = -abs * 0.08;
        rotY = -clamped * 0.16;
        rotZ = clamped * 0.105;
        scale = 1.0 - math.min(abs * 0.055, 0.20);
      case _DeckStyle.helix:
        dx = math.sin(clamped * 0.85) * 42.0;
        rotX = -clamped * 0.16;
        rotY = -clamped * 0.28;
        rotZ = clamped * 0.055;
        scale = 1.0 - math.min(abs * 0.058, 0.22);
    }

    // Active front card responds to finger tilt + 3D 180-degree Y flip!
    final focusWeight = (1.0 - abs).clamp(0.0, 1.0);
    if (focusWeight > 0) {
      rotX += -_tilt.dy * 0.24 * focusWeight;
      rotY += _tilt.dx * 0.28 * focusWeight;
      dx += _tilt.dx * 10.0 * focusWeight;
      scale += 0.025 * focusWeight * (_tilt.distance.clamp(0.0, 1.0));
    }
    if (isSelected && flipAngle > 0) {
      rotY += flipAngle;
      // Slight pop-up elevation mid-flip so the card feels weightless in 3D
      scale += math.sin(flipAngle) * 0.045;
    }

    return Matrix4.identity()
      ..setEntry(3, 2, 0.0015)
      ..translateByDouble(dx, 0.0, 0.0, 1.0)
      ..rotateX(rotX)
      ..rotateY(rotY)
      ..rotateZ(rotZ)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final items = _items;
    final selected = items.isEmpty
        ? 0
        : _position.round().clamp(0, items.length - 1);
    final flipAngle = _flipController.value * math.pi;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        title: Text(
          '卡包',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 26,
            color: c.ink,
          ),
        ),
        actions: [
          IconButton(
            tooltip: '切换 3D 堆叠风格（${_deckStyle.label}）',
            onPressed: _cycleDeckStyle,
            icon: Icon(_deckStyle.icon),
          ),
          PopupMenuButton<bool>(
            tooltip: '排序',
            icon: const Icon(Icons.swap_vert),
            initialValue: _sortByName,
            onSelected: (v) => setState(() {
              _controller.stop();
              _resetFlipIfNeeded();
              _sortByName = v;
              _position = 0;
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(value: false, child: Text('默认顺序')),
              PopupMenuItem(value: true, child: Text('按名称排序')),
            ],
          ),
          PopupMenuButton<String>(
            tooltip: '筛选币种',
            icon: const Icon(Icons.filter_list),
            initialValue: _currency,
            onSelected: (v) => setState(() {
              _controller.stop();
              _resetFlipIfNeeded();
              _currency = v;
              _position = 0;
            }),
            itemBuilder: (_) => [
              '全部',
              ...Account.supportedCurrencies,
            ].map((c) => PopupMenuItem(value: c, child: Text(c))).toList(),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: Row(
                children: [
                  Text(
                    items.isEmpty
                        ? '暂无账户'
                        : '${selected + 1} / ${items.length}',
                    style: TextStyle(
                      color: c.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (items.isNotEmpty)
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: _cycleDeckStyle,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_deckStyle.icon, size: 13, color: c.accent),
                            const SizedBox(width: 4),
                            Text(
                              _deckStyle.label,
                              style: TextStyle(
                                color: c.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const Spacer(),
                  if (_currency != '全部')
                    Text(
                      _currency,
                      style: TextStyle(
                        color: c.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else if (items.isNotEmpty)
                    Text(
                      '上下滑动切卡 · 双击翻面',
                      style: TextStyle(color: c.muted, fontSize: 11),
                    ),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.credit_card_off_outlined,
                              size: 42,
                              color: c.muted,
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              '还没有卡片',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '先在账户页添加账户，或调整筛选条件。',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: c.muted),
                            ),
                          ],
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final width = math.min(
                          constraints.maxWidth - 32,
                          520.0,
                        );
                        final height = width / 1.586;
                        final step = math.max(62.0, height * .44);
                        final anchor = math.max(
                          12.0,
                          (constraints.maxHeight - height) * .36,
                        );
                        final visible = <int>[];
                        for (var i = 0; i < items.length; i++) {
                          final y =
                              anchor + _cardTopOffset(i - _position, step);
                          if (y + height >= -90 &&
                              y < constraints.maxHeight + 90) {
                            visible.add(i);
                          }
                        }
                        visible.sort(
                          (a, b) => (b - _position).abs().compareTo(
                            (a - _position).abs(),
                          ),
                        );

                        return GestureDetector(
                          key: const ValueKey('wallet-stack'),
                          behavior: HitTestBehavior.opaque,
                          onPanDown: (d) {
                            _tiltResetController.stop();
                            final cx = constraints.maxWidth / 2;
                            final cy = anchor + height / 2;
                            setState(() {
                              _tilt = Offset(
                                ((d.localPosition.dx - cx) / (width * 0.6))
                                    .clamp(-1.0, 1.0),
                                ((d.localPosition.dy - cy) / (height * 0.8))
                                    .clamp(-1.0, 1.0),
                              );
                            });
                          },
                          onVerticalDragStart: (_) {
                            _controller.stop();
                            _tiltResetController.stop();
                          },
                          onVerticalDragUpdate: (d) {
                            final rawNext =
                                _position - (d.primaryDelta ?? 0) / step;
                            final bounded = _rubberBandPosition(
                              rawNext,
                              items.length,
                            );
                            if ((bounded - _position).abs() > 0.12 &&
                                _flipped) {
                              _resetFlipIfNeeded();
                            }
                            _checkHaptic(bounded);
                            final cx = constraints.maxWidth / 2;
                            final cy = anchor + height / 2;
                            setState(() {
                              _position = bounded;
                              _tilt = Offset(
                                ((d.localPosition.dx - cx) / (width * 0.6))
                                    .clamp(-1.0, 1.0),
                                ((d.localPosition.dy - cy) / (height * 0.9))
                                    .clamp(-1.0, 1.0),
                              );
                            });
                          },
                          onVerticalDragCancel: () {
                            _releaseTilt();
                            _goTo(_position.round());
                          },
                          onVerticalDragEnd: (d) {
                            _releaseTilt();
                            final velocity = d.primaryVelocity ?? 0;
                            _goTo(
                              (_position - velocity / (step * 4.4)).round(),
                            );
                          },
                          onDoubleTap: _toggleFlip,
                          onTapCancel: _releaseTilt,
                          onTapUp: (details) {
                            _releaseTilt();
                            for (final i in visible.reversed) {
                              final y =
                                  anchor + _cardTopOffset(i - _position, step);
                              final left = (constraints.maxWidth - width) / 2;
                              if (details.localPosition.dx >= left &&
                                  details.localPosition.dx <= left + width &&
                                  details.localPosition.dy >= y &&
                                  details.localPosition.dy <= y + height) {
                                if (i == selected) {
                                  _showAccount(items[i]);
                                } else {
                                  _goTo(i);
                                }
                                break;
                              }
                            }
                          },
                          child: Stack(
                            clipBehavior: Clip.hardEdge,
                            children: [
                              for (final i in visible)
                                Positioned(
                                  key: ValueKey('wallet-card-$i'),
                                  left: (constraints.maxWidth - width) / 2,
                                  top:
                                      anchor +
                                      _cardTopOffset(i - _position, step),
                                  width: width,
                                  height: height,
                                  child: _build3DCardItem(
                                    index: i,
                                    selected: selected,
                                    account: items[i],
                                    flipAngle: flipAngle,
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: items.isEmpty || selected == 0
                        ? null
                        : () => _goTo(selected - 1),
                    tooltip: '上一张',
                    icon: const Icon(Icons.keyboard_arrow_up),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    onPressed: items.isEmpty ? null : _toggleFlip,
                    tooltip: _flipped ? '翻回正面' : '3D 翻转卡背',
                    icon: const Icon(Icons.flip_rounded, size: 20),
                  ),
                  const SizedBox(width: 12),
                  IconButton.filled(
                    onPressed: () => Navigator.pop(context),
                    tooltip: '关闭卡包',
                    style: IconButton.styleFrom(
                      backgroundColor: c.card,
                      foregroundColor: c.ink,
                      minimumSize: const Size(54, 54),
                    ),
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: 12),
                  IconButton.filledTonal(
                    onPressed: items.isEmpty ? null : _shufflePick,
                    tooltip: '随机抽卡',
                    icon: const Icon(Icons.casino_outlined, size: 20),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: items.isEmpty || selected == items.length - 1
                        ? null
                        : () => _goTo(selected + 1),
                    tooltip: '下一张',
                    icon: const Icon(Icons.keyboard_arrow_down),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _build3DCardItem({
    required int index,
    required int selected,
    required Account account,
    required double flipAngle,
  }) {
    final delta = index - _position;
    final abs = delta.abs();
    final isSelected = index == selected;
    final showBack = isSelected && flipAngle > (math.pi / 2);
    final matrix = _build3DTransform(
      delta: delta,
      isSelected: isSelected,
      flipAngle: isSelected ? flipAngle : 0,
    );
    final dimOpacity = (abs * 0.14).clamp(0.0, 0.42);
    final sheenStrength = isSelected
        ? (0.14 + _tilt.distance * 0.22 + math.sin(flipAngle).abs() * 0.25)
              .clamp(0.0, 0.48)
        : 0.0;

    Widget content;
    if (showBack) {
      content = Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()..rotateY(math.pi),
        child: _WalletCardBack(
          account: account,
          balance: widget.ledger.balance(account.id),
          showBalance: widget.showBalance,
          onOpenDetails: () => _showAccount(account),
        ),
      );
    } else {
      content = _cachedCard(account);
    }

    return Transform(
      alignment: Alignment.center,
      transform: matrix,
      child: Stack(
        fit: StackFit.expand,
        children: [
          content,
          if (sheenStrength > 0.01)
            IgnorePointer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(-1.1 + _tilt.dx * 0.9, -1.0 + _tilt.dy),
                      end: Alignment(1.1 + _tilt.dx * 0.9, 1.0 + _tilt.dy),
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: sheenStrength * 0.55),
                        const Color(
                          0xFFA5F3FC,
                        ).withValues(alpha: sheenStrength * 0.35),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: const [0.18, 0.48, 0.58, 0.85],
                    ),
                  ),
                ),
              ),
            ),
          if (dimOpacity > 0.01)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: Colors.black.withValues(alpha: dimOpacity),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WalletCardBack extends StatelessWidget {
  final Account account;
  final int balance;
  final bool showBalance;
  final VoidCallback onOpenDetails;

  const _WalletCardBack({
    required this.account,
    required this.balance,
    required this.showBalance,
    required this.onOpenDetails,
  });

  @override
  Widget build(BuildContext context) {
    final colors = _palette(account.kind);
    final balanceText = showBalance
        ? '${_symbol(account.currency)} ${_money(balance)}'
        : '****';
    final tailText = account.lastFour.isNotEmpty
        ? '尾号 ${account.lastFour}'
        : '';
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.bottomRight,
          end: Alignment.topLeft,
          colors: colors,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x550d1a25),
            blurRadius: 22,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            Container(
              height: 36,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFF111318),
                    Color(0xFF2B303C),
                    Color(0xFF0E1015),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5E7EB),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF374151),
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (tailText.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tailText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _backChip(
                    '${Account.kindLabels[account.kind] ?? '账户'} · ${account.currency}',
                  ),
                  if (account.expiry.isNotEmpty)
                    _backChip('有效期 ${account.expiry}'),
                  if (account.creditLimitCents != null)
                    _backChip(
                      '额度 ${_symbol(account.currency)}${_money(account.creditLimitCents!)}',
                      accent: true,
                    ),
                  if (account.statementDay != null)
                    _backChip('账单日 ${account.statementDay}日'),
                  if (account.paymentDay != null)
                    _backChip('还款日 ${account.paymentDay}日'),
                ],
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _valueLabel(account.kind),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          balanceText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onOpenDetails,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white24,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.info_outline_rounded, size: 15),
                    label: const Text('详情', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _backChip(String text, {bool accent = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: accent
          ? const Color(0x33FFD166)
          : Colors.black.withValues(alpha: 0.24),
      borderRadius: BorderRadius.circular(8),
      border: accent
          ? Border.all(color: const Color(0x88FFD166), width: 0.6)
          : null,
    ),
    child: Text(
      text,
      style: TextStyle(
        color: accent ? const Color(0xFFFFD166) : Colors.white70,
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class WalletCard extends StatelessWidget {
  final Account account;
  final int balance;
  final bool cacheArtwork;
  final bool showBalance;
  const WalletCard({
    super.key,
    required this.account,
    required this.balance,
    this.cacheArtwork = true,
    this.showBalance = true,
  });
  @override
  Widget build(BuildContext context) {
    final balanceText = showBalance
        ? '${_symbol(account.currency)} ${_money(balance)}'
        : '****';
    return Semantics(
      label: '${account.name}，余额 ${showBalance ? balanceText : '已隐藏'}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
              color: Color(0x4A0d1a25),
              blurRadius: 20,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _palette(account.kind),
                  ),
                ),
              ),
              if (account.imageUrl.isEmpty)
                Positioned(
                  right: -30,
                  top: -55,
                  child: Container(
                    width: 190,
                    height: 190,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: .10),
                    ),
                  ),
                ),
              if (account.imageUrl.isNotEmpty)
                cacheArtwork
                    ? _StoredArtwork(url: account.imageUrl)
                    : Image.network(
                        account.imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.28, 0.56, 1.0],
                    colors: [
                      Color(0x9E000000),
                      Color(0x18000000),
                      Color(0x1E000000),
                      Color(0xCC000000),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            account.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              shadows: [
                                Shadow(color: Colors.black54, blurRadius: 5),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0x66000000),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${Account.kindLabels[account.kind] ?? '账户'} · ${account.currency}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    if (account.lastFour.isNotEmpty ||
                        account.expiry.isNotEmpty ||
                        (account.showNoteOnCard && account.note.isNotEmpty))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            if (account.lastFour.isNotEmpty) ...[
                              Text(
                                '•••• ${account.lastFour}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black54,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                            ],
                            if (account.expiry.isNotEmpty) ...[
                              Text(
                                '有效期 ${account.expiry}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 12),
                            ],
                            if (account.showNoteOnCard &&
                                account.note.isNotEmpty)
                              Expanded(
                                child: Text(
                                  account.note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: (account.lastFour.isEmpty &&
                                          account.expiry.isEmpty)
                                      ? TextAlign.start
                                      : TextAlign.end,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _valueLabel(account.kind),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  balanceText,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 27,
                                    fontWeight: FontWeight.w800,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black54,
                                        blurRadius: 5,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        AccountIcon(
                          name: account.name,
                          pngBase64: account.iconPngBase64,
                          size: 32,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoredArtwork extends StatefulWidget {
  final String url;
  const _StoredArtwork({required this.url});

  @override
  State<_StoredArtwork> createState() => _StoredArtworkState();
}

class _StoredArtworkState extends State<_StoredArtwork> {
  late Future<File?> _file;

  @override
  void initState() {
    super.initState();
    _file = CardArtworkCache.instance.get(widget.url);
  }

  @override
  void didUpdateWidget(covariant _StoredArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _file = CardArtworkCache.instance.get(widget.url);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<File?>(
    future: _file,
    builder: (context, snapshot) {
      final file = snapshot.data;
      if (file == null) return const SizedBox.shrink();
      return Image.file(
        file,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    },
  );
}
