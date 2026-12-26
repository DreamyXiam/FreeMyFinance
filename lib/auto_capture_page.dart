import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_settings.dart';
import 'auto_capture.dart';
import 'be_ui.dart';
import 'cloud_sync.dart';
import 'ledger.dart';
import 'screenshot_capture.dart';

class AutoCapturePage extends StatefulWidget {
  final Ledger ledger;
  final AutoCaptureBridge? bridge;
  final CaptureRuleStore? ruleStore;
  final CloudSyncController? cloudSync;
  final String? initialEditCaptureId;
  final String? initialImagePath;

  const AutoCapturePage({
    super.key,
    required this.ledger,
    this.bridge,
    this.ruleStore,
    this.cloudSync,
    this.initialEditCaptureId,
    this.initialImagePath,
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
  bool _accessibilityGranted = false;
  bool _postNotificationGranted = true;
  bool _enabled = false;
  bool _flipOcrSupported = false;
  bool _flipOcrEnabled = false;
  bool _flipOcrPaymentAppsOnly = true;
  bool _strictDedupe = true;
  bool _handledInitialEdit = false;
  bool _handledInitialImage = false;
  bool _recognizingOcr = false;
  ScreenshotEngine _engine = ScreenshotEngine.localOcr;
  List<SuggestedCapture> _pending = const [];
  List<SuggestedCapture> _simulated = const [];
  Map<String, LearnedCaptureRule> _rules = const {};
  List<String> _debugLogs = const [];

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
    final accessibility = await _bridge.isAccessibilityGranted();
    final postNotif = await _bridge.isPostNotificationGranted();
    final enabled = await _bridge.isEnabled();
    final flipSupported = await _bridge.isFlipOcrSupported();
    final flipEnabled = await _bridge.isFlipOcrEnabled();
    final flipPaymentOnly = await _bridge.isFlipOcrPaymentAppsOnly();
    final payments = await _bridge.getPendingPayments();
    final uniquePayments = <ParsedPayment>[];
    final strictDedupe = await CaptureRuleStore.isStrictDuplicateEnabled();
    for (final p in payments) {
      if (CaptureRuleStore.isDuplicateInLedger(
        p,
        widget.ledger,
        strict: strictDedupe,
      )) {
        await _bridge.removePending(p.id);
      } else {
        uniquePayments.add(p);
      }
    }
    final rules = await _ruleStore.loadAll();
    final logs = await _bridge.getDebugLogs();
    final prefs = await SharedPreferences.getInstance();
    final storedEngine = preferredScreenshotEngine(
      prefs.getString(screenshotEnginePreferenceKey),
    );
    if (!mounted) return;
    setState(() {
      _permissionGranted = granted;
      _accessibilityGranted = accessibility;
      _postNotificationGranted = postNotif;
      _enabled = enabled;
      _flipOcrSupported = flipSupported;
      _flipOcrEnabled = flipEnabled;
      _flipOcrPaymentAppsOnly = flipPaymentOnly;
      _strictDedupe = strictDedupe;
      _engine = !_bridge.isSupported ? ScreenshotEngine.ai : storedEngine;
      _rules = rules;
      _debugLogs = logs;
      _pending = [
        for (final p in uniquePayments)
          _ruleStore.suggest(p, widget.ledger, rules),
      ];
      _simulated = [
        for (final s in _simulated)
          _ruleStore.suggest(s.payment, widget.ledger, rules),
      ];
      _loading = false;
    });
    if (!_handledInitialEdit &&
        widget.initialEditCaptureId != null &&
        _pending.isNotEmpty) {
      _handledInitialEdit = true;
      final target = _pending.firstWhere(
        (item) => item.payment.id == widget.initialEditCaptureId,
        orElse: () => _pending.first,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editAndConfirm(target, isSimulated: false);
      });
    }
    if (!_handledInitialImage && widget.initialImagePath != null) {
      _handledInitialImage = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _recognizeImageFile(widget.initialImagePath!, deleteAfter: true);
        }
      });
    }
  }

  Future<void> _pickAndRecognizeScreenshot() async {
    if (_recognizingOcr) return;
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null || !mounted) return;
      final length = await file.length() ?? 0;
      if (!mounted) return;
      if (length > 15 * 1024 * 1024) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片超过 15 MB，请选择普通截图')));
        return;
      }
      final bytes = await file.readAsBytes();
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(
        '${tempDir.path}${Platform.pathSeparator}ocr_pick_${DateTime.now().millisecondsSinceEpoch}.img',
      );
      await tempFile.writeAsBytes(bytes, flush: true);
      await _recognizeImageFile(tempFile.path, deleteAfter: true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('读取截图失败，请重试')));
      }
    }
  }

  Future<void> _setEngine(ScreenshotEngine next) async {
    setState(() => _engine = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(screenshotEnginePreferenceKey, next.name);
  }

  Future<void> _recognizeImageFile(
    String path, {
    required bool deleteAfter,
  }) async {
    if (_engine == ScreenshotEngine.localOcr && !_bridge.isSupported) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('本地 OCR 仅支持 Android 端')));
      }
      return;
    }
    setState(() => _recognizingOcr = true);
    try {
      late List<ParsedPayment> parsed;
      final engineLabel = _engine == ScreenshotEngine.ai ? 'AI' : '本地 OCR';
      if (_engine == ScreenshotEngine.ai) {
        final key = (await const AiKeyStore().read())?.trim() ?? '';
        final canUseSharedAi =
            key.isEmpty && widget.cloudSync?.isAccountLoggedIn == true;
        if (!mounted) return;
        if (key.isEmpty && !canUseSharedAi) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('请先填写 DeepSeek API Key，或登录云账号使用免费共享 AI 额度'),
              action: SnackBarAction(
                label: '去设置',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => AiSettingsPage(
                      ledger: widget.ledger,
                      cloudSync: widget.cloudSync,
                    ),
                  ),
                ),
              ),
            ),
          );
          return;
        }
        final bytes = await File(path).readAsBytes();
        final ai = AiScreenshotRecognizer();
        try {
          parsed = await ai.recognizeBytes(
            bytes,
            apiKey: key,
            sharedChat: canUseSharedAi
                ? widget.cloudSync!.callSharedAiChat
                : null,
            expenseCategories: widget.ledger.categoriesFor(false),
            incomeCategories: widget.ledger.categoriesFor(true),
          );
        } finally {
          ai.close();
        }
      } else {
        final lines = await _bridge.ocrImage(path);
        parsed = LocalOcrBillParser.parseLines(lines);
      }
      if (!mounted) return;
      if (parsed.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$engineLabel 未在截图中识别到有效账单，可切换另一种识别方式重试'),
          ),
        );
        return;
      }
      final rules = await _ruleStore.loadAll();
      final added = <SuggestedCapture>[];
      var skippedDupes = 0;
      final strictDedupe = await CaptureRuleStore.isStrictDuplicateEnabled();
      for (final p in parsed) {
        if (CaptureRuleStore.isDuplicateInLedger(
          p,
          widget.ledger,
          strict: strictDedupe,
        )) {
          skippedDupes++;
          continue;
        }
        added.add(_ruleStore.suggest(p, widget.ledger, rules));
      }
      if (!mounted) return;
      setState(() {
        _simulated = [...added, ..._simulated];
      });
      final msg = added.isEmpty
          ? '$engineLabel 识别到 $skippedDupes 笔账单，均已存在于账本中（已自动去重）'
          : skippedDupes > 0
          ? '$engineLabel 识别到 ${added.length} 笔新账单（另有 $skippedDupes 笔重复已跳过）'
          : '$engineLabel 识别到 ${added.length} 笔账单，请确认入账';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } on ScreenshotCaptureException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('本地 OCR 失败：${e.message ?? e.code}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('截图识别失败：$e')));
      }
    } finally {
      if (deleteAfter) {
        try {
          final f = File(path);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _recognizingOcr = false);
    }
  }

  Future<void> _toggleEnabled(bool value) async {
    if (value && !_permissionGranted && !_accessibilityGranted) {
      await _bridge.openAccessibilitySettings();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('请先开启「无障碍服务（支付页识别）」或「系统通知使用权」'),
          ),
        );
      }
      return;
    }
    try {
      if (value && !_postNotificationGranted) {
        await _bridge.requestPostNotificationPermission();
      }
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
    DateTime? date,
    String? ruleMerchant,
    String? ruleKeywords,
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
    final finalDate = date ?? item.payment.capturedAt;
    if (finalCategory.isEmpty || finalCents <= 0) return;

    final candidate = ParsedPayment(
      id: item.payment.id,
      source: item.payment.source,
      cents: finalCents,
      income: finalIncome,
      merchant: finalNote.isEmpty ? item.payment.merchant : finalNote,
      paymentMethod: item.payment.paymentMethod,
      rawTitle: item.payment.rawTitle,
      rawText: item.payment.rawText,
      capturedAt: finalDate,
    );
    final strictDedupe = await CaptureRuleStore.isStrictDuplicateEnabled();
    if (CaptureRuleStore.isDuplicateInLedger(
      candidate,
      widget.ledger,
      strict: strictDedupe,
    )) {
      if (isSimulated) {
        _simulated = _simulated
            .where((e) => e.payment.id != item.payment.id)
            .toList();
      } else {
        await _bridge.removePending(item.payment.id);
      }
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('账本中已存在同商户、同金额、同日期账单，已自动去重')),
        );
      }
      return;
    }

    try {
      await widget.ledger.addEntry(
        Entry(
          id: 'auto-${DateTime.now().microsecondsSinceEpoch}',
          accountId: targetAccountId,
          cents: finalCents,
          income: finalIncome,
          category: finalCategory,
          note: finalNote,
          date: finalDate,
        ),
      );
      final explicitMerchant = ruleMerchant?.trim() ?? '';
      final explicitKeywords = ruleKeywords?.trim() ?? '';
      if (explicitMerchant.isNotEmpty || explicitKeywords.isNotEmpty) {
        await _ruleStore.saveRule(
          LearnedCaptureRule(
            merchant: explicitMerchant,
            keywords: explicitKeywords,
            category: finalCategory,
            accountId: targetAccountId,
            income: finalIncome,
          ),
          allowGeneric: true,
        );
      } else {
        // Remember both the user-edited merchant/note and original parsed merchant,
        // automatically splitting "商户 - 商品" into separate merchant & keywords fields.
        final targets = <String>{
          if (finalNote.isNotEmpty) finalNote,
          if (item.payment.merchant.isNotEmpty) item.payment.merchant,
        };
        final existingRules = await _ruleStore.loadAll();
        for (final target in targets) {
          final (m, kw) = _splitMerchantAndKeywords(target);
          if (m.isEmpty && kw.isEmpty) continue;
          final candidate = LearnedCaptureRule(
            merchant: m,
            keywords: kw,
            category: finalCategory,
            accountId: targetAccountId,
            income: finalIncome,
          );
          final prev = existingRules[candidate.storageKey];
          final mergedKeywords = prev != null && prev.income == finalIncome
              ? <String>{
                  ...prev.keywordList,
                  ...candidate.keywordList,
                }.join(', ')
              : kw;
          await _ruleStore.saveRule(
            LearnedCaptureRule(
              merchant: m,
              keywords: mergedKeywords,
              category: finalCategory,
              accountId: targetAccountId,
              income: finalIncome,
            ),
          );
        }
      }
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
    await _bridge.removePending(item.payment.id, forgetFingerprint: true);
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
    var selectedDate = item.payment.capturedAt;
    final amountController = TextEditingController(
      text: (item.payment.cents / 100).toStringAsFixed(2),
    );
    final noteController = TextEditingController(text: item.payment.merchant);
    final (initialRuleMerchant, initialRuleKeywords) =
        _splitMerchantAndKeywords(item.payment.merchant);
    final ruleMerchantController = TextEditingController(
      text: initialRuleMerchant,
    );
    final ruleKeywordsController = TextEditingController(
      text: initialRuleKeywords,
    );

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
                    decoration: const InputDecoration(labelText: '账单备注'),
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 10),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '分类记忆规则（确认入账时自动保存）',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ruleMerchantController,
                    decoration: const InputDecoration(
                      labelText: '商户名（选填）',
                      hintText: '例如：星巴克、美团',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ruleKeywordsController,
                    decoration: const InputDecoration(
                      labelText: '关键词（选填，逗号或空格分隔）',
                      hintText: '例如：咖啡, 拿铁, 外卖',
                    ),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('记账日期'),
                    trailing: Text(
                      '${selectedDate.year}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}',
                    ),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: selectedDate,
                        firstDate: DateTime(2015),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) {
                        setDialogState(
                          () => selectedDate = DateTime(
                            picked.year,
                            picked.month,
                            picked.day,
                            selectedDate.hour,
                            selectedDate.minute,
                          ),
                        );
                      }
                    },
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
    final ruleMerchant = ruleMerchantController.text.trim();
    final ruleKeywords = ruleKeywordsController.text.trim();
    amountController.dispose();
    noteController.dispose();
    ruleMerchantController.dispose();
    ruleKeywordsController.dispose();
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
      date: selectedDate,
      ruleMerchant: ruleMerchant,
      ruleKeywords: ruleKeywords,
    );
  }

  (String, String) _splitMerchantAndKeywords(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == '微信支付' || trimmed == '支付宝') {
      return ('', '');
    }
    final parts = trimmed.split(RegExp(r'\s+[-—–]\s+'));
    final merchant = parts.first.trim();
    final keywords = parts.length > 1 ? parts.sublist(1).join(' ').trim() : '';
    return (merchant, keywords);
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

  Future<void> _showRuleEditorDialog({LearnedCaptureRule? existing}) async {
    if (widget.ledger.accounts.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先创建至少一个账户后再添加记忆规则')));
      return;
    }
    final merchantController = TextEditingController(
      text: existing?.merchant ?? '',
    );
    final keywordsController = TextEditingController(
      text: existing?.keywords ?? '',
    );
    var income = existing?.income ?? false;
    var accountId =
        existing != null &&
            widget.ledger.accounts.any((a) => a.id == existing.accountId)
        ? existing.accountId
        : widget.ledger.accounts.first.id;
    var categories = widget.ledger.categoriesFor(income);
    var category = existing != null && categories.contains(existing.category)
        ? existing.category
        : categories.first;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          categories = widget.ledger.categoriesFor(income);
          if (!categories.contains(category)) category = categories.first;
          return AlertDialog(
            title: Text(existing == null ? '新增分类记忆规则' : '编辑分类记忆规则'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: merchantController,
                    autofocus: existing == null,
                    decoration: const InputDecoration(
                      labelText: '商户名（选填）',
                      hintText: '例如：星巴克、美团、楼下早餐店',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: keywordsController,
                    decoration: const InputDecoration(
                      labelText: '关键词（选填，逗号或空格分隔）',
                      hintText: '例如：拿铁, 咖啡, 拼好饭, 地铁',
                    ),
                  ),
                  const SizedBox(height: 12),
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
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: '自动归类为'),
                    items: [
                      for (final c in categories)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => category = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: accountId,
                    decoration: const InputDecoration(labelText: '默认账户'),
                    items: [
                      for (final a in widget.ledger.accounts)
                        DropdownMenuItem(value: a.id, child: Text(a.name)),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => accountId = v);
                    },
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
                child: const Text('保存规则'),
              ),
            ],
          );
        },
      ),
    );
    final merchant = merchantController.text.trim();
    final keywords = keywordsController.text.trim();
    merchantController.dispose();
    keywordsController.dispose();
    if (saved != true || !mounted) return;
    if (merchant.isEmpty && keywords.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请至少填写商户名或关键词')));
      return;
    }
    final nextRule = LearnedCaptureRule(
      merchant: merchant,
      keywords: keywords,
      category: category,
      accountId: accountId,
      income: income,
    );
    if (existing != null && existing.storageKey != nextRule.storageKey) {
      await _ruleStore.deleteRule(existing.storageKey);
    }
    await _ruleStore.saveRule(nextRule, allowGeneric: true);
    await _refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已保存记忆规则：${nextRule.displayTitle} → $category'),
        ),
      );
    }
  }

  String _accountName(String? id) {
    if (id == null) return '未匹配账户';
    for (final a in widget.ledger.accounts) {
      if (a.id == id) return a.name;
    }
    return '未匹配账户';
  }

  String _formatTime(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _toggleFlipOcr(bool next) async {
    if (next && !_accessibilityGranted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先开启「无障碍服务（支付页识别）」以支持翻转截屏 OCR')),
      );
      return;
    }
    await _bridge.setFlipOcrEnabled(next);
    if (mounted) setState(() => _flipOcrEnabled = next);
  }

  Future<void> _toggleFlipOcrPaymentAppsOnly(bool next) async {
    await _bridge.setFlipOcrPaymentAppsOnly(next);
    if (mounted) setState(() => _flipOcrPaymentAppsOnly = next);
  }

  Future<void> _toggleStrictDedupe(bool next) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(CaptureRuleStore.strictDuplicatePrefKey, next);
    if (mounted) setState(() => _strictDedupe = next);
  }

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
                _card(
                  context,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.document_scanner_outlined,
                              color: c.accent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '截图一键记账',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    color: c.ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _engine == ScreenshotEngine.ai
                                      ? '使用个人 DeepSeek API Key 视觉识别，复杂账单更准确（可能产生 API 费用）'
                                      : '微信/支付宝截屏后点「分享 → FreeMyFinance」或选图，纯本地离线不联网',
                                  style: TextStyle(
                                    color: c.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ScreenshotEngine>(
                          segments: const [
                            ButtonSegment(
                              value: ScreenshotEngine.localOcr,
                              icon: Icon(Icons.offline_bolt_outlined, size: 16),
                              label: Text('本地 OCR'),
                            ),
                            ButtonSegment(
                              value: ScreenshotEngine.ai,
                              icon: Icon(Icons.auto_awesome_outlined, size: 16),
                              label: Text('AI 识别'),
                            ),
                          ],
                          selected: {_engine},
                          onSelectionChanged: (v) => _setEngine(v.first),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _recognizingOcr
                              ? null
                              : _pickAndRecognizeScreenshot,
                          icon: _recognizingOcr
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.photo_library_outlined),
                          label: Text(
                            _recognizingOcr
                                ? (_engine == ScreenshotEngine.ai
                                      ? '正在 AI 识别截图...'
                                      : '正在本地识别截图...')
                                : '选择账单截图识别',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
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
                          title: const Text('支付页识别（无障碍服务，推荐）'),
                          subtitle: Text(
                            _accessibilityGranted
                                ? '已开启，微信/支付宝支付成功页与账单详情页即时捕获'
                                : '未开启，微信/支付宝前台付款时无系统通知，必须开启此项',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: _bridge.openAccessibilitySettings,
                            child: Text(_accessibilityGranted ? '去管理' : '去开启'),
                          ),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('系统通知使用权（后台补充）'),
                          subtitle: Text(
                            _permissionGranted ? '已授权，可接收后台支付与收款推送' : '未授权，点击前往系统设置开启',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: _bridge.openNotificationListenerSettings,
                            child: Text(_permissionGranted ? '去管理' : '去开启'),
                          ),
                        ),
                        if (!_postNotificationGranted)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('应用通知权限'),
                            subtitle: const Text('用于捕获账单后弹出“点击确认入账”快捷提醒'),
                            trailing: TextButton(
                              onPressed: () async {
                                await _bridge.requestPostNotificationPermission();
                                await _refresh();
                              },
                              child: const Text('允许'),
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
                if (_bridge.isSupported) ...[
                  const SizedBox(height: 12),
                  _card(
                    context,
                    child: Material(
                      color: Colors.transparent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            secondary: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: c.accentSoft,
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                Icons.screen_rotation_alt_rounded,
                                color: c.accent,
                              ),
                            ),
                            title: const Text(
                              '翻转手机识别账单',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              !_flipOcrSupported
                                  ? '当前系统版本低于 Android 11，暂不支持无障碍截屏识图。'
                                  : '正面 → 反面 → 正面翻转手机，自动截屏并用本地离线 OCR 识别账单（需开启无障碍服务）。',
                              style: TextStyle(
                                color: c.muted,
                                fontSize: 12,
                                height: 1.35,
                              ),
                            ),
                            value: _flipOcrSupported && _flipOcrEnabled,
                            onChanged: _flipOcrSupported ? _toggleFlipOcr : null,
                          ),
                          if (_flipOcrSupported && _flipOcrEnabled) ...[
                            const Divider(height: 8),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                '仅在微信 / 支付宝界面生效',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                '推荐开启，更省电且减少日常玩手机误触。',
                                style: TextStyle(color: c.muted, fontSize: 11.5),
                              ),
                              value: _flipOcrPaymentAppsOnly,
                              onChanged: _toggleFlipOcrPaymentAppsOnly,
                            ),
                          ],
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('严格查重（推荐）'),
                            subtitle: const Text(
                              '开启：同日同金额且（同商户或 2 分钟内）自动合并，防止通知与翻转重复入队；关闭：需同商户且 2 分钟内才跳过，适合连刷多笔同金额账单。',
                            ),
                            value: _strictDedupe,
                            onChanged: _toggleStrictDedupe,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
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
                Row(
                  children: [
                    Text(
                      '分类记忆规则 (${_rules.length})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _showRuleEditorDialog(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('添加规则'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_rules.isEmpty)
                  _card(
                    context,
                    child: Text(
                      '确认入账时会自动记住商户对应的分类与账户；你也可以点右上角“添加规则”自定义关键词匹配。',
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
                            onTap: () => _showRuleEditorDialog(existing: rule),
                            title: Text(
                              rule.displayTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${rule.merchant.isNotEmpty && rule.keywords.isNotEmpty ? '关键词：${rule.keywordList.join(" / ")}\n' : ''}'
                              '${rule.income ? '收入' : '支出'} · ${rule.category} · 默认账户：${_accountName(rule.accountId)}（点击编辑）',
                            ),
                            trailing: IconButton(
                              tooltip: '删除规则',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                await _ruleStore.deleteRule(rule.storageKey);
                                await _refresh();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                if (_debugLogs.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    '最近捕获诊断 (${_debugLogs.length})',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _card(
                    context,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final line in _debugLogs.take(8))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              line,
                              style: TextStyle(color: c.muted, fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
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
