import 'dart:convert';

import 'package:flutter/material.dart';

import 'ai_analysis.dart';
import 'ai_history_page.dart';
import 'ai_prompts.dart';
import 'ai_settings.dart';
import 'be_ui.dart';
import 'cloud_sync.dart';
import 'ledger.dart';
import 'reports.dart';
import 'simple_markdown.dart';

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
  late final keyStore = widget.keyStore ?? const AiKeyStore();
  bool busy = false;
  String? result;
  Set<String> _ignoredCategories = {};

  @override
  void initState() {
    super.initState();
    _reloadIgnoredCategories();
  }

  Future<void> _reloadIgnoredCategories() async {
    final loaded = await loadAiIgnoredCategories();
    if (mounted) {
      setState(() => _ignoredCategories = loaded);
    }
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
      }
      if (!mounted) return;
      final confirmedPrompt = widget.ledger.aiPrompt.trim();
      if (confirmedPrompt.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('请先在「提示词与设置」中填写分析提示词'),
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
              ).then((_) {
                if (mounted) _reloadIgnoredCategories();
              }),
            ),
          ),
        );
        return;
      }
      final confirmedIgnored = await loadAiIgnoredCategories();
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
                      activeIgnoredCount > 0
                          ? '视角：${preset?.title ?? '自定义提示词'} · 已忽略 $activeIgnoredCount 项'
                          : '视角：${preset?.title ?? '自定义提示词'}',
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
                    builder: (_) => AiSettingsPage(
                      ledger: widget.ledger,
                      cloudSync: widget.cloudSync,
                    ),
                  ),
                ).then((_) {
                  if (mounted) _reloadIgnoredCategories();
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
            SelectionArea(
              child: SimpleMarkdownView(
                data: result!,
                baseStyle: TextStyle(color: c.ink, fontSize: 13.5, height: 1.55),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
