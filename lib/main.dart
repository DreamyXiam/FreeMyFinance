import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'be_ui.dart';
import 'ledger.dart';
import 'wallet.dart';
import 'account_editor.dart';
import 'card_number_store.dart';
import 'reports.dart';
import 'csv_export.dart';
import 'backup_crypto.dart';
import 'xlsx_export.dart';
import 'reminders.dart';
import 'remote_rates.dart';
import 'monthly_overview.dart';
import 'ai_analysis.dart';
import 'ai_analysis_panel.dart';
import 'ai_settings.dart';
import 'category_swipe_tile.dart';
import 'account_icon.dart';
import 'lock_controller.dart';
import 'update_checker.dart';
import 'update_download.dart';
import 'update_settings_page.dart';
import 'auto_capture.dart';
import 'auto_capture_page.dart';
import 'category_visuals.dart';
import 'new_year_easter_egg.dart';
import 'spring_festival_easter_egg.dart';
import 'cloud_auth_page.dart';
import 'cloud_sync.dart';
import 'demo_mode.dart';
import 'home_widget_bridge.dart';
import 'launcher_icon_switcher.dart';
import 'my_page.dart';
import 'startup_experience.dart';
import 'theme_controller.dart';
import 'user_avatar.dart';

const navy = beInk, teal = beBlue, canvas = beBackground, ink = beInk;
String currencySymbol(String code) => switch (code) {
  'CNY' => '¥',
  'HKD' => 'HK\$',
  'USD' => 'US\$',
  'EUR' => '€',
  'GBP' => '£',
  _ => code,
};
String money(int cents) => (cents / 100).toStringAsFixed(2);
String uid() => DateTime.now().microsecondsSinceEpoch.toString();
int? parseAmount(String value) {
  final s = value.trim();
  if (!RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(s)) return null;
  final p = s.split('.');
  return int.parse(p[0]) * 100 +
      int.parse(p.length > 1 ? p[1].padRight(2, '0') : '0');
}

int? parseRate(String value) {
  final s = value.trim();
  if (!RegExp(r'^\d{1,4}(\.\d{1,6})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  final n =
      int.parse(parts[0]) * 1000000 +
      int.parse(parts.length > 1 ? parts[1].padRight(6, '0') : '0');
  return n > 0 && n <= 1000000000 ? n : null;
}

int? parseSignedAmount(String value) {
  final text = value.trim();
  if (!text.startsWith('-')) return parseAmount(text);
  final n = parseAmount(text.substring(1));
  return n == null ? null : -n;
}

int? parseBudgetAmount(String value) {
  final text = value.trim();
  if (RegExp(r'^0+(?:\.0{1,2})?$').hasMatch(text)) return 0;
  return parseAmount(text);
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FinanceApp());
}

class FinanceApp extends StatefulWidget {
  const FinanceApp({super.key});
  @override
  State<FinanceApp> createState() => _FinanceAppState();
}

class _FinanceAppState extends State<FinanceApp> with WidgetsBindingObserver {
  final lock = LockController();
  final themeController = ThemeController();
  bool _unlockedOnce = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lock.initialize();
    themeController.initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    lock.dispose();
    themeController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      lock.lock();
    }
  }

  Widget _lockOverlay(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lock_outline, size: 48, color: teal),
          const SizedBox(height: 16),
          const Text(
            'FreeMyFinance 已锁定',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: lock.authenticating
                ? null
                : () async {
                    final ok = await lock.unlock();
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('身份验证未通过')),
                      );
                    }
                  },
            child: const Text('验证身份并解锁'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ThemeScope(
    controller: themeController,
    child: LockScope(
      controller: lock,
      child: AnimatedBuilder(
        animation: themeController,
        builder: (context, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'FreeMyFinance',
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: beTheme(themeController.skin),
          darkTheme: beDarkTheme(themeController.skin),
          themeMode: themeController.mode,
          builder: (context, child) => AnimatedBuilder(
            animation: lock,
            builder: (context, _) {
              if (lock.ready && lock.error == null && !lock.locked) {
                _unlockedOnce = true;
              }
              if (!_unlockedOnce ||
                  !lock.locked ||
                  !lock.ready ||
                  lock.error != null) {
                return child ?? const SizedBox.shrink();
              }
              return Stack(
                children: [
                  Offstage(
                    offstage: true,
                    child: child ?? const SizedBox.shrink(),
                  ),
                  _lockOverlay(context),
                ],
              );
            },
          ),
          home: AnimatedBuilder(
            animation: lock,
            builder: (context, _) {
              if (!lock.ready) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              if (lock.error != null) {
                return Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(lock.error!),
                        TextButton(
                          onPressed: lock.initialize,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              if (lock.locked && !_unlockedOnce) {
                return _lockOverlay(context);
              }
              _unlockedOnce = true;
              return const LoadLedger();
            },
          ),
        ),
      ),
    ),
  );
}

class LockScope extends InheritedNotifier<LockController> {
  const LockScope({
    super.key,
    required LockController controller,
    required super.child,
  }) : super(notifier: controller);
  static LockController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LockScope>()!.notifier!;
  static LockController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LockScope>()?.notifier;
}

class LoadLedger extends StatefulWidget {
  const LoadLedger({super.key});
  @override
  State<LoadLedger> createState() => _LoadLedgerState();
}

class _LoadLedgerState extends State<LoadLedger> {
  late final Future<Ledger> _ledgerFuture = Ledger.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<Ledger>(
    future: _ledgerFuture,
    builder: (context, s) {
      if (s.hasError) {
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '账本读取失败，请保留应用数据并重试。\n${s.error}\n如果设备密钥已经丢失，需要重新安装应用并从之前导出的备份恢复；重新安装会清除当前应用数据。',
              ),
            ),
          ),
        );
      }
      if (!s.hasData) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return Home(ledger: s.data!);
    },
  );
}

class Home extends StatefulWidget {
  final Ledger ledger;
  final CloudSyncController? cloudSync;
  const Home({super.key, required this.ledger, this.cloudSync});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  final visitedTabs = <int>{0};
  bool _generating = false;
  bool _showAccountBalances = true;
  Ledger? _demoLedger;
  bool get _isDemoMode => _demoLedger != null;
  List<ParsedPayment> _pendingCaptures = const [];
  Map<String, LearnedCaptureRule> _captureRules = const {};
  List<ParsedPayment> _savedRealPendingCaptures = const [];
  Map<String, LearnedCaptureRule> _savedRealCaptureRules = const {};
  String search = '',
      accountFilter = '',
      categoryFilter = '',
      displayCurrency = 'CNY';
  DateTime? monthFilter;
  DateTime? dayFilter;
  final searchController = TextEditingController();
  final billController = ScrollController();
  final _autoCaptureBridge = AutoCaptureBridge();
  final _homeWidgetBridge = const HomeWidgetBridge();
  late final CloudSyncController _cloudSync =
      widget.cloudSync ?? CloudSyncController();
  Ledger get ledger => _demoLedger ?? widget.ledger;
  late final Future<void> _cloudInitFuture;
  bool _startupExperienceRan = false;

  @override
  void initState() {
    super.initState();
    ledger.addListener(_update);
    WidgetsBinding.instance.addObserver(this);
    _loadBalanceVisibility();
    _cloudSync.onSettingsRestored = _loadBalanceVisibility;
    _cloudSync.attachLedger(widget.ledger);
    _cloudInitFuture = _cloudSync.initialize();
    _autoCaptureBridge.setChannelHandlers(
      onAction: _handleAutoCaptureAction,
      onSharedImage: _handleSharedImage,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _generateDueBills();
      _checkForUpdates();
      _refreshPendingCaptures();
      _consumePendingNotificationAction();
      _consumeSharedImage();
      _setupIosQuickActions();
      _setupHomeWidget();
      _syncHomeWidget();
      _runStartupExperience();
      maybeAutoTriggerNewYear2027(context);
      maybeAutoTriggerSpringFestival2027(context);
    });
  }

  Future<void> _runStartupExperience() async {
    if (_startupExperienceRan || _isDemoMode) return;
    _startupExperienceRan = true;
    await _cloudInitFuture;
    if (!mounted || _isDemoMode) return;
    unawaited(_cloudSync.syncOnResume(ledger, force: true));
    const store = StartupExperienceStore();
    final hasData = ledger.accounts.isNotEmpty || ledger.entries.isNotEmpty;
    final plan = await store.evaluate(
      isCloudConnected: _cloudSync.isConnected,
      hasExistingLedgerData: hasData,
    );
    if (!mounted) return;

    const previewUpgrade = bool.fromEnvironment('PREVIEW_UPGRADE');

    if (plan.shouldShowOnboarding && mounted) {
      final action = await showOnboardingGuideDialog(context);
      await store.recordOnboardingAction(action);
      if (!mounted) return;
    }

    final hasSeenAuth =
        (await SharedPreferences.getInstance()).getBool(
          StartupExperienceStore.prefHasSeenInitialAuth,
        ) ??
        false;
    if (!mounted) return;
    final shouldPromptRegister =
        plan.shouldOpenRegister ||
        (previewUpgrade && !_cloudSync.isConnected && !hasSeenAuth);
    if (shouldPromptRegister) {
      final goRegister = await showRegisterPromptDialog(context);
      await store.markInitialAuthSeen();
      if (goRegister && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CloudAuthPage(
              sync: _cloudSync,
              ledger: ledger,
              initialRegister: true,
            ),
          ),
        );
      }
      if (!mounted) return;
    }

    final shouldCelebrate = plan.shouldCelebrateUpgrade || previewUpgrade;
    final fromVer = plan.fromVersion.isNotEmpty
        ? plan.fromVersion
        : (previewUpgrade ? '1.0.4' : '');
    if (shouldCelebrate && mounted) {
      await showUpgradeCelebration(
        context,
        fromVersion: fromVer,
        toVersion: appVersion,
        isWelcome: plan.isWelcome && !previewUpgrade,
      );
      if (!mounted) return;
    }

    _maybeRunMonthlyAutoAnalysis();
    _syncServerRatesIfNeeded();
  }

  static const _lastServerRateSyncDayKey = 'last_server_rate_sync_day_v1';

  Future<void> _syncServerRatesIfNeeded() async {
    if (_isDemoMode) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final today =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      if (prefs.getString(_lastServerRateSyncDayKey) == today &&
          ledger.rateSource == 'server' &&
          ledger.manualRates.isNotEmpty) {
        return;
      }
      final client = http.Client();
      try {
        final remote = await RemoteRateClient(
          client,
        ).fetchFromServer(_cloudSync.serverUrl);
        if (!mounted || _isDemoMode) return;
        await ledger.setManualRates(
          remote.rates,
          source: 'server',
          providerTime: remote.providerTime,
        );
        await prefs.setString(_lastServerRateSyncDayKey, today);
      } finally {
        client.close();
      }
    } catch (_) {
      // Silently keep existing rates if offline or server has not published yet.
    }
  }

  bool _runningMonthlyAutoAnalysis = false;

  Future<void> _maybeRunMonthlyAutoAnalysis() async {
    if (_runningMonthlyAutoAnalysis || _isDemoMode) return;
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(aiMonthlyAutoAnalysisEnabledKey) ?? false;
    final lastYm = prefs.getString(aiMonthlyAutoAnalysisLastYmKey);
    final now = DateTime.now();
    if (!shouldRunMonthlyAutoAnalysis(
      now: now,
      enabled: enabled,
      lastRunYm: lastYm,
    )) {
      return;
    }
    _runningMonthlyAutoAnalysis = true;
    final service = AiAnalysisService();
    try {
      const keyStore = AiKeyStore();
      final key = await keyStore.read();
      final hasOwnKey = key != null && key.isNotEmpty;
      var useSharedProxy = false;
      if (!hasOwnKey) {
        if (!_cloudSync.isAccountLoggedIn) return;
        try {
          final quota = await _cloudSync.fetchSharedAiQuota();
          if (!quota.available) return;
          useSharedProxy = true;
        } catch (_) {
          return;
        }
      }
      final ignored = await loadAiIgnoredCategories();
      final cnyAccountIds = ledger.accounts
          .where((a) => a.currency == 'CNY')
          .map((a) => a.id)
          .toSet();
      final report = Report.calculate(
        ledger.entries,
        year: now.year,
        month: now.month,
        allowedAccountIds: cnyAccountIds,
      );
      final summary = service.summary(
        report: report,
        year: now.year,
        month: now.month,
        currency: 'CNY',
        ignoredCategories: ignored,
      );
      final summaryText = jsonEncode(summary);
      final prompt = ledger.aiPrompt.trim();
      if (prompt.isEmpty) return;

      final answer = useSharedProxy
          ? await service.analyzeViaSharedProxy(
              cloudSync: _cloudSync,
              summary: summary,
              prompt: prompt,
            )
          : await service.analyze(
              apiKey: key!,
              summary: summary,
              prompt: prompt,
            );

      final ts = DateTime.now();
      await widget.ledger.addAiAnalysis(
        AiAnalysisRecord(
          id: ts.microsecondsSinceEpoch.toString(),
          createdAt: ts,
          period: summary['period'] as String,
          currency: 'CNY',
          scope: '全部账户（月度自动）',
          prompt: prompt,
          summary: summaryText,
          response: answer,
        ),
      );
      await prefs.setString(aiMonthlyAutoAnalysisLastYmKey, yearMonthKey(now));

      final preview = answer.replaceAll('\n', ' ').trim();
      final body = preview.length > 120
          ? '${preview.substring(0, 120)}...'
          : preview;
      await ReminderService().showMonthlyAnalysisNotification(
        title: '${now.month}月 AI 账单分析已生成',
        body: body,
      );
    } catch (_) {
      // Retry on next launch/resume if network or API failed.
    } finally {
      service.close();
      _runningMonthlyAutoAnalysis = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final themeCtrl = ThemeScope.maybeOf(context);
    if (themeCtrl != null) {
      _cloudSync.attachThemeController(themeCtrl);
    }
  }

  static const _iosQuickActionChannel = MethodChannel(
    'org.freemyfinance.free_my_finance/ios_quick_action',
  );

  Future<void> _setupIosQuickActions() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    _iosQuickActionChannel.setMethodCallHandler((call) async {
      if (call.method == 'onQuickAction' && call.arguments == 'scan') {
        _openQuickScanPage();
      }
    });
    try {
      final pending = await _iosQuickActionChannel.invokeMethod<String>(
        'consumePendingAction',
      );
      if (pending == 'scan' && mounted) {
        _openQuickScanPage();
      }
    } catch (_) {}
  }

  Future<void> _setupHomeWidget() async {
    _homeWidgetBridge.setLaunchActionHandler(_handleHomeWidgetAction);
    final pending = await _homeWidgetBridge.consumeLaunchAction();
    if (pending != null && mounted) {
      _handleHomeWidgetAction(pending);
    }
  }

  void _handleHomeWidgetAction(String action) {
    if (!mounted) return;
    switch (action) {
      case 'add':
        setState(() => tab = 0);
        addEntry();
        break;
      case 'scan':
        _openQuickScanPage();
        break;
      case 'home':
        setState(() => tab = 0);
        break;
    }
  }

  void _syncHomeWidget() {
    final snapshot = HomeWidgetSnapshot.fromLedger(
      ledger,
      showBalances: _showAccountBalances,
      currency: 'CNY',
    );
    _homeWidgetBridge.updateSnapshot(snapshot);
  }

  void _openQuickScanPage() {
    if (!mounted) return;
    if (_isDemoMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('演示模式下已禁用识图与规则修改，请先退出演示模式')),
      );
      return;
    }
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => AutoCapturePage(
              ledger: ledger,
              cloudSync: _cloudSync,
            ),
          ),
        )
        .then((_) => _refreshPendingCaptures());
  }

  Future<void> _consumeSharedImage() async {
    final path = await _autoCaptureBridge.consumeSharedImage();
    if (path != null && mounted) {
      _handleSharedImage(path);
    }
  }

  Future<void> _handleSharedImage(String path) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AutoCapturePage(
          ledger: ledger,
          cloudSync: _cloudSync,
          initialImagePath: path,
        ),
      ),
    );
    await _refreshPendingCaptures();
  }

  Future<void> _consumePendingNotificationAction() async {
    final action = await _autoCaptureBridge.consumePendingAction();
    if (action != null && mounted) {
      _handleAutoCaptureAction(action);
    }
  }

  Future<void> _handleAutoCaptureAction(NotificationAction action) async {
    if (!mounted) return;
    if (action.action == 'confirm') {
      final payments = await _autoCaptureBridge.getPendingPayments();
      if (!mounted) return;
      if (payments.isEmpty) {
        await _refreshPendingCaptures();
        return;
      }
      final payment = payments.firstWhere(
        (p) => p.id == action.captureId,
        orElse: () => payments.first,
      );
      final strictDedupe = await CaptureRuleStore.isStrictDuplicateEnabled();
    if (CaptureRuleStore.isDuplicateInLedger(
      payment,
      ledger,
      strict: strictDedupe,
    )) {
        await _autoCaptureBridge.removePending(payment.id);
        await _refreshPendingCaptures();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('该账单已存在，已自动去重跳过')),
          );
        }
        return;
      }
      final ruleStore = CaptureRuleStore();
      final rules = await ruleStore.loadAll();
      final suggested = ruleStore.suggest(payment, ledger, rules);
      if (suggested.accountId != null &&
          ledger.accounts.any((a) => a.id == suggested.accountId)) {
        try {
          await ledger.addEntry(
            Entry(
              id: 'auto-${DateTime.now().microsecondsSinceEpoch}',
              accountId: suggested.accountId!,
              cents: payment.cents,
              income: payment.income,
              category: suggested.category,
              note: payment.merchant,
              date: payment.capturedAt,
            ),
          );
          final split = payment.merchant.split(RegExp(r'\s+[-—–]\s+'));
          await ruleStore.saveRule(
            LearnedCaptureRule(
              merchant: split.first.trim(),
              keywords: split.length > 1 ? split.sublist(1).join(' ').trim() : '',
              category: suggested.category,
              accountId: suggested.accountId!,
              income: payment.income,
            ),
          );
          await _autoCaptureBridge.removePending(payment.id);
          await _refreshPendingCaptures();
          if (mounted) {
            final sign = payment.income ? '+' : '-';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '已直接记账：${payment.merchant} $sign¥${money(payment.cents)}（${suggested.category}）',
                ),
              ),
            );
          }
          return;
        } catch (_) {
          // Fall through to open AutoCapturePage if direct save fails.
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AutoCapturePage(
            ledger: ledger,
            cloudSync: _cloudSync,
          ),
        ),
      );
      await _refreshPendingCaptures();
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AutoCapturePage(
          ledger: ledger,
          cloudSync: _cloudSync,
          initialEditCaptureId:
              action.action == 'edit' ? action.captureId : null,
        ),
      ),
    );
    await _refreshPendingCaptures();
  }

  void _toggleDemoMode() {
    searchController.clear();
    if (_isDemoMode) {
      _demoLedger?.removeListener(_update);
      _demoLedger = null;
      widget.ledger.addListener(_update);
      setState(() {
        _pendingCaptures = _savedRealPendingCaptures;
        _captureRules = _savedRealCaptureRules;
        search = '';
        accountFilter = '';
        categoryFilter = '';
        monthFilter = null;
        dayFilter = null;
        displayCurrency = 'CNY';
        tab = 0;
      });
      _refreshPendingCaptures();
      _syncHomeWidget();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已退出演示模式，已恢复您的真实账本')),
      );
    } else {
      widget.ledger.removeListener(_update);
      final demo = createDemoLedger();
      demo.addListener(_update);
      setState(() {
        _savedRealPendingCaptures = _pendingCaptures;
        _savedRealCaptureRules = _captureRules;
        _demoLedger = demo;
        _pendingCaptures = createDemoPendingCaptures();
        _captureRules = const {};
        search = '';
        accountFilter = '';
        categoryFilter = '';
        monthFilter = null;
        dayFilter = null;
        displayCurrency = 'CNY';
        tab = 0;
      });
      _syncHomeWidget();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已进入演示模式：所有操作仅在内存生效，不会影响真实数据')),
      );
    }
  }

  Future<void> _refreshPendingCaptures() async {
    if (_isDemoMode || !_autoCaptureBridge.isSupported) return;
    try {
      final items = await _autoCaptureBridge.getPendingPayments();
      final unique = <ParsedPayment>[];
      final strictDedupe = await CaptureRuleStore.isStrictDuplicateEnabled();
      for (final item in items) {
        if (CaptureRuleStore.isDuplicateInLedger(
          item,
          ledger,
          strict: strictDedupe,
        )) {
          await _autoCaptureBridge.removePending(item.id);
        } else {
          unique.add(item);
        }
      }
      final rules = await CaptureRuleStore().loadAll();
      if (mounted) {
        setState(() {
          _pendingCaptures = unique;
          _captureRules = rules;
        });
      }
    } catch (_) {
      // Auto capture is optional.
    }
  }

  Future<void> _confirmPendingCapture(ParsedPayment payment) async {
    if (_isDemoMode) {
      final suggested = CaptureRuleStore().suggest(
        payment,
        ledger,
        _captureRules,
      );
      final accountId =
          suggested.accountId != null &&
              ledger.accounts.any((a) => a.id == suggested.accountId)
          ? suggested.accountId!
          : ledger.accounts.first.id;
      await ledger.addEntry(
        Entry(
          id: 'demo-auto-${DateTime.now().microsecondsSinceEpoch}',
          accountId: accountId,
          cents: payment.cents,
          income: payment.income,
          category: suggested.category,
          note: payment.merchant,
          date: payment.capturedAt,
        ),
      );
      if (mounted) {
        setState(() {
          _pendingCaptures = _pendingCaptures
              .where((p) => p.id != payment.id)
              .toList();
        });
        final sign = payment.income ? '+' : '-';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '演示入账：${payment.merchant} $sign¥${money(payment.cents)}（${suggested.category}）',
            ),
          ),
        );
      }
      return;
    }
    final strictDedupe = await CaptureRuleStore.isStrictDuplicateEnabled();
    if (CaptureRuleStore.isDuplicateInLedger(
      payment,
      ledger,
      strict: strictDedupe,
    )) {
      await _autoCaptureBridge.removePending(payment.id);
      await _refreshPendingCaptures();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('该账单已存在，已自动去重跳过')),
        );
      }
      return;
    }
    final ruleStore = CaptureRuleStore();
    final rules = await ruleStore.loadAll();
    final suggested = ruleStore.suggest(payment, ledger, rules);
    if (suggested.accountId != null &&
        ledger.accounts.any((a) => a.id == suggested.accountId)) {
      try {
        await ledger.addEntry(
          Entry(
            id: 'auto-${DateTime.now().microsecondsSinceEpoch}',
            accountId: suggested.accountId!,
            cents: payment.cents,
            income: payment.income,
            category: suggested.category,
            note: payment.merchant,
            date: payment.capturedAt,
          ),
        );
        final split = payment.merchant.split(RegExp(r'\s+[-—–]\s+'));
        await ruleStore.saveRule(
          LearnedCaptureRule(
            merchant: split.first.trim(),
            keywords: split.length > 1 ? split.sublist(1).join(' ').trim() : '',
            category: suggested.category,
            accountId: suggested.accountId!,
            income: payment.income,
          ),
        );
        await _autoCaptureBridge.removePending(payment.id);
        await _refreshPendingCaptures();
        if (mounted) {
          final sign = payment.income ? '+' : '-';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '已记账：${payment.merchant} $sign¥${money(payment.cents)}（${suggested.category}）',
              ),
            ),
          );
        }
        return;
      } catch (_) {
        // Fall through to editor on error.
      }
    }
    await _editPendingCapture(payment);
  }

  Future<void> _dismissPendingCapture(ParsedPayment payment) async {
    if (_isDemoMode) {
      if (mounted) {
        setState(() {
          _pendingCaptures = _pendingCaptures
              .where((p) => p.id != payment.id)
              .toList();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已忽略演示待确认账单：${payment.merchant}')),
        );
      }
      return;
    }
    await _autoCaptureBridge.removePending(payment.id, forgetFingerprint: true);
    await _refreshPendingCaptures();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已忽略待确认账单：${payment.merchant}')),
      );
    }
  }

  Future<void> _editPendingCapture(ParsedPayment payment) async {
    if (!mounted) return;
    if (_isDemoMode) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('演示待确认账单'),
          content: Text(
            '${payment.source.label} · ${payment.merchant}\n金额：${payment.income ? '+' : '-'}¥${money(payment.cents)}\n\n确认后将记入演示账本（不影响真实数据）。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('确认入账'),
            ),
          ],
        ),
      );
      if (confirm == true) {
        await _confirmPendingCapture(payment);
      }
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AutoCapturePage(
          ledger: ledger,
          cloudSync: _cloudSync,
          initialEditCaptureId: payment.id,
        ),
      ),
    );
    await _refreshPendingCaptures();
  }

  Future<void> _loadBalanceVisibility() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getBool('show_account_balances');
      if (stored != null && mounted && stored != _showAccountBalances) {
        setState(() => _showAccountBalances = stored);
      }
      _syncHomeWidget();
    } catch (_) {
      // Keep default visibility if preferences are unavailable.
    }
  }

  void _toggleBalanceVisibility() {
    final next = !_showAccountBalances;
    setState(() => _showAccountBalances = next);
    _syncHomeWidget();
    SharedPreferences.getInstance()
        .then((prefs) async {
          await prefs.setBool('show_account_balances', next);
          _cloudSync.scheduleAutoPush();
        })
        .catchError((_) {});
  }

  Future<void> _checkForUpdates() async {
    final checker = UpdateChecker();
    try {
      final prefs = await SharedPreferences.getInstance();
      final source = preferredUpdateSource(
        prefs.getString(updateSourcePreferenceKey),
      );
      final update = await checker.check(
        appVersion,
        source: source,
        serverUrl: _cloudSync.serverUrl,
        authToken: _cloudSync.authToken,
      );
      if (!mounted || update == null) return;
      await showDialog<void>(
        context: context,
        builder: (_) => UpdatePrompt(update: update),
      );
    } catch (_) {
      // Offline startup must remain usable.
    } finally {
      checker.close();
    }
  }

  Future<void> _generateDueBills() async {
    if (!mounted || _generating) return;
    _generating = true;
    try {
      await ledger.applyRecurring(DateTime.now());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('到期账单自动生成失败，请在周期账单中重试')));
      }
    } finally {
      _generating = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      maybeAutoTriggerNewYear2027(context);
      maybeAutoTriggerSpringFestival2027(context);
      if (!_isDemoMode) {
        _generateDueBills();
        _refreshPendingCaptures();
        _maybeRunMonthlyAutoAnalysis();
        unawaited(_cloudSync.syncOnResume(ledger));
      }
    }
  }

  @override
  void dispose() {
    _autoCaptureBridge.setChannelHandlers();
    _demoLedger?.removeListener(_update);
    widget.ledger.removeListener(_update);
    if (widget.cloudSync == null) {
      _cloudSync.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    searchController.dispose();
    billController.dispose();
    super.dispose();
  }

  void _openCalendarDay(DateTime date) {
    final target = DateTime(date.year, date.month, date.day);
    final same =
        dayFilter != null &&
        dayFilter!.year == target.year &&
        dayFilter!.month == target.month &&
        dayFilter!.day == target.day;
    searchController.clear();
    setState(() {
      dayFilter = same ? null : target;
      monthFilter = null;
      accountFilter = '';
      categoryFilter = '';
      search = '';
      tab = 0;
    });
  }

  void _update() {
    if (mounted) setState(() {});
    _syncHomeWidget();
  }

  Future<void> exportBackup() async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('导出备份'),
        content: const Text('备份包含账户和账单明细，文件未加密。请选择安全的位置保存。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('继续导出'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;
    try {
      final bytes = utf8.encode(ledger.exportBackup());
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      await SharePlus.instance.share(
        ShareParams(
          title: '导出 FreeMyFinance 备份',
          files: [XFile.fromData(bytes, mimeType: 'application/json')],
          fileNameOverrides: ['FreeMyFinance-backup.json'],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('导出失败，请重试')));
      }
    }
  }

  Future<String?> requestBackupPassword({required bool creating}) async {
    final first = TextEditingController(), confirm = TextEditingController();
    final form = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(creating ? '设置备份密码' : '输入备份密码'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(creating ? '密码无法找回，请妥善保管。' : '输入导出时设置的密码。'),
              const SizedBox(height: 12),
              TextFormField(
                controller: first,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: '备份密码'),
                validator: (v) =>
                    v == null || v.length < 8 ? '至少输入 8 个字符' : null,
              ),
              if (creating) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: confirm,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(labelText: '确认密码'),
                  validator: (v) => v != first.text ? '两次密码不一致' : null,
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, first.text);
            },
            child: const Text('继续'),
          ),
        ],
      ),
    );
    first.dispose();
    confirm.dispose();
    return result;
  }

  Future<void> exportEncryptedBackup() async {
    final password = await requestBackupPassword(creating: true);
    if (password == null || !mounted) return;
    try {
      final encrypted = await encryptBackup(ledger.exportBackup(), password);
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      await SharePlus.instance.share(
        ShareParams(
          title: '导出加密备份',
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(encrypted)),
              mimeType: 'application/json',
            ),
          ],
          fileNameOverrides: ['FreeMyFinance-encrypted-backup.json'],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('加密导出失败，请重试')));
      }
    }
  }

  Future<void> exportTransactions() async {
    try {
      final bytes = [
        0xef,
        0xbb,
        0xbf,
        ...utf8.encode(exportCsv(ledger.accounts, ledger.entries)),
      ];
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      await SharePlus.instance.share(
        ShareParams(
          title: '导出账单 CSV',
          files: [
            XFile.fromData(Uint8List.fromList(bytes), mimeType: 'text/csv'),
          ],
          fileNameOverrides: ['FreeMyFinance-transactions.csv'],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('导出失败，请重试')));
      }
    }
  }

  Future<void> exportExcel() async {
    try {
      final bytes = exportXlsx(ledger.accounts, ledger.entries);
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      await SharePlus.instance.share(
        ShareParams(
          title: '导出账单 Excel',
          files: [
            XFile.fromData(
              Uint8List.fromList(bytes),
              mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ),
          ],
          fileNameOverrides: ['FreeMyFinance-transactions.xlsx'],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('导出失败，请重试')));
      }
    }
  }

  Future<void> importBackup() async {
    try {
      final lock = LockScope.maybeOf(context);
      final file = lock == null
          ? await FilePicker.pickFile()
          : await lock.runWithoutLocking(() => FilePicker.pickFile());
      if (file == null || !mounted) return;
      if ((await file.length() ?? 0) > 10 * 1024 * 1024) {
        throw const FormatException('备份文件超过 10 MB');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        throw const FormatException('备份文件超过 10 MB');
      }
      var contents = utf8.decode(bytes);
      if (!mounted) return;
      final envelope = jsonDecode(contents);
      if (envelope is Map && envelope['format'] == 'FreeMyFinanceEncrypted') {
        final password = await requestBackupPassword(creating: false);
        if (password == null || !mounted) return;
        contents = await decryptBackup(contents, password);
        if (!mounted) return;
      }
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('恢复备份？'),
          content: const Text('恢复会替换当前设备上的所有账户和账单。请先导出当前账本备份。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('替换并恢复'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      await ledger.restoreBackup(contents);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('备份已恢复')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('恢复失败：文件无效或无法读取，当前账本未替换')));
      }
    }
  }

  void _handleToolAction(String value) {
    if (value == 'export') {
      exportBackup();
    } else if (value == 'encrypted') {
      exportEncryptedBackup();
    } else if (value == 'rates') {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => RatesPage(ledger: ledger)),
      );
    } else if (value == 'updates') {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => UpdateSettingsPage(authToken: _cloudSync.authToken),
        ),
      );
    } else if (value == 'demo-mode') {
      _toggleDemoMode();
    } else if (value == 'ai-settings') {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AiSettingsPage(ledger: ledger, cloudSync: _cloudSync),
        ),
      );
    } else if (value == 'storage-security') {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StorageSecurityPage(ledger: ledger),
        ),
      );
    } else if (value == 'theme') {
      final ctrl = ThemeScope.maybeOf(context) ?? ThemeController();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ThemeSettingsPage(controller: ctrl),
        ),
      );
    } else if (value == 'lock') {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LockSettingsPage(controller: LockScope.of(context)),
        ),
      );
    } else if (value == 'reminders') {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const ReminderPage()));
    } else if (value == 'categories') {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => CategoriesPage(ledger: ledger)),
      );
    } else if (value == 'auto-capture') {
      if (_isDemoMode) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('演示模式下已禁用自动记账规则编辑，请先退出演示模式')),
        );
        return;
      }
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => AutoCapturePage(
                ledger: ledger,
                cloudSync: _cloudSync,
              ),
            ),
          )
          .then((_) => _refreshPendingCaptures());
    } else if (value == 'recurring') {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => RecurringPage(ledger: ledger)),
      );
    } else if (value == 'xlsx') {
      exportExcel();
    } else if (value == 'csv') {
      exportTransactions();
    } else {
      importBackup();
    }
  }

  Future<void> addAccount([Account? account]) async {
    if (account == null) {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => AccountTypePicker(ledger: ledger)),
      );
    } else {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => AccountEditorPage(
            ledger: ledger,
            kind: account.kind,
            account: account,
            authenticate: () => LockScope.of(context).verifyIdentity(),
          ),
        ),
      );
    }
  }

  Future<void> addEntry([Entry? entry]) async {
    if (entry != null && entry.transferId.isNotEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('转账请删除后重新记录')));
      return;
    }
    if (ledger.accounts.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先添加一个账户')));
      await addAccount();
      if (!mounted || ledger.accounts.isEmpty) return;
    }
    if (mounted) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => EntryForm(ledger: ledger, entry: entry),
      );
    }
  }

  Future<void> _markPaid(Entry entry) async {
    try {
      await ledger.markPaid(entry.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已标记为已付款')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('标记付款失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = [...ledger.entries]
      ..sort((a, b) => b.date.compareTo(a.date));
    final categoryValues = [
      ...ledger.categoriesFor(false).map((v) => '0:$v'),
      ...ledger.categoriesFor(true).map((v) => '1:$v'),
    ];
    final effectiveCategoryFilter = categoryValues.contains(categoryFilter)
        ? categoryFilter
        : '';
    final accountNames = {
      for (final account in ledger.accounts) account.id: account.name,
    };
    final term = search.trim().toLowerCase();
    final filteredEntries = entries.where((e) {
      return (accountFilter.isEmpty || e.accountId == accountFilter) &&
          (effectiveCategoryFilter.isEmpty ||
              '${e.income ? 1 : 0}:${e.category}' == effectiveCategoryFilter) &&
          (dayFilter == null ||
              (e.date.year == dayFilter!.year &&
                  e.date.month == dayFilter!.month &&
                  e.date.day == dayFilter!.day)) &&
          (monthFilter == null ||
              (e.date.year == monthFilter!.year &&
                  e.date.month == monthFilter!.month)) &&
          (term.isEmpty ||
              '${e.category} ${e.note} ${accountNames[e.accountId] ?? ''}'
                  .toLowerCase()
                  .contains(term));
    }).toList();
    final now = DateTime.now();
    final total = ledger.accounts
        .where((a) => a.currency == displayCurrency && a.includeInNetWorth)
        .fold<int>(0, (s, a) => s + ledger.balance(a.id));
    final activeIconAsset = LauncherIconSwitcher.optionFor(
      ThemeScope.maybeOf(context)?.launcherIconIndex ?? 1,
    ).assetPath;
    String? budgetHint;
    var budgetOverrun = false;
    if (ledger.monthlyBudgetCents > 0) {
      final spent = ledger.expenseFor(now);
      final remain = ledger.monthlyBudgetCents - spent;
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      final daysLeft = (daysInMonth - now.day + 1).clamp(1, 31);
      if (remain >= 0) {
        final perDay = remain ~/ daysLeft;
        budgetHint =
            '本月剩余预算 ¥${money(remain)} · 接下来日均可花 ¥${money(perDay)} / 天';
      } else {
        budgetOverrun = true;
        budgetHint = '本月支出已超预算 ¥${money(-remain)}';
      }
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: BeColors.of(context).background,
        title: AnimatedBuilder(
          animation: _cloudSync,
          builder: (context, _) {
            final userName = _cloudSync.isConnected
                ? _cloudSync.displayIdentity.trim()
                : _cloudSync.nickname.trim();
            final subtitle = _isDemoMode
                ? '演示模式 · 不影响真实数据'
                : (userName.isNotEmpty ? '$userName的财务' : '我的财务');
            return Row(
              children: [
                UserAvatarView(
                  avatarValue: _cloudSync.avatar,
                  fallbackAssetPath: activeIconAsset,
                  size: 32,
                  borderRadius: 11,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'FreeMyFinance',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: BeColors.of(context).ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          letterSpacing: -.5,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _isDemoMode
                              ? BeColors.of(context).accent
                              : BeColors.of(context).muted,
                          fontSize: 10,
                          fontWeight: _isDemoMode
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        actions: [
          if (_isDemoMode)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton.icon(
                onPressed: _toggleDemoMode,
                icon: const Icon(Icons.exit_to_app_rounded, size: 17),
                label: const Text('退出演示'),
                style: TextButton.styleFrom(
                  foregroundColor: BeColors.of(context).accent,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          AnimatedBuilder(
            animation: _cloudSync,
            builder: (context, _) {
              if (!_cloudSync.isConnected) return const SizedBox.shrink();
              return IconButton(
                tooltip: '云同步状态',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        CloudAuthPage(sync: _cloudSync, ledger: ledger),
                  ),
                ),
                icon: _cloudSync.syncing
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _cloudSync.lastError != null
                            ? Icons.cloud_off_rounded
                            : Icons.cloud_done_outlined,
                        color: _cloudSync.lastError != null
                            ? BeColors.of(context).danger
                            : BeColors.of(context).accent,
                        size: 21,
                      ),
              );
            },
          ),
          IconButton(
            onPressed: addTransfer,
            tooltip: '账户转账',
            icon: const Icon(Icons.swap_horiz_rounded),
          ),
          BePressFeedback(
            child: IconButton(
              tooltip: '我的',
              icon: const Icon(Icons.more_horiz_rounded),
              onPressed: () async {
                final action = await Navigator.of(context).push<String>(
                  MaterialPageRoute<String>(
                    builder: (_) => MyPageScreen(
                      ledger: ledger,
                      sync: _cloudSync,
                      isDemoMode: _isDemoMode,
                      onAction: _handleToolAction,
                    ),
                  ),
                );
                _cloudSync.scheduleAutoPush();
                if (action != null && mounted) {
                  _handleToolAction(action);
                }
              },
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(
          index: tab,
          children: [
            ListView.builder(
              controller: billController,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 100),
              itemCount:
                  1 + (filteredEntries.isEmpty ? 1 : filteredEntries.length),
              itemBuilder: (context, index) {
                if (index > 0) {
                  if (filteredEntries.isEmpty) {
                    if (_pendingCaptures.isNotEmpty) {
                      return const SizedBox.shrink();
                    }
                    if (entries.isEmpty) {
                      return const EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: '还没有账单',
                        subtitle: '记下第一笔收入或支出，开始管理财务。',
                      );
                    }
                    return const EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: '没有匹配的账单',
                      subtitle: '试试调整筛选条件，或添加新账单。',
                    );
                  }
                  final entry = filteredEntries[index - 1];
                  return EntryTile(
                    key: ValueKey('bill-${entry.id}'),
                    entry: entry,
                    ledger: ledger,
                    onConfirmDelete: () => _confirmDelete(entry),
                    onDelete: () => ledger.deleteEntry(entry.id),
                    onEdit: () =>
                        entry.pending ? _markPaid(entry) : addEntry(entry),
                  );
                }

                final colors = BeColors.of(context);
                final activeAccountObj = ledger.accounts
                    .where((a) => a.id == accountFilter)
                    .toList();
                final accountLabel = activeAccountObj.isEmpty
                    ? '全部账户'
                    : activeAccountObj.first.name;
                final categoryLabel = effectiveCategoryFilter.isEmpty
                    ? '全部分类'
                    : (effectiveCategoryFilter.startsWith('1:')
                          ? '收入 · ${effectiveCategoryFilter.substring(2)}'
                          : '支出 · ${effectiveCategoryFilter.substring(2)}');
                final hasAnyFilter =
                    search.trim().isNotEmpty ||
                    accountFilter.isNotEmpty ||
                    effectiveCategoryFilter.isNotEmpty ||
                    monthFilter != null ||
                    dayFilter != null;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BeBalanceCard(
                      currency: displayCurrency,
                      balance:
                          '${currencySymbol(displayCurrency)} ${money(total)}',
                      income:
                          '${currencySymbol(displayCurrency)} ${money(ledger.incomeFor(now, currency: displayCurrency))}',
                      expense:
                          '${currencySymbol(displayCurrency)} ${money(ledger.expenseFor(now, currency: displayCurrency))}',
                      currencies: Account.supportedCurrencies,
                      onCurrencyChanged: (value) =>
                          setState(() => displayCurrency = value),
                      showBalance: _showAccountBalances,
                      onToggleBalance: _toggleBalanceVisibility,
                      budgetHint: budgetHint,
                      budgetOverrun: budgetOverrun,
                      estimate:
                          !ledger.accounts.any(
                            (a) => a.currency != 'CNY' && a.includeInNetWorth,
                          )
                          ? '总余额 ¥ ${money(ledger.estimatedCnyCents() ?? 0)}'
                          : (ledger.estimatedCnyCents() == null
                                ? '未设置全部汇率，无法折合人民币'
                                : '总余额（参考折合）¥ ${money(ledger.estimatedCnyCents()!)} · ${ledger.rateSource == 'server' ? '服务器每日汇率' : ledger.rateSource == 'apihz' ? '接口盒子' : '手动汇率'}，非实时'),
                    ),
                    const SizedBox(height: 14),
                    MonthlyOverview(
                      ledger: ledger,
                      currency: displayCurrency,
                      today: now,
                      selectedDay: dayFilter,
                      onDaySelected: _openCalendarDay,
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Text(
                          '账单',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: colors.ink,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${filteredEntries.length} 笔',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: colors.muted,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (hasAnyFilter)
                          TextButton.icon(
                            onPressed: () {
                              searchController.clear();
                              setState(() {
                                search = '';
                                accountFilter = '';
                                categoryFilter = '';
                                monthFilter = null;
                                dayFilter = null;
                              });
                            },
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                            label: const Text('重置筛选'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: searchController,
                      decoration: InputDecoration(
                        hintText: '搜索分类、备注或账户',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: search.isEmpty
                            ? null
                            : IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  searchController.clear();
                                  setState(() => search = '');
                                },
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                      ),
                      onChanged: (v) => setState(() => search = v),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          PopupMenuButton<String>(
                            tooltip: '按账户筛选',
                            onSelected: (v) =>
                                setState(() => accountFilter = v),
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: '',
                                child: Text('全部账户'),
                              ),
                              ...ledger.accounts.map(
                                (a) => PopupMenuItem(
                                  value: a.id,
                                  child: Text(a.name),
                                ),
                              ),
                            ],
                            child: _filterPill(
                              colors,
                              icon: Icons.account_balance_wallet_outlined,
                              label: accountLabel,
                              active: activeAccountObj.isNotEmpty,
                            ),
                          ),
                          const SizedBox(width: 8),
                          PopupMenuButton<String>(
                            tooltip: '按分类筛选',
                            onSelected: (v) =>
                                setState(() => categoryFilter = v),
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: '',
                                child: Text('全部分类'),
                              ),
                              ...ledger.categoriesFor(false).map(
                                    (v) => PopupMenuItem(
                                      value: '0:$v',
                                      child: Text('支出 · $v'),
                                    ),
                                  ),
                              ...ledger.categoriesFor(true).map(
                                    (v) => PopupMenuItem(
                                      value: '1:$v',
                                      child: Text('收入 · $v'),
                                    ),
                                  ),
                            ],
                            child: _filterPill(
                              colors,
                              icon: Icons.category_outlined,
                              label: categoryLabel,
                              active: effectiveCategoryFilter.isNotEmpty,
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () async {
                              final d = await showDatePicker(
                                context: context,
                                initialDate: monthFilter ?? DateTime.now(),
                                firstDate: DateTime(2000),
                                lastDate: DateTime(2100),
                              );
                              if (d != null && mounted) {
                                setState(() {
                                  monthFilter = d;
                                  dayFilter = null;
                                });
                              }
                            },
                            child: _filterPill(
                              colors,
                              icon: Icons.calendar_month_outlined,
                              label: monthFilter == null
                                  ? '选择月份'
                                  : '${monthFilter!.year} 年 ${monthFilter!.month} 月',
                              active: monthFilter != null,
                            ),
                          ),
                          if (monthFilter != null) ...[
                            const SizedBox(width: 4),
                            TextButton(
                              onPressed: () =>
                                  setState(() => monthFilter = null),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('全部日期'),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (dayFilter != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accentSoft,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.event_available_rounded,
                                size: 16,
                                color: colors.accent,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${dayFilter!.year} 年 ${dayFilter!.month} 月 ${dayFilter!.day} 日',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: colors.accent,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    setState(() => dayFilter = null),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text('清除日期'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_pendingCaptures.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '识别待确认（${_pendingCaptures.length}）',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.accent,
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context)
                                .push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => AutoCapturePage(
                                      ledger: ledger,
                                      cloudSync: _cloudSync,
                                    ),
                                  ),
                                )
                                .then((_) => _refreshPendingCaptures()),
                            child: const Text('全部管理'),
                          ),
                        ],
                      ),
                      ..._pendingCaptures.map((payment) {
                        final suggested = CaptureRuleStore().suggest(
                          payment,
                          ledger,
                          _captureRules,
                        );
                        return PendingCaptureTile(
                          key: ValueKey('pending-${payment.id}'),
                          payment: payment,
                          suggestedCategory: suggested.category,
                          onConfirm: () => _confirmPendingCapture(payment),
                          onEdit: () => _editPendingCapture(payment),
                          onDismiss: () => _dismissPendingCapture(payment),
                        );
                      }),
                    ],
                    const SizedBox(height: 10),
                  ],
                );
              },
            ),
            if (visitedTabs.contains(1))
              ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                buildDefaultDragHandles: false,
                proxyDecorator: (child, index, animation) => Material(
                  color: Colors.transparent,
                  elevation: 8,
                  shadowColor: Colors.black26,
                  borderRadius: BorderRadius.circular(20),
                  child: child,
                ),
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: PageTitle('账户', '长按拖动可排序，左滑可删除'),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton.filledTonal(
                              onPressed: _toggleBalanceVisibility,
                              tooltip: _showAccountBalances
                                  ? '隐藏账户余额'
                                  : '显示账户余额',
                              icon: Icon(
                                _showAccountBalances
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => WalletPage(
                                    ledger: ledger,
                                    showBalance: _showAccountBalances,
                                  ),
                                ),
                              ),
                              tooltip: '打开卡包',
                              icon: const Icon(Icons.style_outlined),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              onPressed: addAccount,
                              tooltip: '添加账户',
                              icon: const Icon(Icons.add),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (ledger.accounts.isEmpty)
                      const EmptyState(
                        icon: Icons.credit_card_outlined,
                        title: '添加你的第一个账户',
                        subtitle: '银行卡、现金或电子钱包都可以。',
                      ),
                  ],
                ),
                itemCount: ledger.accounts.length,
                onReorderItem: (oldIndex, newIndex) async {
                  try {
                    await ledger.reorderAccount(oldIndex, newIndex);
                  } catch (_) {
                    if (mounted) {
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        const SnackBar(content: Text('账户排序失败，请重试')),
                      );
                    }
                  }
                },
                itemBuilder: (context, index) {
                  final a = ledger.accounts[index];
                  final colors = BeColors.of(context);
                  return ReorderableDelayedDragStartListener(
                    key: ValueKey('account-order-${a.id}'),
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Dismissible(
                          key: ValueKey('account-dismiss-${a.id}'),
                          direction: DismissDirection.endToStart,
                          background: _swipeDeleteBackground(
                            label: '删除',
                            radius: 20,
                          ),
                          confirmDismiss: (_) => _confirmDeleteAccount(a),
                          onDismissed: (_) => _performDeleteAccount(a),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
                            decoration: BoxDecoration(
                              color: colors.card,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: colors.border),
                            ),
                            child: Row(
                              children: [
                                AccountIcon(
                                  name: a.name,
                                  pngBase64: a.iconPngBase64,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        a.name,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        Account.kindLabels[a.kind] ?? '账户',
                                        style: TextStyle(
                                          color: colors.muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  _showAccountBalances
                                      ? '${currencySymbol(a.currency)} ${money(ledger.balance(a.id))}'
                                      : '••••••',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                    color: colors.ink,
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => addAccount(a),
                                  tooltip: '编辑账户',
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              )
            else
              const SizedBox.shrink(),
            if (visitedTabs.contains(2))
              ReportView(ledger: ledger, cloudSync: _cloudSync)
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
      floatingActionButton: BePressFeedback(
        child: FloatingActionButton.extended(
          onPressed: addEntry,
          backgroundColor: BeColors.of(context).accent,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add),
          label: const Text('记一笔'),
        ),
      ),
      bottomNavigationBar: BeNavigationBar(
        selectedIndex: tab,
        onSelected: (n) => setState(() {
          tab = n;
          visitedTabs.add(n);
        }),
      ),
    );
  }

  Widget _filterPill(
    BeColors colors, {
    required IconData icon,
    required String label,
    required bool active,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: active ? colors.accentSoft : colors.card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: active ? colors.accent : colors.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: active ? colors.accent : colors.muted),
        const SizedBox(width: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 115),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? colors.accent : colors.ink,
            ),
          ),
        ),
        const SizedBox(width: 2),
        Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 16,
          color: active ? colors.accent : colors.muted,
        ),
      ],
    ),
  );

  Future<void> addTransfer() async {
    if (ledger.accounts.length < 2) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('转账需要至少两个账户')));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TransferForm(ledger: ledger),
    );
  }

  Future<bool> _confirmDeleteAccount(Account account) async {
    if (ledger.entries.any((e) => e.accountId == account.id) ||
        ledger.recurring.any((r) => r.accountId == account.id)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('账户仍有关联账单或周期规则，请先处理')));
      return false;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除账户？'),
        content: Text('将删除“${account.name}”。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    return yes == true;
  }

  Future<void> _performDeleteAccount(Account account) async {
    try {
      if (_isDemoMode) {
        await ledger.deleteAccount(account.id);
      } else {
        await AccountWriter(ledger, SecureCardNumberStore()).delete(account);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('删除失败，请重试')));
      }
    }
  }

  Future<bool> _confirmDelete(Entry e) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除这笔账单？'),
        content: Text(
          e.transferId.isEmpty ? '删除后账户余额会重新计算。' : '将同时删除转出和转入记录，并重新计算余额。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    return yes == true;
  }
}

class Summary extends StatelessWidget {
  final String label;
  final int amount;
  final String currency;
  const Summary({
    super.key,
    required this.label,
    required this.amount,
    this.currency = 'CNY',
  });
  @override
  Widget build(BuildContext c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: Color(0xffb8c9d3), fontSize: 12),
      ),
      const SizedBox(height: 6),
      Text(
        '${currencySymbol(currency)} ${money(amount)}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class PageTitle extends StatelessWidget {
  final String title, subtitle;
  const PageTitle(this.title, this.subtitle, {super.key});
  @override
  Widget build(BuildContext c) {
    final colors = BeColors.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 25,
            color: colors.ink,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(subtitle, style: TextStyle(color: colors.muted)),
      ],
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  @override
  Widget build(BuildContext c) {
    final colors = BeColors.of(c);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          Icon(icon, size: 34, color: colors.accent),
          const SizedBox(height: 14),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

Widget _swipeDeleteBackground({
  required String label,
  double radius = 18,
}) => Container(
  alignment: Alignment.centerRight,
  padding: const EdgeInsets.symmetric(horizontal: 22),
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        const Color(0xFFEF4444).withValues(alpha: 0.14),
        const Color(0xFFEF4444).withValues(alpha: 0.72),
        const Color(0xFFDC2626),
      ],
      stops: const [0.0, 0.55, 1.0],
    ),
  ),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
      const SizedBox(width: 6),
      Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
      ),
    ],
  ),
);

class _DashedRRectPainter extends CustomPainter {
  static const double _radius = 18;
  static const double _strokeWidth = 1.4;
  static const double _dashLength = 6;
  static const double _gapLength = 4;
  final Color color;

  const _DashedRRectPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth;
    final rrect = RRect.fromRectAndRadius(
      const Offset(_strokeWidth / 2, _strokeWidth / 2) &
          Size(size.width - _strokeWidth, size.height - _strokeWidth),
      const Radius.circular(_radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + _dashLength).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += _dashLength + _gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color;
}

class PendingCaptureTile extends StatelessWidget {
  final ParsedPayment payment;
  final String suggestedCategory;
  final VoidCallback onConfirm, onEdit, onDismiss;

  const PendingCaptureTile({
    super.key,
    required this.payment,
    required this.suggestedCategory,
    required this.onConfirm,
    required this.onEdit,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext c) {
    final colors = BeColors.of(c);
    final d = payment.capturedAt;
    final dateText =
        '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Dismissible(
          key: ValueKey('dismiss-pending-${payment.id}'),
          direction: DismissDirection.endToStart,
          background: _swipeDeleteBackground(label: '忽略'),
          onDismissed: (_) => onDismiss(),
          child: CustomPaint(
            foregroundPainter: _DashedRRectPainter(
              color: colors.accent.withValues(alpha: 0.72),
            ),
            child: Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Material(
                color: Colors.transparent,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  leading: Builder(
                    builder: (_) {
                      final vis = CategoryVisuals.resolve(
                        suggestedCategory,
                        income: payment.income,
                        isDark: colors.isDark,
                      );
                      return CircleAvatar(
                        backgroundColor: vis.background,
                        child: Icon(vis.icon, color: vis.foreground, size: 19),
                      );
                    },
                  ),
                  onTap: onEdit,
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          suggestedCategory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.accentSoft,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '待确认 · ${payment.source.label}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: colors.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(
                        payment.merchant,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        dateText,
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${payment.income ? '+' : '−'}¥${money(payment.cents)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: payment.income ? colors.success : colors.ink,
                          fontSize: 15,
                        ),
                      ),
                      IconButton(
                        onPressed: onConfirm,
                        tooltip: '直接记账',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.check_circle_outline_rounded,
                          color: colors.accent,
                          size: 21,
                        ),
                      ),
                      IconButton(
                        onPressed: onEdit,
                        tooltip: '编辑详情',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit_outlined, size: 19),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EntryTile extends StatelessWidget {
  final Entry entry;
  final Ledger ledger;
  final Future<bool> Function() onConfirmDelete;
  final VoidCallback onDelete, onEdit;
  const EntryTile({
    super.key,
    required this.entry,
    required this.ledger,
    required this.onConfirmDelete,
    required this.onDelete,
    required this.onEdit,
  });
  @override
  Widget build(BuildContext c) {
    final colors = BeColors.of(c);
    final names = ledger.accounts.where((a) => a.id == entry.accountId);
    final name = names.isEmpty ? '未知账户' : names.first.name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Dismissible(
          key: ValueKey('dismiss-${key ?? 'entry'}-${entry.id}'),
          direction: DismissDirection.endToStart,
          background: _swipeDeleteBackground(label: '删除'),
          confirmDismiss: (_) => onConfirmDelete(),
          onDismissed: (_) => onDelete(),
          child: Container(
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.border),
            ),
            child: Material(
              color: Colors.transparent,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 5,
                ),
                leading: Builder(
                  builder: (_) {
                    final vis = CategoryVisuals.resolve(
                      entry.category,
                      income: entry.income,
                      isDark: colors.isDark,
                    );
                    return CircleAvatar(
                      backgroundColor: vis.background,
                      child: Icon(vis.icon, color: vis.foreground, size: 19),
                    );
                  },
                ),
                onTap: onEdit,
                title: Text(
                  entry.category,
                  maxLines: 2,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text(name, maxLines: 2, softWrap: true),
                    Text(
                      '${entry.date.year}/${entry.date.month.toString().padLeft(2, '0')}/${entry.date.day.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                    if (entry.pending)
                      const Text(
                        '待付款 · 点击标记为已付款',
                        style: TextStyle(color: beBlue, fontSize: 12),
                      ),
                    if (entry.note.isNotEmpty)
                      Text(
                        entry.note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${entry.income ? '+' : '−'}${currencySymbol(names.isEmpty ? 'CNY' : names.first.currency)}${money(entry.cents)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: entry.income ? colors.success : colors.ink,
                        fontSize: 15,
                      ),
                    ),
                    IconButton(
                      onPressed: onEdit,
                      tooltip: entry.pending ? '标记为已付款' : '编辑账单',
                      icon: const Icon(Icons.edit_outlined, size: 20),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EntryForm extends StatefulWidget {
  final Ledger ledger;
  final Entry? entry;
  const EntryForm({super.key, required this.ledger, this.entry});
  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController(),
      note = TextEditingController(),
      categoryInput = TextEditingController(text: '餐饮');
  late String account;
  bool income = false, saving = false;
  String category = '餐饮';
  DateTime date = DateTime.now();
  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    account = e?.accountId ?? widget.ledger.accounts.first.id;
    if (e != null) {
      amount.text = money(e.cents);
      note.text = e.note;
      income = e.income;
      category = e.category;
      categoryInput.text = e.category;
      date = e.date;
    }
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    categoryInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.ledger.categoriesFor(income);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        22,
        4,
        22,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.entry == null ? '记一笔' : '编辑账单',
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  color: BeColors.of(context).ink,
                ),
              ),
              const SizedBox(height: 18),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('支出')),
                  ButtonSegment(value: true, label: Text('收入')),
                ],
                selected: {income},
                onSelectionChanged: (s) => setState(() {
                  income = s.first;
                  category =
                      widget.ledger.categoriesFor(income).firstOrNull ?? '';
                  categoryInput.text = category;
                }),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '金额',
                  prefixText: '',
                ),
                validator: (v) {
                  final n = parseAmount(v ?? '');
                  return n == null || n <= 0 ? '请输入大于零的金额，最多两位小数' : null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: account,
                decoration: const InputDecoration(labelText: '账户'),
                items: widget.ledger.accounts
                    .map(
                      (a) => DropdownMenuItem(
                        value: a.id,
                        child: Text(a.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => account = v!),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: categoryInput,
                maxLength: 30,
                decoration: const InputDecoration(
                  labelText: '分类',
                  hintText: '选择分类或输入新分类，保存后同步到分类管理',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? '请输入分类' : null,
              ),
              Wrap(
                spacing: 6,
                children: categories
                    .map(
                      (v) => ActionChip(
                        label: Text(v),
                        onPressed: () => setState(() {
                          category = v;
                          categoryInput.text = v;
                        }),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: note,
                maxLength: 80,
                decoration: const InputDecoration(labelText: '备注（选填）'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('日期'),
                subtitle: Text(
                  '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                ),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => date = d);
                },
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!form.currentState!.validate()) return;
                        setState(() => saving = true);
                        try {
                          final entry = Entry(
                            id: widget.entry?.id ?? uid(),
                            accountId: account,
                            cents: parseAmount(amount.text)!,
                            income: income,
                            category: categoryInput.text.trim(),
                            note: note.text.trim(),
                            date: date,
                          );
                          if (widget.entry == null) {
                            await widget.ledger.addEntry(entry);
                          } else {
                            await widget.ledger.updateEntry(entry);
                          }
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          if (context.mounted) {
                            setState(() => saving = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('保存失败，请重试')),
                            );
                          }
                        }
                      },
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('保存账单'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ReportView extends StatefulWidget {
  final Ledger ledger;
  final CloudSyncController? cloudSync;
  const ReportView({super.key, required this.ledger, this.cloudSync});
  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  int year = DateTime.now().year, month = DateTime.now().month;
  String account = '', currency = 'CNY';
  Future<void> setBudget() async {
    var budgetInput = money(widget.ledger.monthlyBudgetCents);
    final form = GlobalKey<FormState>();
    final value = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('设置每月预算'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: budgetInput,
            onChanged: (value) => budgetInput = value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '预算金额（元，0 为关闭）'),
            validator: (v) =>
                parseBudgetAmount(v ?? '') == null ? '请输入有效金额' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(c, parseBudgetAmount(budgetInput));
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value != null) {
      try {
        await widget.ledger.setMonthlyBudget(value);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('保存预算失败')));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final years = {
      DateTime.now().year,
      year,
      ...widget.ledger.entries.map((e) => e.date.year),
    }.toList()..sort((a, b) => b.compareTo(a));
    final selectedAccount =
        widget.ledger.accounts.any(
          (a) => a.id == account && a.currency == currency,
        )
        ? account
        : '';
    final r = Report.calculate(
      widget.ledger.entries,
      year: year,
      month: month == 0 ? null : month,
      accountId: selectedAccount.isEmpty ? null : selectedAccount,
      allowedAccountIds: widget.ledger.accounts
          .where((a) => a.currency == currency)
          .map((a) => a.id)
          .toSet(),
    );
    final rows = r.categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final net = r.income - r.expenses;
    final savingsRate = r.income > 0
        ? ((net / r.income) * 100).clamp(-999.0, 100.0)
        : null;
    final nowDt = DateTime.now();
    int periodDays;
    if (month == 0) {
      final isCurrentYear = year == nowDt.year;
      periodDays = isCurrentYear
          ? nowDt.difference(DateTime(year, 1, 1)).inDays + 1
          : DateTime(year + 1, 1, 1).difference(DateTime(year, 1, 1)).inDays;
    } else {
      final isCurrentMonth = year == nowDt.year && month == nowDt.month;
      periodDays = isCurrentMonth
          ? nowDt.day
          : DateTime(year, month + 1, 0).day;
    }
    final dailyAvgExpense = periodDays > 0 ? r.expenses ~/ periodDays : 0;
    final topCategory = rows.isEmpty ? null : rows.first;
    final topShare = (topCategory != null && r.expenses > 0)
        ? ((topCategory.value / r.expenses) * 100).toStringAsFixed(0)
        : null;
    final c = BeColors.of(context);
    final sym = currencySymbol(currency);
    final matchingAccounts = widget.ledger.accounts
        .where((a) => a.currency == currency)
        .toList();
    final selectedAccountName =
        (selectedAccount.isEmpty || matchingAccounts.isEmpty)
        ? '全部账户'
        : matchingAccounts
              .firstWhere(
                (a) => a.id == selectedAccount,
                orElse: () => matchingAccounts.first,
              )
              .name;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
      children: [
        Row(
          children: [
            const Expanded(child: PageTitle('统计', '多维收支结构与预算透视')),
            PopupMenuButton<String>(
              tooltip: '切换统计币种',
              onSelected: (v) => setState(() {
                currency = v;
                account = '';
              }),
              itemBuilder: (_) => Account.supportedCurrencies
                  .map((v) => PopupMenuItem(value: v, child: Text(v)))
                  .toList(),
              child: _reportPill(
                c,
                icon: Icons.paid_outlined,
                label: currency,
                active: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              PopupMenuButton<int>(
                tooltip: '选择年份',
                onSelected: (v) => setState(() => year = v),
                itemBuilder: (_) => years
                    .map((y) => PopupMenuItem(value: y, child: Text('$y 年')))
                    .toList(),
                child: _reportPill(
                  c,
                  icon: Icons.event_note_rounded,
                  label: '$year 年',
                  active: false,
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<int>(
                tooltip: '选择月份',
                onSelected: (v) => setState(() => month = v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 0, child: Text('全年')),
                  ...List.generate(
                    12,
                    (i) => PopupMenuItem(
                      value: i + 1,
                      child: Text('${i + 1} 月'),
                    ),
                  ),
                ],
                child: _reportPill(
                  c,
                  icon: Icons.date_range_rounded,
                  label: month == 0 ? '全年' : '$month 月',
                  active: month != 0,
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: '筛选账户',
                onSelected: (v) => setState(() => account = v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: '', child: Text('全部账户')),
                  ...matchingAccounts.map(
                    (a) => PopupMenuItem(value: a.id, child: Text(a.name)),
                  ),
                ],
                child: _reportPill(
                  c,
                  icon: Icons.account_balance_wallet_outlined,
                  label: selectedAccountName,
                  active: selectedAccount.isNotEmpty,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Bento Block 1: Net Cashflow & 2x2 Metrics
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: c.border),
            boxShadow: [
              BoxShadow(
                color: c.shadow,
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    month == 0 ? '$year 全年净结余' : '$month 月净结余',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: c.muted,
                    ),
                  ),
                  const Spacer(),
                  if (savingsRate != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: net >= 0
                            ? c.successSoft
                            : c.danger.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '结余率 ${savingsRate.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: net >= 0 ? c.success : c.danger,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${net >= 0 ? '+' : '−'}$sym ${money(net.abs())}',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    color: net >= 0 ? c.ink : c.danger,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _bentoMetricTile(
                      c,
                      label: '期间收入',
                      value: '$sym ${money(r.income)}',
                      icon: Icons.south_west_rounded,
                      tint: c.success,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _bentoMetricTile(
                      c,
                      label: '期间支出',
                      value: '$sym ${money(r.expenses)}',
                      icon: Icons.north_east_rounded,
                      tint: c.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _bentoMetricTile(
                      c,
                      label: '日均支出（$periodDays 天）',
                      value: '$sym ${money(dailyAvgExpense)}',
                      icon: Icons.today_rounded,
                      tint: const Color(0xFFD97706),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _bentoMetricTile(
                      c,
                      label: '头号开支分类',
                      value: topCategory == null
                          ? '暂无支出'
                          : '${topCategory.key} ($topShare%)',
                      icon: Icons.pie_chart_outline_rounded,
                      tint: const Color(0xFF7C3AED),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Bento Block 2: Monthly Budget Card
        Builder(
          builder: (context) {
            final budget = widget.ledger.monthlyBudgetCents;
            final spent = widget.ledger.expenseFor(nowDt);
            final remain = budget - spent;
            final daysInMonth = DateTime(nowDt.year, nowDt.month + 1, 0).day;
            final daysLeft = (daysInMonth - nowDt.day + 1).clamp(1, 31);
            final pct = budget > 0
                ? ((spent / budget) * 100).clamp(0.0, 999.0)
                : 0.0;
            return Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          Icons.track_changes_rounded,
                          size: 18,
                          color: c.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              budget == 0
                                  ? '本月人民币预算未设置'
                                  : '本月预算 ¥ ${money(budget)}',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: c.ink,
                              ),
                            ),
                            Text(
                              budget == 0
                                  ? '设置月度上限后自动计算日均可花生活费'
                                  : (remain >= 0
                                        ? '已用 ${pct.toStringAsFixed(0)}% · 剩余 ¥ ${money(remain)} · 日均可花 ¥ ${money(remain ~/ daysLeft)}'
                                        : '本月已支 ¥ ${money(spent)} · 超出预算 ¥ ${money(-remain)}'),
                              style: TextStyle(
                                fontSize: 12,
                                color: remain < 0 && budget > 0
                                    ? c.danger
                                    : c.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: setBudget,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        child: const Text('设置'),
                      ),
                    ],
                  ),
                  if (budget > 0) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        minHeight: 8,
                        value: (spent / budget).clamp(0.0, 1.0),
                        backgroundColor: c.surface,
                        color: remain < 0 ? c.danger : c.accent,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        // Bento Block 3: Category Structure Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '支出分类占比',
                    style: TextStyle(
                      color: c.ink,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  if (rows.isNotEmpty)
                    Text(
                      '共 ${rows.length} 类',
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text(
                      '当前筛选范围内暂无支出记录',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ),
                )
              else ...[
                // Stacked multi-segment proportion bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    height: 11,
                    child: Row(
                      children: [
                        for (var i = 0; i < rows.length; i++) ...[
                          if (i > 0) const SizedBox(width: 2),
                          Expanded(
                            flex: (rows[i].value * 1000 ~/
                                    (r.expenses == 0 ? 1 : r.expenses))
                                .clamp(15, 1000),
                            child: ColoredBox(
                              color: CategoryVisuals.resolve(
                                rows[i].key,
                                income: false,
                                isDark: c.isDark,
                              ).foreground,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 18),
                  Builder(
                    builder: (_) {
                      final item = rows[i];
                      final ratio =
                          r.expenses == 0 ? 0.0 : item.value / r.expenses;
                      final vis = CategoryVisuals.resolve(
                        item.key,
                        income: false,
                        isDark: c.isDark,
                      );
                      return Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: vis.background,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(
                              vis.icon,
                              color: vis.foreground,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        item.key,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: c.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${(ratio * 100).toStringAsFixed(1)}%',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: c.muted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    minHeight: 5,
                                    value: ratio.clamp(0.0, 1.0),
                                    backgroundColor: c.surface,
                                    color: vis.foreground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '$sym ${money(item.value)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                              color: c.ink,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Bento Block 4: AI Analysis Card
        AiAnalysisPanel(
          key: ValueKey('ai-$year-$month-$currency-$selectedAccount'),
          ledger: widget.ledger,
          cloudSync: widget.cloudSync,
          report: r,
          year: year,
          month: month == 0 ? null : month,
          currency: currency,
          singleAccount: selectedAccount.isNotEmpty,
        ),
      ],
    );
  }

  Widget _reportPill(
    BeColors c, {
    required IconData icon,
    required String label,
    required bool active,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: active ? c.accentSoft : c.card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: active ? c.accent : c.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: active ? c.accent : c.muted),
        const SizedBox(width: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? c.accent : c.ink,
            ),
          ),
        ),
        const SizedBox(width: 2),
        Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 16,
          color: active ? c.accent : c.muted,
        ),
      ],
    ),
  );

  Widget _bentoMetricTile(
    BeColors c, {
    required String label,
    required String value,
    required IconData icon,
    required Color tint,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: c.surface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: tint),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: c.ink,
            ),
          ),
        ),
      ],
    ),
  );
}

class TransferForm extends StatefulWidget {
  final Ledger ledger;
  const TransferForm({super.key, required this.ledger});
  @override
  State<TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends State<TransferForm> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController(),
      note = TextEditingController(),
      received = TextEditingController();
  late String from, to;
  DateTime date = DateTime.now();
  bool saving = false;
  @override
  void initState() {
    super.initState();
    from = widget.ledger.accounts[0].id;
    to = widget.ledger.accounts[1].id;
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    received.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      22,
      4,
      22,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Form(
      key: form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '账户转账',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: BeColors.of(context).ink,
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: from,
              decoration: const InputDecoration(labelText: '转出账户'),
              items: widget.ledger.accounts
                  .map(
                    (a) => DropdownMenuItem(value: a.id, child: Text(a.name)),
                  )
                  .toList(),
              onChanged: (v) => setState(() => from = v!),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: to,
              decoration: const InputDecoration(labelText: '转入账户'),
              items: widget.ledger.accounts
                  .map(
                    (a) => DropdownMenuItem(value: a.id, child: Text(a.name)),
                  )
                  .toList(),
              onChanged: (v) => setState(() => to = v!),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '转出金额'),
              validator: (v) {
                final n = parseAmount(v ?? '');
                return n == null || n <= 0 ? '请输入大于零的金额' : null;
              },
            ),
            const SizedBox(height: 12),
            if ((widget.ledger.accounts
                        .where((a) => a.id == from)
                        .firstOrNull
                        ?.currency) !=
                (widget.ledger.accounts
                        .where((a) => a.id == to)
                        .firstOrNull
                        ?.currency)) ...[
              TextFormField(
                controller: received,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '实际到账金额（转入币种）'),
                validator: (v) {
                  final n = parseAmount(v ?? '');
                  return n == null || n <= 0 ? '请输入实际到账金额' : null;
                },
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: note,
              maxLength: 80,
              decoration: const InputDecoration(labelText: '备注（选填）'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('日期'),
              subtitle: Text(
                '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
              ),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (d != null && mounted) setState(() => date = d);
              },
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      if (from == to) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('请选择不同账户')),
                        );
                        return;
                      }
                      setState(() => saving = true);
                      try {
                        final fromAccount = widget.ledger.accounts
                            .where((a) => a.id == from)
                            .firstOrNull;
                        final toAccount = widget.ledger.accounts
                            .where((a) => a.id == to)
                            .firstOrNull;
                        if (fromAccount == null || toAccount == null) {
                          throw StateError('所选账户已不存在，请重新选择');
                        }
                        await widget.ledger.addTransfer(
                          id: uid(),
                          from: from,
                          to: to,
                          cents: parseAmount(amount.text)!,
                          toCents: fromAccount.currency == toAccount.currency
                              ? null
                              : parseAmount(received.text),
                          date: date,
                          note: note.text.trim(),
                        );
                        if (context.mounted) Navigator.pop(context);
                      } catch (_) {
                        if (context.mounted) {
                          setState(() => saving = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('保存失败，请重试')),
                          );
                        }
                      }
                    },
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text('保存转账'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class RecurringPage extends StatefulWidget {
  final Ledger ledger;
  const RecurringPage({super.key, required this.ledger});
  @override
  State<RecurringPage> createState() => _RecurringPageState();
}

class _RecurringPageState extends State<RecurringPage> {
  @override
  void initState() {
    super.initState();
    widget.ledger.addListener(refresh);
  }

  @override
  void dispose() {
    widget.ledger.removeListener(refresh);
    super.dispose();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<void> addRule([Recurring? editing]) async {
    if (widget.ledger.accounts.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先添加账户')));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RecurringForm(ledger: widget.ledger, editing: editing),
    );
  }

  Future<void> apply() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('生成到期账单？'),
        content: const Text('将按周期规则生成截至今天的账单。已生成的月份不会重复生成。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('生成'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      final count = await widget.ledger.applyRecurring(DateTime.now());
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已生成 $count 笔账单')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('生成失败，请检查规则或稍后重试')));
      }
    }
  }

  Future<void> remove(Recurring rule) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除周期规则？'),
        content: const Text('已生成的账单会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (yes == true) {
      try {
        await widget.ledger.deleteRecurring(rule.id);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('删除失败，请重试')));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('周期账单')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: addRule,
      icon: const Icon(Icons.add),
      label: const Text('添加规则'),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
      children: [
        const Text('打开应用时自动生成到期账单。生成后在账单中点击“标记为已付款”。'),
        const SizedBox(height: 10),
        FilledButton.tonal(
          onPressed: widget.ledger.recurring.isEmpty ? null : apply,
          child: const Text('生成至今天'),
        ),
        if (widget.ledger.recurring.isEmpty)
          const EmptyState(
            icon: Icons.repeat,
            title: '还没有周期规则',
            subtitle: '可以添加每周、每月、每季度或每年的固定收支。',
          )
        else
          ...widget.ledger.recurring.map((r) {
            final matchingAccounts = widget.ledger.accounts.where(
              (acc) => acc.id == r.accountId,
            );
            final a = matchingAccounts.isNotEmpty ? matchingAccounts.first : null;
            final accountName = a?.name ?? '未知账户';
            final sym = currencySymbol(a?.currency ?? 'CNY');
            final date =
                '${r.nextDate.year}-${r.nextDate.month.toString().padLeft(2, '0')}-${r.nextDate.day.toString().padLeft(2, '0')}';
            final endText = r.endDate == null
                ? ''
                : ' · 截止 ${r.endDate!.year}-${r.endDate!.month.toString().padLeft(2, '0')}-${r.endDate!.day.toString().padLeft(2, '0')}';
            final statusText = r.isExpired ? '已结束' : '下次 $date';
            return Card(
              child: ListTile(
                onTap: () => addRule(r),
                title: Text(
                  '${r.category} · ${r.income ? '收入' : '支出'} $sym${money(r.cents)}',
                ),
                subtitle: Text(
                  '$accountName · ${const {'weekly': '每周', 'monthly': '每月', 'quarterly': '每季度', 'yearly': '每年'}[r.frequency]} · $statusText$endText${r.note.isEmpty ? '' : ' · ${r.note}'}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: r.enabled,
                      onChanged: (value) async {
                        try {
                          await widget.ledger.setRecurringEnabled(r.id, value);
                          if (value) {
                            final generated = await widget.ledger
                                .applyRecurring(DateTime.now());
                            if (context.mounted && generated > 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('已启用，并生成 $generated 笔到期账单'),
                                ),
                              );
                            }
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('切换失败，请重试')),
                            );
                          }
                        }
                      },
                    ),
                    IconButton(
                      onPressed: () => remove(r),
                      tooltip: '删除规则',
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    ),
  );
}

class RecurringForm extends StatefulWidget {
  final Ledger ledger;
  final Recurring? editing;
  const RecurringForm({super.key, required this.ledger, this.editing});
  @override
  State<RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<RecurringForm> {
  final form = GlobalKey<FormState>();
  late final TextEditingController amount, category, note;
  late String account;
  bool income = false, saving = false, enabled = true;
  String frequency = 'monthly';
  int day = DateTime.now().day;
  DateTime start = DateTime.now();
  DateTime? end;
  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      account = widget.ledger.accounts.any((a) => a.id == e.accountId)
          ? e.accountId
          : widget.ledger.accounts.first.id;
      income = e.income;
      enabled = e.enabled;
      frequency = e.frequency;
      day = e.day;
      start = e.startDate;
      end = e.endDate;
      amount = TextEditingController(text: money(e.cents));
      category = TextEditingController(text: e.category);
      note = TextEditingController(text: e.note);
    } else {
      account = widget.ledger.accounts.first.id;
      start = DateTime(start.year, start.month, start.day);
      day = start.day;
      amount = TextEditingController();
      category = TextEditingController(text: '其他支出');
      note = TextEditingController();
    }
  }

  @override
  void dispose() {
    amount.dispose();
    category.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      22,
      4,
      22,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Form(
      key: form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.editing == null ? '添加周期账单' : '编辑周期账单',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: BeColors.of(context).ink,
              ),
            ),
            const SizedBox(height: 14),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('支出')),
                ButtonSegment(value: true, label: Text('收入')),
              ],
              selected: {income},
              onSelectionChanged: (v) => setState(() {
                income = v.first;
                category.text = income ? '其他收入' : '其他支出';
              }),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: account,
              decoration: const InputDecoration(labelText: '账户'),
              items: widget.ledger.accounts
                  .map(
                    (a) => DropdownMenuItem(
                      value: a.id,
                      child: Text('${a.name} · ${a.currency}'),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => account = v!),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '金额'),
              validator: (v) {
                final n = parseAmount(v ?? '');
                return n == null || n <= 0 ? '请输入大于零的金额' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: category,
              maxLength: 30,
              decoration: const InputDecoration(labelText: '分类'),
              validator: (v) => v == null || v.trim().isEmpty ? '请输入分类' : null,
            ),
            Wrap(
              spacing: 6,
              children: <String>{
                ...widget.ledger.categoriesFor(income),
                ...(income
                    ? const ['薪水', '生活费', '副业收入', '投资回报', '其他收入']
                    : const ['订阅', 'AI/软件', '固定生活支出', '其他费用']),
              }
                  .take(8)
                  .map(
                    (label) => ActionChip(
                      label: Text(label),
                      onPressed: () => setState(() => category.text = label),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: frequency,
              decoration: const InputDecoration(labelText: '频率'),
              items: const [
                DropdownMenuItem(value: 'weekly', child: Text('每周')),
                DropdownMenuItem(value: 'monthly', child: Text('每月')),
                DropdownMenuItem(value: 'quarterly', child: Text('每季度')),
                DropdownMenuItem(value: 'yearly', child: Text('每年')),
              ],
              onChanged: (value) => setState(() => frequency = value!),
            ),
            if (frequency != 'weekly') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: day,
                decoration: const InputDecoration(labelText: '发生日（短月取月末）'),
                items: [
                  for (var value = 1; value <= 31; value++)
                    DropdownMenuItem(value: value, child: Text('$value 日')),
                ],
                onChanged: (value) => setState(() => day = value!),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: note,
              maxLength: 80,
              decoration: const InputDecoration(labelText: '备注（选填）'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('开始日期'),
              subtitle: Text(
                '${start.year}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}',
              ),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: start,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (d != null && mounted) {
                  setState(() {
                    start = DateTime(d.year, d.month, d.day);
                    if (end != null && end!.isBefore(start)) {
                      end = null;
                    }
                  });
                }
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('结束日期（可选）'),
              subtitle: Text(
                end == null
                    ? '不设结束日期'
                    : '${end!.year}-${end!.month.toString().padLeft(2, '0')}-${end!.day.toString().padLeft(2, '0')}',
              ),
              trailing: end == null
                  ? const Icon(Icons.calendar_today_outlined)
                  : IconButton(
                      tooltip: '清除结束日期',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => end = null),
                    ),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: end != null && !end!.isBefore(start)
                      ? end!
                      : start,
                  firstDate: start,
                  lastDate: DateTime(2100),
                );
                if (picked != null && mounted) setState(() => end = picked);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('启用'),
              value: enabled,
              onChanged: (value) => setState(() => enabled = value),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      if (end != null && end!.isBefore(start)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('结束日期不能早于开始日期')),
                        );
                        return;
                      }
                      setState(() => saving = true);
                      try {
                        final effectiveDay = frequency == 'weekly'
                            ? start.day
                            : day;
                        final prev = widget.editing;
                        final scheduleUnchanged = prev != null &&
                            prev.startDate == start &&
                            prev.day == effectiveDay &&
                            prev.frequency == frequency;
                        final nextDate = scheduleUnchanged
                            ? prev.nextDate
                            : (prev != null &&
                                  prev.startDate == start &&
                                  prev.frequency == frequency &&
                                  frequency != 'weekly')
                            ? () {
                                final last = DateTime(
                                  prev.nextDate.year,
                                  prev.nextDate.month + 1,
                                  0,
                                ).day;
                                final adjusted = DateTime(
                                  prev.nextDate.year,
                                  prev.nextDate.month,
                                  effectiveDay.clamp(1, last),
                                );
                                return adjusted.isBefore(start)
                                    ? computeNextRecurringDate(
                                        start: start,
                                        day: effectiveDay,
                                        frequency: frequency,
                                      )
                                    : adjusted;
                              }()
                            : computeNextRecurringDate(
                                start: start,
                                day: effectiveDay,
                                frequency: frequency,
                              );
                        final rule = Recurring(
                          id: prev?.id ?? uid(),
                          accountId: account,
                          cents: parseAmount(amount.text)!,
                          income: income,
                          category: category.text.trim(),
                          note: note.text.trim(),
                          day: effectiveDay,
                          nextDate: nextDate,
                          startDate: start,
                          endDate: end,
                          enabled: enabled,
                          frequency: frequency,
                        );
                        if (prev != null) {
                          await widget.ledger.updateRecurring(rule);
                        } else {
                          await widget.ledger.addRecurring(rule);
                        }
                        if (context.mounted) Navigator.pop(context);
                      } catch (_) {
                        if (context.mounted) {
                          setState(() => saving = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('保存失败，请重试')),
                          );
                        }
                      }
                    },
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text('保存规则'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class CategoriesPage extends StatefulWidget {
  final Ledger ledger;
  const CategoriesPage({super.key, required this.ledger});
  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  @override
  void initState() {
    super.initState();
    widget.ledger.addListener(refresh);
  }

  @override
  void dispose() {
    widget.ledger.removeListener(refresh);
    super.dispose();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<void> rename(String oldName, bool income) async {
    var name = oldName;
    final form = GlobalKey<FormState>();
    final next = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('重命名分类'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('将同时修改所有使用该名称的账单和周期规则。'),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: oldName,
                onChanged: (v) => name = v,
                maxLength: 30,
                decoration: const InputDecoration(labelText: '分类名称'),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? '请输入分类名称' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(c, name.trim());
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (next == null || next == oldName) return;
    try {
      await widget.ledger.renameCategory(oldName, next, income: income);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('修改失败，请重试')));
      }
    }
  }

  Future<void> addCategory() async {
    var name = '';
    final form = GlobalKey<FormState>();
    bool income = false;
    final result = await showDialog<(String, bool)>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('新增分类标签'),
          content: Form(
            key: form,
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
                TextFormField(
                  onChanged: (v) => name = v,
                  autofocus: true,
                  maxLength: 30,
                  decoration: const InputDecoration(labelText: '分类名称'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? '请输入分类名称' : null,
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
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(dialogContext, (name.trim(), income));
                }
              },
              child: const Text('添加'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    try {
      await widget.ledger.addCategory(result.$1, income: result.$2);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is StateError ? e.message : '添加失败，请重试')),
        );
      }
    }
  }

  Future<void> deleteCategory(String name, bool income) async {
    final fallback = Ledger.categoryFallbackFor(name, income: income);
    final count =
        widget.ledger.entries
            .where(
              (e) =>
                  e.transferId.isEmpty &&
                  e.income == income &&
                  e.category == name,
            )
            .length +
        widget.ledger.recurring
            .where((r) => r.income == income && r.category == name)
            .length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('删除“$name”？'),
        content: Text(
          count == 0
              ? '此分类标签将从分类管理中移除。'
              : '已有 $count 条账单或周期规则使用此分类，删除后将归入“$fallback”。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.ledger.deleteCategory(name, income: income);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('删除分类失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('分类管理')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addCategory,
        icon: const Icon(Icons.add),
        label: const Text('新增分类'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('这里的标签会同步到记一笔；在记一笔输入的新分类也会自动加入。'),
          for (final income in [false, true]) ...[
            const SizedBox(height: 18),
            Text(
              income ? '收入分类' : '支出分类',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ...widget.ledger
                .categoriesFor(income)
                .map(
                  (name) => CategorySwipeTile(
                    key: ValueKey(
                      'category-${income ? 'income' : 'expense'}-$name',
                    ),
                    name: name,
                    onEdit: () => rename(name, income),
                    onDelete: () => deleteCategory(name, income),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class ReminderPage extends StatefulWidget {
  const ReminderPage({super.key});
  @override
  State<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends State<ReminderPage> {
  bool enabled = false, busy = true;
  int minutes = 20 * 60;
  final service = ReminderService();
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        enabled = p.getBool('daily_reminder_enabled') ?? false;
        minutes = p.getInt('daily_reminder_minutes') ?? 1200;
        busy = false;
      });
    }
  }

  Future<void> configure() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
    if (selected == null || !mounted) return;
    setState(() => busy = true);
    try {
      final value = selected.hour * 60 + selected.minute;
      final granted = await service.enable(value);
      if (!mounted) return;
      setState(() {
        if (granted) {
          enabled = true;
          minutes = value;
        }
        busy = false;
      });
      if (!granted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('通知权限未开启，请在系统设置中允许通知')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('设置提醒失败，请检查系统通知权限')));
      }
    }
  }

  Future<void> disable() async {
    setState(() => busy = true);
    try {
      await service.disable();
      if (mounted) {
        setState(() {
          enabled = false;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('关闭提醒失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('记账提醒')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SwitchListTile(
          title: const Text('每日记账提醒'),
          subtitle: Text(
            enabled
                ? '每天 ${TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context)}'
                : '开启后选择提醒时间',
          ),
          value: enabled,
          onChanged: busy
              ? null
              : (v) {
                  if (v) {
                    configure();
                  } else {
                    disable();
                  }
                },
        ),
        if (enabled)
          TextButton.icon(
            onPressed: busy ? null : configure,
            icon: const Icon(Icons.schedule),
            label: const Text('更改时间'),
          ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('提醒内容不包含账单金额。通知时间可能因系统省电设置稍有延迟；周期账单仍需在应用内手动生成。'),
        ),
      ],
    ),
  );
}

class LockSettingsPage extends StatelessWidget {
  final LockController controller;
  const LockSettingsPage({super.key, required this.controller});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('应用锁')),
    body: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SwitchListTile(
            title: const Text('使用设备身份验证'),
            subtitle: const Text('使用设备的指纹、人脸或锁屏密码解锁'),
            value: controller.enabled,
            onChanged: controller.authenticating
                ? null
                : (value) async {
                    final ok = await controller.setEnabled(value);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('身份验证未通过，设置未更改')),
                      );
                    }
                  },
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('应用锁用于限制打开应用，不会加密手机中的账本文件。导出时可选择加密备份。切换到后台会重新锁定。'),
          ),
        ],
      ),
    ),
  );
}

class StorageSecurityPage extends StatefulWidget {
  final Ledger ledger;
  const StorageSecurityPage({super.key, required this.ledger});
  @override
  State<StorageSecurityPage> createState() => _StorageSecurityPageState();
}

class _StorageSecurityPageState extends State<StorageSecurityPage> {
  bool busy = false;
  Future<void> enable() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('启用本地加密？'),
        content: const Text(
          '请先导出并妥善保存备份。加密密钥由设备保管；卸载应用、清除数据或设备密钥丢失后，可能只能从备份恢复。此功能尚需安卓真机验证。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('已备份，启用加密'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.ledger.enableLocalEncryption();
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('本地账本加密已启用')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('加密未完成，请保留应用数据并检查备份')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('本地账本加密')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ListTile(
          leading: const Icon(Icons.enhanced_encryption_outlined),
          title: Text(
            widget.ledger.localEncryptionEnabled ? '本地账本已加密' : '本地账本未加密',
          ),
          subtitle: const Text('账本数据使用设备保管的密钥加密；导出文件的保护方式由导出选项决定。'),
        ),
        const SizedBox(height: 16),
        if (!widget.ledger.localEncryptionEnabled)
          FilledButton(
            onPressed: busy ? null : enable,
            child: const Text('启用本地加密'),
          ),
        const SizedBox(height: 16),
        const Text(
          '请定期导出加密备份并保管密码。卸载应用或清除应用数据可能同时删除账本和设备密钥。当前版本不支持在应用内关闭本地加密。',
        ),
      ],
    ),
  );
}

class RatesPage extends StatefulWidget {
  final Ledger ledger;
  const RatesPage({super.key, required this.ledger});
  @override
  State<RatesPage> createState() => _RatesPageState();
}

class _RatesPageState extends State<RatesPage> {
  final form = GlobalKey<FormState>();
  late Map<String, TextEditingController> fields;
  bool busy = false;
  String? fetchedProviderTime;
  String fetchedSource = 'manual';
  final secureRates = const FlutterSecureStorage();
  @override
  void initState() {
    super.initState();
    fetchedSource = widget.ledger.rateSource;
    fetchedProviderTime =
        (widget.ledger.rateSource == 'server' ||
            widget.ledger.rateSource == 'apihz')
        ? widget.ledger.rateProviderTime
        : null;
    fields = {
      for (final code in Account.supportedCurrencies.where((c) => c != 'CNY'))
        code: TextEditingController(
          text: widget.ledger.manualRates.containsKey(code)
              ? (widget.ledger.manualRates[code]! / 1000000).toStringAsFixed(6)
              : '',
        ),
    };
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.ledger.setManualRates(
        {
          for (final e in fields.entries)
            if (e.value.text.trim().isNotEmpty) e.key: parseRate(e.value.text)!,
        },
        source: fetchedProviderTime == null ? 'manual' : fetchedSource,
        providerTime: fetchedProviderTime,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('保存汇率失败')));
      }
    }
  }

  Future<void> fetchFromServer() async {
    setState(() => busy = true);
    final client = http.Client();
    try {
      final prefs = await SharedPreferences.getInstance();
      final customUrl = prefs.getString('cloud_sync_server_url_v1')?.trim();
      final serverUrl = (customUrl != null && customUrl.isNotEmpty)
          ? customUrl
          : defaultCloudSyncServerUrl;
      final result = await RemoteRateClient(client).fetchFromServer(serverUrl);
      if (!mounted) return;
      setState(() {
        for (final e in result.rates.entries) {
          fields[e.key]?.text = (e.value / 1000000).toStringAsFixed(6);
        }
        fetchedProviderTime = result.providerTime;
        fetchedSource = 'server';
        busy = false;
      });
      await widget.ledger.setManualRates(
        result.rates,
        source: 'server',
        providerTime: result.providerTime,
      );
      final now = DateTime.now();
      await prefs.setString(
        'last_server_rate_sync_day_v1',
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已同步服务器每日最新汇率')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('获取服务器汇率失败，请稍后重试；原汇率未改变')));
      }
    } finally {
      client.close();
    }
  }

  Future<void> fetchRates() async {
    String savedId = '', savedKey = '';
    try {
      savedId = await secureRates.read(key: 'apihz_user_id') ?? '';
      savedKey = await secureRates.read(key: 'apihz_user_key') ?? '';
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法读取已保存的接口凭据')));
      }
      return;
    }
    if (!mounted) return;
    final id = TextEditingController(
          text: savedId.isEmpty ? '88888888' : savedId,
        ),
        key = TextEditingController(
          text: savedKey.isEmpty ? '88888888' : savedKey,
        );
    var remember = savedId.isNotEmpty && savedKey.isNotEmpty;
    final credentials =
        await showDialog<({String id, String key, bool remember})>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setDialog) => AlertDialog(
              title: const Text('获取每日汇率'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('使用接口盒子的个人 ID 和密钥，仅请求各币种兑换 1 元的参考汇率。'),
                    const SizedBox(height: 12),
                    TextField(
                      controller: id,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '用户 ID'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: key,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: '通讯密钥'),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: remember,
                      onChanged: (v) => setDialog(() => remember = v ?? false),
                      title: const Text('在本机安全保存凭据'),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, (
                    id: id.text.trim(),
                    key: key.text,
                    remember: remember,
                  )),
                  child: const Text('获取'),
                ),
              ],
            ),
          ),
        );
    id.dispose();
    key.dispose();
    if (credentials == null || !mounted) return;
    setState(() => busy = true);
    final client = http.Client();
    try {
      final result = await RemoteRateClient(client)
          .fetch(credentials.id, credentials.key);
      try {
        if (credentials.remember) {
          await secureRates.write(key: 'apihz_user_id', value: credentials.id);
          await secureRates.write(
            key: 'apihz_user_key',
            value: credentials.key,
          );
        } else {
          await secureRates.delete(key: 'apihz_user_id');
          await secureRates.delete(key: 'apihz_user_key');
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('汇率已获取，但凭据设置未保存')));
        }
      }
      if (!mounted) return;
      setState(() {
        for (final e in result.rates.entries) {
          fields[e.key]?.text = (e.value / 1000000).toStringAsFixed(6);
        }
        fetchedProviderTime = result.providerTime;
        fetchedSource = 'apihz';
        busy = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('汇率已获取，请核对后保存')));
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('获取汇率失败，请检查凭据或网络；原汇率未改变')));
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('汇率设置')),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('每日汇率默认由服务器统一推送（免配置 API Key），也可手动覆盖保存。'),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: busy ? null : fetchFromServer,
            icon: const Icon(Icons.cloud_download_outlined),
            label: const Text('从服务器同步每日汇率'),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : fetchRates,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('使用接口盒子（高级备用）'),
            ),
          ),
          if (fetchedProviderTime != null)
            Text(
              '来源：${fetchedSource == 'server' ? '服务器每日汇率' : '接口盒子'} · 数据时间：$fetchedProviderTime',
              style: const TextStyle(color: beMuted, fontSize: 12),
            ),
          if (widget.ledger.ratesUpdatedAt != null)
            Text(
              '上次保存：${widget.ledger.ratesUpdatedAt!.year}-${widget.ledger.ratesUpdatedAt!.month.toString().padLeft(2, '0')}-${widget.ledger.ratesUpdatedAt!.day.toString().padLeft(2, '0')}',
            ),
          const SizedBox(height: 16),
          ...fields.entries.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextFormField(
                controller: e.value,
                onChanged: (_) {
                  if (fetchedProviderTime != null) {
                    setState(() => fetchedProviderTime = null);
                  }
                },
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: '1 ${e.key} = 人民币'),
                validator: (v) =>
                    (v ?? '').trim().isEmpty || parseRate(v!) != null
                    ? null
                    : '请输入大于零且不超过 1000 的汇率，最多六位小数',
              ),
            ),
          ),
          FilledButton(
            onPressed: busy ? null : save,
            child: const Text('保存汇率'),
          ),
        ],
      ),
    ),
  );
}
