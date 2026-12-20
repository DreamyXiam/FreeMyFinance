import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_analysis.dart';
import 'ai_history_page.dart';
import 'ai_prompts.dart';
import 'ai_settings.dart';
import 'be_ui.dart';
import 'cloud_sync.dart';
import 'ledger.dart';
import 'reports.dart';

class AiAnalysisPanel extends StatefulWidget {
  final Ledger ledger;
  final Report report;
  final int year;
  final int? month;
  final String currency;
  final bool singleAccount;
  final AiKeyStore? keyStore;
  final CloudSyncController? cloudSync;
  final AiAnalysisService Function()? serviceFactory;
  const AiAnalysisPanel({
    super.key,
    required this.ledger,
    required this.report,
    required this.year,
    required this.month,
    required this.currency,
    required this.singleAccount,
    this.keyStore,
    this.cloudSync,
    this.serviceFactory,
  });
  @override
  State<AiAnalysisPanel> createState() => _AiAnalysisPanelState();
}

class _AiAnalysisPanelState extends State<AiAnalysisPanel> {
  static const _ignoredCategoriesPrefKey = 'ai_ignored_categories_v1';
  late final keyStore = widget.keyStore ?? const AiKeyStore();
  bool busy = false;
  String? result;
  Set<String> _ignoredCategories = {};

  @override
  void initState() {
    super.initState();
    _loadIgnoredCategories().then((loaded) {
      if (mounted && loaded.isNotEmpty) {
        setState(() => _ignoredCategories = loaded);
      }
    });
  }

  List<String> _availableCategories() {
    final names = <String>{
      ...widget.report.categories.keys,
      ..._ignoredCategories.where(widget.report.categories.containsKey),
    };
    if (names.isEmpty) {
      names.addAll(widget.ledger.expenseCategories);
    }
    return names.toList();
  }

  Future<void> _toggleIgnoredCategory(String category) async {
    final next = Set<String>.from(_ignoredCategories);
    if (next.contains(category)) {
      next.remove(category);
    } else {
      next.add(category);
    }
    setState(() => _ignoredCategories = next);
    await _saveIgnoredCategories(next);
  }

  Future<Set<String>> _loadIgnoredCategories() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_ignoredCategoriesPrefKey) ?? const [])
          .toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveIgnoredCategories(Set<String> ignored) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = ignored.toList()..sort();
      await prefs.setStringList(_ignoredCategoriesPrefKey, list);
    } catch (_) {}
  }

  Future<void> run() async {
    final service = widget.serviceFactory?.call() ?? AiAnalysisService();
    try {
      final key = await keyStore.read();
      final hasOwnKey = key != null && key.isNotEmpty;
      final cloudSync = widget.cloudSync;
      SharedAiQuota? sharedQuota;
      var useSharedProxy = false;

      if (!hasOwnKey) {
        if (cloudSync != null && cloudSync.isAccountLoggedIn) {
          try {
            sharedQuota = await cloudSync.fetchSharedAiQuota();
            if (sharedQuota.available) {
              useSharedProxy = true;
            }
          } catch (_) {
            // Fall through to helpful prompt below.
          }
        }
        if (!mounted) return;
        if (!useSharedProxy) {
          final msg = sharedQuota != null && sharedQuota.enabled && sharedQuota.configured
              ? '本月共享免费 AI 额度已用完（${sharedQuota.used}/${sharedQuota.limit} 次），可填入自己的 API Key 继续使用'
              : '请先登录云账号领取每月免费 AI 额度，或在设置中填写自己的 DeepSeek API Key';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              action: SnackBarAction(
                label: '去设置',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => AiSettingsPage(ledger: widget.ledger),
                  ),
                ),
              ),
            ),
          );
          return;
        }
      }
      if (!mounted) return;
      final selectedIgnored = Set<String>.from(_ignoredCategories);
      final categoryNames = _availableCategories();
      final promptCtrl = TextEditingController(text: widget.ledger.aiPrompt);
      ({String prompt, Set<String> ignored})? confirmed;
      try {
        confirmed = await showDialog<({String prompt, Set<String> ignored})>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              final activePreset = matchBuiltInAiPrompt(promptCtrl.text);
              final previewSummary = service.summary(
                report: widget.report,
                year: widget.year,
                month: widget.month,
                currency: widget.currency,
                ignoredCategories: selectedIgnored,
              );
              final previewText = jsonEncode(previewSummary);
              final activeIgnoredCount = categoryNames
                  .where(selectedIgnored.contains)
                  .length;
              return AlertDialog(
                title: const Text('AI 分析账单'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        useSharedProxy && sharedQuota != null
                            ? '将使用云端共享免费额度（本月剩余 ${sharedQuota.remaining}/${sharedQuota.limit} 次），仅发送收支与分类汇总，不会发送账户名称、卡号或逐笔账单。'
                            : '将向 DeepSeek 发送当前筛选范围的收支及分类汇总。不会发送账户名称、卡号、备注或逐笔账单；调用可能产生 API 费用。',
                        style: const TextStyle(fontSize: 12.5, height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final preset in builtInAiPrompts)
                            ChoiceChip(
                              label: Text(
                                preset.title,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              selected: activePreset?.id == preset.id,
                              visualDensity: VisualDensity.compact,
                              showCheckmark: false,
                              onSelected: (_) => setDialogState(
                                () => promptCtrl.text = preset.prompt,
                              ),
                            ),
                        ],
                      ),
                      if (categoryNames.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                activeIgnoredCount > 0
                                    ? '忽略分类（已忽略 $activeIgnoredCount 项）'
                                    : '忽略分类（点击排除不计入分析）',
                                style: Theme.of(dialogContext)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (activeIgnoredCount > 0)
                              TextButton(
                                onPressed: () => setDialogState(
                                  () => selectedIgnored.clear(),
                                ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 0,
                                  ),
                                  minimumSize: const Size(0, 28),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text(
                                  '清空',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final cat in categoryNames)
                              FilterChip(
                                label: Text(
                                  cat,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    decoration: selectedIgnored.contains(cat)
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                selected: selectedIgnored.contains(cat),
                                visualDensity: VisualDensity.compact,
                                onSelected: (ignored) => setDialogState(() {
                                  if (ignored) {
                                    selectedIgnored.add(cat);
                                  } else {
                                    selectedIgnored.remove(cat);
                                  }
                                }),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: promptCtrl,
                        onChanged: (_) => setDialogState(() {}),
                        minLines: 4,
                        maxLines: 7,
                        maxLength: 2000,
                        decoration: const InputDecoration(labelText: '分析提示词'),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '发送的账单汇总：$previewText',
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, (
                      prompt: promptCtrl.text.trim(),
                      ignored: Set<String>.from(selectedIgnored),
                    )),
                    child: const Text('发送并分析'),
                  ),
                ],
              );
            },
          ),
        );
      } finally {
        promptCtrl.dispose();
      }
      if (!mounted || confirmed == null) return;
      final confirmedPrompt = confirmed.prompt;
      final confirmedIgnored = confirmed.ignored;
      if (confirmedPrompt.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请填写分析提示词')));
        return;
      }
      await _saveIgnoredCategories(confirmedIgnored);
      if (mounted) {
        setState(() => _ignoredCategories = Set<String>.from(confirmedIgnored));
      }
      final summary = service.summary(
        report: widget.report,
        year: widget.year,
        month: widget.month,
        currency: widget.currency,
        ignoredCategories: confirmedIgnored,
      );
      final summaryText = jsonEncode(summary);
      setState(() {
        busy = true;
        result = null;
      });
      final answer = useSharedProxy && cloudSync != null
          ? await service.analyzeViaSharedProxy(
              cloudSync: cloudSync,
              summary: summary,
              prompt: confirmedPrompt,
            )
          : await service.analyze(
              apiKey: key!,
              summary: summary,
              prompt: confirmedPrompt,
            );
      if (!mounted) return;
      setState(() => result = answer);
      try {
        final now = DateTime.now();
        await widget.ledger.addAiAnalysis(
          AiAnalysisRecord(
            id: now.microsecondsSinceEpoch.toString(),
            createdAt: now,
            period: summary['period'] as String,
            currency: widget.currency,
            scope: widget.singleAccount ? '单个账户' : '全部账户',
            prompt: confirmedPrompt,
            summary: summaryText,
            response: answer,
          ),
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('分析完成，但保存历史记录失败')));
        }
      }
    } on AiAnalysisException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('分析失败，请检查设置后重试')));
      }
    } finally {
      service.close();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final preset = matchBuiltInAiPrompt(widget.ledger.aiPrompt);
    final availableCats = _availableCategories();
    final activeIgnoredCount = availableCats
        .where(_ignoredCategories.contains)
        .length;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.border),
        boxShadow: [
          BoxShadow(
            color: c.shadow,
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  color: c.accent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI 智能诊断',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    Text(
                      '视角：${preset?.title ?? '自定义提示词'}',
                      style: TextStyle(fontSize: 11.5, color: c.muted),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: busy ? null : run,
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(busy ? '分析中' : '开始分析'),
              ),
            ],
          ),
          if (availableCats.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.filter_alt_off_outlined,
                  size: 15,
                  color: activeIgnoredCount > 0 ? c.accent : c.muted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    activeIgnoredCount > 0
                        ? '忽略分类（已排除 $activeIgnoredCount 项）'
                        : '忽略分类（点击排除不计入分析）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: activeIgnoredCount > 0 ? c.accent : c.muted,
                    ),
                  ),
                ),
                if (activeIgnoredCount > 0)
                  TextButton(
                    onPressed: () async {
                      setState(() => _ignoredCategories = {});
                      await _saveIgnoredCategories({});
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 0,
                      ),
                      minimumSize: const Size(0, 26),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('清空', style: TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final cat in availableCats)
                  FilterChip(
                    label: Text(
                      cat,
                      style: TextStyle(
                        fontSize: 11.5,
                        decoration: _ignoredCategories.contains(cat)
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    selected: _ignoredCategories.contains(cat),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) => _toggleIgnoredCategory(cat),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => AiHistoryPage(ledger: widget.ledger),
                  ),
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.history_rounded, size: 17),
                label: Text('历史记录 (${widget.ledger.aiHistory.length})'),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => AiSettingsPage(ledger: widget.ledger),
                  ),
                ).then((_) {
                  if (mounted) setState(() {});
                }),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text('提示词与设置'),
              ),
            ],
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(),
            ),
          if (result != null) ...[
            const Divider(height: 22),
            SelectableText(
              result!,
              style: TextStyle(color: c.ink, fontSize: 13.5, height: 1.55),
            ),
          ],
        ],
      ),
    );
  }
}
