import 'package:flutter/material.dart';

import 'auto_capture.dart';
import 'be_ui.dart';
import 'ledger.dart';

class AutoCapturePage extends StatefulWidget {
  final Ledger ledger;
  final AutoCaptureBridge? bridge;
  final CaptureRuleStore? ruleStore;

  const AutoCapturePage({
    super.key,
    required this.ledger,
    this.bridge,
    this.ruleStore,
  });

  @override
  State<AutoCapturePage> createState() => _AutoCapturePageState();
}

class _AutoCapturePageState extends State<AutoCapturePage>
    with WidgetsBindingObserver {
  late final AutoCaptureBridge _bridge = widget.bridge ?? AutoCaptureBridge();
  late final CaptureRuleStore _ruleStore = widget.ruleStore ?? CaptureRuleStore();

  bool _loading = true;
  bool _permissionGranted = false;
  bool _enabled = false;
  List<SuggestedCapture> _pending = const [];
  List<SuggestedCapture> _simulated = const [];
  Map<String, LearnedCaptureRule> _rules = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.ledger.addListener(_onLedgerChanged);
    _refresh();
  }

  @override
  void dispose() {
    widget.ledger.removeListener(_onLedgerChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _onLedgerChanged() {
    if (mounted) _refresh();
  }

  Future<void> _refresh() async {
    final granted = await _bridge.isPermissionGranted();
    final enabled = await _bridge.isEnabled();
    final payments = await _bridge.getPendingPayments();
    final rules = await _ruleStore.loadAll();
    if (!mounted) return;
    setState(() {
      _permissionGranted = granted;
      _enabled = enabled;
      _rules = rules;
      _pending = [
        for (final p in payments) _ruleStore.suggest(p, widget.ledger, rules),
      ];
      _simulated = [
        for (final s in _simulated)
          _ruleStore.suggest(s.payment, widget.ledger, rules),
      ];
      _loading = false;
    });
  }

  Future<void> _toggleEnabled(bool value) async {
    if (value && !_permissionGranted) {
      await _bridge.openNotificationListenerSettings();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先在系统设置中授予 FreeMyFinance 通知使用权')),
        );
      }
      return;
    }
    try {
      await _bridge.setEnabled(value);
      if (mounted) setState(() => _enabled = value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('切换自动记账状态失败')));
      }
    }
  }

  Future<void> _confirmCapture(
    SuggestedCapture item, {
    required bool isSimulated,
    String? accountId,
    String? category,
    bool? income,
    int? cents,
    String? note,
  }) async {
    final targetAccountId = accountId ?? item.accountId;
    if (targetAccountId == null ||
        !widget.ledger.accounts.any((a) => a.id == targetAccountId)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先在账户页创建一个账户后再入账')));
      return;
    }
    final finalIncome = income ?? item.payment.income;
    final finalCategory = (category ?? item.category).trim();
    final finalCents = cents ?? item.payment.cents;
    final finalNote = (note ?? item.payment.merchant).trim();
    if (finalCategory.isEmpty || finalCents <= 0) return;

    try {
      await widget.ledger.addEntry(
        Entry(
          id: 'auto-${DateTime.now().microsecondsSinceEpoch}',
          accountId: targetAccountId,
          cents: finalCents,
          income: finalIncome,
          category: finalCategory,
          note: finalNote,
          date: item.payment.capturedAt,
        ),
      );
      await _ruleStore.saveRule(
        LearnedCaptureRule(
          merchant: item.payment.merchant,
          category: finalCategory,
          accountId: targetAccountId,
          income: finalIncome,
        ),
      );
      if (isSimulated) {
        _simulated = _simulated
            .where((e) => e.payment.id != item.payment.id)
            .toList();
      } else {
        await _bridge.removePending(item.payment.id);
      }
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已确认入账并记住该商户规则')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('入账失败，请重试')));
      }
    }
  }

  Future<void> _dismissCapture(
    SuggestedCapture item, {
    required bool isSimulated,
  }) async {
    if (isSimulated) {
      setState(() {
        _simulated = _simulated
            .where((e) => e.payment.id != item.payment.id)
            .toList();
      });
      return;
    }
    await _bridge.removePending(item.payment.id);
    await _refresh();
  }

  Future<void> _editAndConfirm(
    SuggestedCapture item, {
    required bool isSimulated,
  }) async {
    if (widget.ledger.accounts.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先创建至少一个账户')));
      return;
    }
    var income = item.payment.income;
    var accountId =
        item.accountId ?? widget.ledger.accounts.first.id;
    var categories = widget.ledger.categoriesFor(income);
    var category = categories.contains(item.category)
        ? item.category
        : categories.first;
    final amountController = TextEditingController(
      text: (item.payment.cents / 100).toStringAsFixed(2),
    );
    final noteController = TextEditingController(text: item.payment.merchant);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          categories = widget.ledger.categoriesFor(income);
          if (!categories.contains(category)) category = categories.first;
          return AlertDialog(
            title: const Text('确认自动记账'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('支出')),
                      ButtonSegment(value: true, label: Text('收入')),
                    ],
                    selected: {income},
                    onSelectionChanged: (v) =>
                        setDialogState(() => income = v.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: '金额'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: accountId,
                    decoration: const InputDecoration(labelText: '账户'),
                    items: [
                      for (final a in widget.ledger.accounts)
                        DropdownMenuItem(value: a.id, child: Text(a.name)),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => accountId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: '分类'),
                    items: [
                      for (final c in categories)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => category = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteController,
                    decoration: const InputDecoration(labelText: '备注 / 商户'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('确认入账'),
              ),
            ],
          );
        },
      ),
    );
    final rawAmount = amountController.text.trim();
    final note = noteController.text.trim();
    amountController.dispose();
    noteController.dispose();
    if (confirmed != true || !mounted) return;

    final parsedCents = _parseCents(rawAmount);
    if (parsedCents == null || parsedCents <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('金额格式无效')));
      return;
    }
    await _confirmCapture(
      item,
      isSimulated: isSimulated,
      accountId: accountId,
      category: category,
      income: income,
      cents: parsedCents,
      note: note,
    );
  }

  int? _parseCents(String value) {
    if (!RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(value)) return null;
    final parts = value.split('.');
    return int.parse(parts[0]) * 100 +
        int.parse(parts.length > 1 ? parts[1].padRight(2, '0') : '0');
  }

  Future<void> _showTestParserDialog() async {
    var source = CaptureSource.wechat;
    final textController = TextEditingController(
      text: '微信支付：你已向星巴克付款32.50元（零钱）',
    );
    final raw = await showDialog<RawCapturedNotification>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('模拟支付通知测试'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<CaptureSource>(
                segments: const [
                  ButtonSegment(
                    value: CaptureSource.wechat,
                    label: Text('微信'),
                  ),
                  ButtonSegment(
                    value: CaptureSource.alipay,
                    label: Text('支付宝'),
                  ),
                ],
                selected: {source},
                onSelectionChanged: (v) => setDialogState(() {
                  source = v.first;
                  textController.text = source == CaptureSource.wechat
                      ? '微信支付：你已向星巴克付款32.50元（零钱）'
                      : '你已成功向美团外卖付款28.50元（花呗）';
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: textController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '通知正文',
                  hintText: '粘贴微信或支付宝通知内容',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                RawCapturedNotification(
                  id: 'sim-${DateTime.now().microsecondsSinceEpoch}',
                  packageName: source.packageName,
                  title: source == CaptureSource.wechat ? '微信支付' : '支付宝通知',
                  text: textController.text.trim(),
                  postTime: DateTime.now(),
                ),
              ),
              child: const Text('解析测试'),
            ),
          ],
        ),
      ),
    );
    textController.dispose();
    if (raw == null || !mounted) return;
    final parsed = PaymentNotificationParser.parse(raw);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未识别到有效收付款通知（已过滤非交易消息）')),
      );
      return;
    }
    setState(() {
      _simulated = [
        _ruleStore.suggest(parsed, widget.ledger, _rules),
        ..._simulated,
      ];
    });
  }

  String _accountName(String? id) {
    if (id == null) return '未匹配账户';
    for (final a in widget.ledger.accounts) {
      if (a.id == id) return a.name;
    }
    return '未匹配账户';
  }

  String _formatTime(DateTime t) =>
      '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final allItems = <(SuggestedCapture, bool)>[
      for (final s in _simulated) (s, true),
      for (final p in _pending) (p, false),
    ];

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        title: const Text('自动记账（微信/支付宝）'),
        actions: [
          IconButton(
            tooltip: '模拟解析测试',
            onPressed: _showTestParserDialog,
            icon: const Icon(Icons.science_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                if (!_bridge.isSupported)
                  _card(
                    context,
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: c.accent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '通知监听自动记账仅支持 Android 端；当前设备仍可点击右上角进行通知解析测试。',
                            style: TextStyle(color: c.ink),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  _card(
                    context,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            '启用支付通知监听',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            _enabled ? '正在本地监听微信、支付宝收付款通知' : '开启后将自动捕获待确认账单',
                          ),
                          value: _enabled,
                          onChanged: _toggleEnabled,
                        ),
                        const Divider(height: 16),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('系统通知使用权'),
                          subtitle: Text(
                            _permissionGranted ? '已授权，可接收支付通知' : '未授权，点击前往系统设置开启',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: _bridge.openNotificationListenerSettings,
                            child: Text(_permissionGranted ? '去管理' : '去开启'),
                          ),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('后台保活（防杀后台）'),
                          subtitle: const Text('建议在电池优化中将 FreeMyFinance 设为不限制'),
                          trailing: TextButton(
                            onPressed: _bridge.openBatteryOptimizationSettings,
                            child: const Text('去设置'),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '隐私说明：仅在设备本地解析微信和支付宝的收付款通知，过滤普通聊天与营销推送，不读取账号密码，不上传通知原文。',
                          style: TextStyle(color: c.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Text(
                      '待确认账单 (${allItems.length})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    const Spacer(),
                    if (_pending.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          await _bridge.clearPending();
                          await _refresh();
                        },
                        child: const Text('清空队列'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (allItems.isEmpty)
                  _card(
                    context,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          '暂无待确认账单。完成微信或支付宝支付后，将自动出现在这里。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.muted),
                        ),
                      ),
                    ),
                  )
                else
                  for (final (item, isSim) in allItems) ...[
                    _captureCard(context, item, isSimulated: isSim),
                    const SizedBox(height: 12),
                  ],
                const SizedBox(height: 16),
                Text(
                  '已学习的商户规则 (${_rules.length})',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 8),
                if (_rules.isEmpty)
                  _card(
                    context,
                    child: Text(
                      '确认一笔待入账账单后，会自动记住该商户对应的分类与账户，下次自动预填。',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  )
                else
                  _card(
                    context,
                    child: Column(
                      children: [
                        for (final rule in _rules.values)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              rule.merchant,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${rule.income ? '收入' : '支出'} · ${rule.category} · ${_accountName(rule.accountId)}',
                            ),
                            trailing: IconButton(
                              tooltip: '删除规则',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                await _ruleStore.deleteRule(rule.merchant);
                                await _refresh();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _captureCard(
    BuildContext context,
    SuggestedCapture item, {
    required bool isSimulated,
  }) {
    final c = BeColors.of(context);
    final p = item.payment;
    final amountStr =
        '${p.income ? '+' : '-'}¥ ${(p.cents / 100).toStringAsFixed(2)}';
    final isWechat = p.source == CaptureSource.wechat;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isWechat ? c.successSoft : c.accentSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isSimulated ? '${p.source.label} · 模拟' : p.source.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isWechat ? c.success : c.accent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  p.merchant,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                  ),
                ),
              ),
              Text(
                amountStr,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: p.income ? c.success : c.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '分类：${item.category} · 账户：${_accountName(item.accountId)} · ${_formatTime(p.capturedAt)}'
            '${item.matchedRule ? ' · 已按规则匹配' : ''}',
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
          if (p.rawText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              p.rawText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => _dismissCapture(item, isSimulated: isSimulated),
                child: const Text('忽略'),
              ),
              const SizedBox(width: 4),
              OutlinedButton(
                onPressed: () => _editAndConfirm(item, isSimulated: isSimulated),
                child: const Text('编辑'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => _confirmCapture(item, isSimulated: isSimulated),
                child: const Text('确认入账'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, {required Widget child}) {
    final c = BeColors.of(context);
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}
