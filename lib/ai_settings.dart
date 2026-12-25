import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_analysis.dart';
import 'ai_prompts.dart';
import 'ai_usage.dart';
import 'be_ui.dart';
import 'cloud_sync.dart';
import 'ledger.dart';
import 'screenshot_capture.dart';

class AiKeyStore {
  static const keyName = 'deepseek_api_key';
  final FlutterSecureStorage storage;
  const AiKeyStore({this.storage = const FlutterSecureStorage()});
  Future<String?> read() => storage.read(key: keyName);
  Future<void> write(String key) => storage.write(key: keyName, value: key);
  Future<void> delete() => storage.delete(key: keyName);
}

class AiSettingsPage extends StatefulWidget {
  final Ledger ledger;
  final AiKeyStore? keyStore;
  final http.Client? httpClient;
  final CloudSyncController? cloudSync;
  const AiSettingsPage({
    super.key,
    required this.ledger,
    this.keyStore,
    this.httpClient,
    this.cloudSync,
  });
  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  late final keyStore = widget.keyStore ?? const AiKeyStore();
  final keyController = TextEditingController();
  late final TextEditingController promptController;
  bool configured = false, busy = true, visible = false, testingKey = false;
  AiUsageStats usage = const AiUsageStats();
  ScreenshotEngine screenshotEngine = ScreenshotEngine.localOcr;
  Set<String> ignoredCategories = {};
  bool monthlyAutoAnalysisEnabled = false;
  SharedAiQuota? sharedQuota;
  bool loadingQuota = false;
  String? quotaError;

  @override
  void initState() {
    super.initState();
    promptController = TextEditingController(text: widget.ledger.aiPrompt)
      ..addListener(() {
        if (mounted) setState(() {});
      });
    load();
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final engine = preferredScreenshotEngine(
        prefs.getString(screenshotEnginePreferenceKey),
      );
      final ignored = await loadAiIgnoredCategories();
      final autoMonthly = prefs.getBool(aiMonthlyAutoAnalysisEnabledKey) ?? false;
      final key = await keyStore.read();
      final stats = await const AiUsageStore().load();
      if (mounted) {
        setState(() {
          configured = key != null && key.isNotEmpty;
          usage = stats;
          screenshotEngine = engine;
          ignoredCategories = ignored;
          monthlyAutoAnalysisEnabled = autoMonthly;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法读取已保存的 API Key')));
      }
    } finally {
      if (mounted) {
        _refreshSharedQuota();
      }
    }
  }

  Future<void> _refreshSharedQuota() async {
    final sync = widget.cloudSync;
    if (sync == null || !sync.isAccountLoggedIn) {
      if (mounted) {
        setState(() {
          sharedQuota = null;
          loadingQuota = false;
          quotaError = null;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        loadingQuota = true;
        quotaError = null;
      });
    }
    try {
      final quota = await sync.fetchSharedAiQuota();
      if (mounted) {
        setState(() {
          sharedQuota = quota;
          loadingQuota = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loadingQuota = false;
          quotaError = friendlyCloudError(e);
        });
      }
    }
  }

  Future<void> _setScreenshotEngine(ScreenshotEngine next) async {
    setState(() => screenshotEngine = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      screenshotEnginePreferenceKey,
      next == ScreenshotEngine.ai ? 'ai' : 'local_ocr',
    );
  }

  Future<void> _toggleIgnoredCategory(String category) async {
    final next = Set<String>.from(ignoredCategories);
    if (next.contains(category)) {
      next.remove(category);
    } else {
      next.add(category);
    }
    setState(() => ignoredCategories = next);
    await saveAiIgnoredCategories(next);
  }

  Future<void> _setMonthlyAutoAnalysis(bool enabled) async {
    setState(() => monthlyAutoAnalysisEnabled = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(aiMonthlyAutoAnalysisEnabledKey, enabled);
  }

  Future<void> testConnection() async {
    setState(() => testingKey = true);
    final client = widget.httpClient ?? http.Client();
    try {
      final candidate = keyController.text.trim().isNotEmpty
          ? keyController.text.trim()
          : await keyStore.read();
      if (candidate == null || candidate.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('请先输入或保存 API Key')));
        }
        return;
      }
      final sw = Stopwatch()..start();
      final resp = await client
          .post(
            Uri.https('api.deepseek.com', '/chat/completions'),
            headers: {
              'Authorization': 'Bearer $candidate',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': 'deepseek-flash',
              'messages': const [
                {'role': 'user', 'content': 'ping'},
              ],
              'max_tokens': 4,
            }),
          )
          .timeout(const Duration(seconds: 12));
      sw.stop();
      if (!mounted) return;
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          await const AiUsageStore().recordFromResponseBody(decoded);
        }
        final nextStats = await const AiUsageStore().load();
        if (mounted) {
          setState(() => usage = nextStats);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('连接成功！deepseek-flash 响应耗时 ${sw.elapsedMilliseconds} ms'),
            ),
          );
        }
      } else if (resp.statusCode == 401 || resp.statusCode == 403) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('API Key 无效或未授权，请核对')));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('接口返回异常（HTTP ${resp.statusCode}）')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('网络请求超时或失败，请检查网络连接')));
      }
    } finally {
      if (widget.httpClient == null) client.close();
      if (mounted) setState(() => testingKey = false);
    }
  }

  Future<void> resetUsage() async {
    await const AiUsageStore().reset();
    if (mounted) {
      setState(() => usage = const AiUsageStats());
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已清零 Token 用量统计')));
    }
  }

  String _formatTokens(int count) {
    if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(2)}M';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
    return '$count';
  }

  @override
  void dispose() {
    keyController.dispose();
    promptController.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final prompt = promptController.text.trim();
    if (prompt.isEmpty || prompt.length > 2000) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('提示词长度须为 1 至 2000 字')));
      return;
    }
    setState(() => busy = true);
    try {
      if (keyController.text.trim().isNotEmpty) {
        await keyStore.write(keyController.text.trim());
      }
      await widget.ledger.setAiPrompt(prompt);
      if (!mounted) return;
      keyController.clear();
      setState(() => busy = false);
      await load();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('AI 分析设置已保存')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
      }
    }
  }

  Future<void> removeKey() async {
    setState(() => busy = true);
    try {
      await keyStore.delete();
      if (mounted) {
        setState(() {
          configured = false;
          busy = false;
          keyController.clear();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('删除 API Key 失败')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = BeColors.of(context);
    final activePreset = matchBuiltInAiPrompt(promptController.text);
    return Scaffold(
      appBar: AppBar(title: const Text('AI 助手与提示词设置')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildSharedQuotaCard(c),
            const SizedBox(height: 14),
            _bentoCard(
              c,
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
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          Icons.key_rounded,
                          color: c.accent,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'DeepSeek API Key',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: configured ? c.successSoft : c.surface,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          configured ? '已在此设备安全保存' : '尚未设置',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: configured ? c.success : c.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: keyController,
                    obscureText: !visible,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: configured ? '新 Key（留空则保持现有）' : '输入 API Key',
                      suffixIcon: IconButton(
                        tooltip: visible ? '隐藏 Key' : '显示 Key',
                        onPressed: () => setState(() => visible = !visible),
                        icon: Icon(
                          visible
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy || testingKey ? null : testConnection,
                        icon: testingKey
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.bolt_rounded, size: 17),
                        label: Text(testingKey ? '测试中...' : '测试连通性'),
                      ),
                      const Spacer(),
                      if (configured)
                        TextButton(
                          onPressed: busy ? null : removeKey,
                          style: TextButton.styleFrom(
                            foregroundColor: c.danger,
                          ),
                          child: const Text('删除已保存的 Key'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'API Key 仅保存在本机硬件安全存储中，不写入账本备份或云同步数据。',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _bentoCard(
              c,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.document_scanner_outlined, color: c.accent, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '截图一键记账引擎',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<ScreenshotEngine>(
                    segments: const [
                      ButtonSegment<ScreenshotEngine>(
                        value: ScreenshotEngine.localOcr,
                        icon: Icon(Icons.offline_bolt_outlined, size: 17),
                        label: Text('本地离线 OCR'),
                      ),
                      ButtonSegment<ScreenshotEngine>(
                        value: ScreenshotEngine.ai,
                        icon: Icon(Icons.auto_awesome_outlined, size: 17),
                        label: Text('DeepSeek 视觉 AI'),
                      ),
                    ],
                    selected: {screenshotEngine},
                    onSelectionChanged: (s) => _setScreenshotEngine(s.first),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    screenshotEngine == ScreenshotEngine.localOcr
                        ? '默认使用本机离线中文 OCR 识别账单截图，免流量、不消耗 API Token。'
                        : '使用 deepseek-flash 多模态能力解析复杂账单截图，消耗计入下方统计。',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _bentoCard(
              c,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded, color: c.accent, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '内置分析风格模板（点击一键套用）',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '预设 ${builtInAiPrompts.length} 套针对不同人群与场景的分析视角，套用后可在下方自由微调，记得点击底部「保存设置」。',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: builtInAiPrompts.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.72,
                        ),
                    itemBuilder: (context, i) {
                      final p = builtInAiPrompts[i];
                      final selected = activePreset?.id == p.id;
                      return Material(
                        color: selected ? c.accentSoft : c.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: selected ? c.accent : c.border,
                            width: selected ? 1.6 : 1.0,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: ValueKey('ai-preset-${p.id}'),
                          onTap: () => setState(
                            () => promptController.text = p.prompt,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      p.icon,
                                      size: 16,
                                      color: selected ? c.accent : c.ink,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        p.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: selected ? c.accent : c.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  p.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: c.muted,
                                    height: 1.25,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text(
                        '默认分析提示词',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setState(
                          () => promptController.text = defaultAiAnalysisPrompt,
                        ),
                        child: const Text('恢复预设提示词'),
                      ),
                    ],
                  ),
                  TextField(
                    controller: promptController,
                    maxLines: 7,
                    minLines: 4,
                    maxLength: 2000,
                    decoration: const InputDecoration(hintText: '希望 AI 如何分析账单？'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _bentoCard(
              c,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.filter_alt_off_outlined,
                        color: c.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ignoredCategories.isNotEmpty
                              ? '忽略分类（已排除 ${ignoredCategories.length} 项）'
                              : '忽略分类（分析时排除）',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (ignoredCategories.isNotEmpty)
                        TextButton(
                          onPressed: () async {
                            setState(() => ignoredCategories = {});
                            await saveAiIgnoredCategories({});
                          },
                          child: const Text('清空'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '选中的支出分类不会计入 AI 账单分析的汇总金额与占比（例如房租、代付、转账等大额固定项）。',
                    style: TextStyle(color: c.muted, fontSize: 12, height: 1.4),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cat in ({
                        ...widget.ledger.expenseCategories,
                        ...ignoredCategories,
                      }.toList()))
                        FilterChip(
                          label: Text(
                            cat,
                            style: TextStyle(
                              fontSize: 12,
                              decoration: ignoredCategories.contains(cat)
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          selected: ignoredCategories.contains(cat),
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _toggleIgnoredCategory(cat),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _bentoCard(
              c,
              child: Material(
                color: Colors.transparent,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.event_repeat_rounded,
                      color: c.accent,
                      size: 19,
                    ),
                  ),
                  title: const Text(
                    '每月 30 号自动运行分析',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    '每月 30 号（2 月为月末）自动分析本月账单并推送通知，默认使用上方提示词与忽略分类。',
                    style: TextStyle(
                      color: c.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  value: monthlyAutoAnalysisEnabled,
                  onChanged: busy ? null : _setMonthlyAutoAnalysis,
                ),
              ),
            ),
            const SizedBox(height: 14),
            _bentoCard(
              c,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.speed_rounded, color: c.accent, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Token 用量与估算费用',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (usage.requests > 0)
                        TextButton(
                          onPressed: resetUsage,
                          child: const Text('清零统计'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '累计 Token',
                                style: TextStyle(color: c.muted, fontSize: 11),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatTokens(usage.totalTokens),
                                style: TextStyle(
                                  color: c.ink,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.accentSoft,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '估算金额',
                                style: TextStyle(color: c.accent, fontSize: 11),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '¥ ${usage.estimatedYuan.toStringAsFixed(4)}',
                                style: TextStyle(
                                  color: c.accent,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '累计调用 ${usage.requests} 次 · 命中 ${_formatTokens(usage.cacheHitTokens)} · 未命中 ${_formatTokens(usage.cacheMissTokens)} · 输出 ${_formatTokens(usage.outputTokens)}',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'deepseek-flash 计价（元/百万 tokens）：空闲(00:30-08:30) 0.02 / 1 / 4；高峰 0.04 / 2 / 8。',
                    style: TextStyle(color: c.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy ? null : save,
              child: const Padding(
                padding: EdgeInsets.all(15),
                child: Text('保存设置'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSharedQuotaCard(BeColors c) {
    final sync = widget.cloudSync;
    final loggedIn = sync != null && sync.isAccountLoggedIn;
    final q = sharedQuota;
    final progress = (q != null && q.limit > 0)
        ? (q.used / q.limit).clamp(0.0, 1.0)
        : 0.0;
    return _bentoCard(
      c,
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
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.cloud_done_outlined,
                  color: c.accent,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '本月共享免费 AI 额度',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (q != null && q.month.isNotEmpty)
                      Text(
                        '${q.month} · ${q.model.isNotEmpty ? q.model : '共享通道'}',
                        style: TextStyle(fontSize: 11, color: c.muted),
                      ),
                  ],
                ),
              ),
              if (loggedIn)
                IconButton(
                  tooltip: '刷新本月额度',
                  onPressed: loadingQuota ? null : _refreshSharedQuota,
                  icon: loadingQuota
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.refresh_rounded, color: c.accent, size: 20),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (!loggedIn)
            Text(
              '登录云同步账号后，可从服务器查看并使用每月免费共享 AI 次数（无需自行填写 API Key）。',
              style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.4),
            )
          else if (loadingQuota && q == null)
            Text(
              '正在从服务器获取本月免费额度...',
              style: TextStyle(color: c.muted, fontSize: 12.5),
            )
          else if (quotaError != null && q == null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    quotaError!,
                    style: TextStyle(color: c.danger, fontSize: 12.5),
                  ),
                ),
                TextButton(
                  onPressed: _refreshSharedQuota,
                  child: const Text('重试'),
                ),
              ],
            )
          else if (q == null || !q.enabled || !q.configured)
            Text(
              '服务端当前未开启共享 AI 额度，可填入自己的 DeepSeek API Key 使用。',
              style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.4),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${q.remaining}',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: q.remaining > 0 ? c.accent : c.danger,
                    height: 1.0,
                  ),
                ),
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '/ ${q.limit} 次剩余（本月已用 ${q.used} 次）',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: c.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: c.surface,
                valueColor: AlwaysStoppedAnimation<Color>(
                  q.remaining > 0 ? c.accent : c.danger,
                ),
              ),
            ),
            if (q.totalTokens > 0) ...[
              const SizedBox(height: 8),
              Text(
                '本月共享通道累计消耗：${_formatTokens(q.totalTokens)} tokens（优先使用您填写的个人 API Key）',
                style: TextStyle(color: c.muted, fontSize: 11.5),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _bentoCard(BeColors c, {required Widget child}) => Container(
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
    child: child,
  );
}
