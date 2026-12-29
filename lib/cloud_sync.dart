import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'auto_capture.dart';
import 'backup_crypto.dart';
import 'ledger.dart';
import 'screenshot_capture.dart';
import 'theme_controller.dart';
import 'update_checker.dart';

const defaultCloudSyncServerUrl = 'https://8.133.211.34:4434';
const _legacyDefaultCloudSyncServerUrls = {
  'http://8.133.211.34:4433',
  'https://8.133.211.34:4433',
  'http://sync.dexyumc0.bond:4433',
  'https://sync.dexyumc0.bond:4433',
  'https://sync.sitmc.club',
  'http://frp-six.com:42599',
  'https://frp-six.com:42599',
};

enum CloudSyncMode { none, account, webdav }

enum CloudSyncOutcome { upToDate, pulled, pushed, merged, skipped }

dynamic _canonicalizeJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return <String, dynamic>{
      for (final k in keys) k: _canonicalizeJson(value[k]),
    };
  }
  if (value is List) {
    return [for (final item in value) _canonicalizeJson(item)];
  }
  return value;
}

String _canonicalJson(Object? value) => jsonEncode(_canonicalizeJson(value));

bool _jsonEqual(Object? a, Object? b) => _canonicalJson(a) == _canonicalJson(b);

List<Map<String, dynamic>> _mergeEntityListById({
  required List<Map<String, dynamic>> localList,
  required List<Map<String, dynamic>> remoteList,
  required List<Map<String, dynamic>> baseList,
  Map<String, dynamic> Function(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  )?
  onBothEdited,
}) {
  final localById = <String, Map<String, dynamic>>{};
  final remoteById = <String, Map<String, dynamic>>{};
  final baseById = <String, Map<String, dynamic>>{};
  final order = <String>[];

  for (final item in remoteList) {
    final id = (item['id'] as String? ?? '').trim();
    if (id.isEmpty) continue;
    remoteById[id] = item;
    if (!order.contains(id)) order.add(id);
  }
  for (final item in localList) {
    final id = (item['id'] as String? ?? '').trim();
    if (id.isEmpty) continue;
    localById[id] = item;
    if (!order.contains(id)) order.add(id);
  }
  for (final item in baseList) {
    final id = (item['id'] as String? ?? '').trim();
    if (id.isEmpty) continue;
    baseById[id] = item;
  }

  final merged = <Map<String, dynamic>>[];
  for (final id in order) {
    final local = localById[id];
    final remote = remoteById[id];
    final base = baseById[id];

    if (local != null && remote != null) {
      if (_jsonEqual(local, remote)) {
        merged.add(Map<String, dynamic>.from(local));
      } else if (base != null) {
        final localChanged = !_jsonEqual(local, base);
        final remoteChanged = !_jsonEqual(remote, base);
        if (!localChanged && remoteChanged) {
          merged.add(Map<String, dynamic>.from(remote));
        } else if (localChanged && !remoteChanged) {
          merged.add(Map<String, dynamic>.from(local));
        } else {
          merged.add(
            onBothEdited != null
                ? onBothEdited(local, remote)
                : Map<String, dynamic>.from(local),
          );
        }
      } else {
        merged.add(
          onBothEdited != null
              ? onBothEdited(local, remote)
              : Map<String, dynamic>.from(local),
        );
      }
    } else if (local != null) {
      // Only present locally: keep if newly added, or if edited locally after remote deleted it.
      if (base == null || !_jsonEqual(local, base)) {
        merged.add(Map<String, dynamic>.from(local));
      }
    } else if (remote != null) {
      // Only present remotely: keep if newly added, or if edited remotely after local deleted it.
      if (base == null || !_jsonEqual(remote, base)) {
        merged.add(Map<String, dynamic>.from(remote));
      }
    }
  }
  return merged;
}

List<String> _mergeStringList3Way({
  required List<String> local,
  required List<String> remote,
  required List<String> base,
}) {
  final localSet = local.toSet();
  final remoteSet = remote.toSet();
  final baseSet = base.toSet();
  final out = <String>[];
  void addUnique(String v) {
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }

  for (final v in remote) {
    if (localSet.contains(v) || !baseSet.contains(v)) {
      addUnique(v);
    }
  }
  for (final v in local) {
    if (remoteSet.contains(v) || !baseSet.contains(v)) {
      addUnique(v);
    }
  }
  return out;
}

/// Performs a 3-way merge of two FreeMyFinance ledger backup JSON payloads using an
/// optional common ancestor (`baseJson`). Preserves concurrent additions from both
/// devices, respects single-side deletions when `baseJson` is known, and guarantees
/// all referenced accounts remain intact.
String mergeLedgerBackups({
  required String localJson,
  required String remoteJson,
  String? baseJson,
}) {
  final local = jsonDecode(localJson);
  final remote = jsonDecode(remoteJson);
  if (local is! Map<String, dynamic> || remote is! Map<String, dynamic>) {
    return remoteJson;
  }
  Map<String, dynamic>? base;
  if (baseJson != null && baseJson.trim().isNotEmpty) {
    try {
      final decodedBase = jsonDecode(baseJson);
      if (decodedBase is Map<String, dynamic>) base = decodedBase;
    } catch (_) {}
  }

  List<Map<String, dynamic>> mapList(Map<String, dynamic>? src, String key) {
    final raw = src?[key];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) item,
    ];
  }

  List<String> strList(Map<String, dynamic>? src, String key) {
    final raw = src?[key];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }

  final localAccounts = mapList(local, 'accounts');
  final remoteAccounts = mapList(remote, 'accounts');
  final baseAccounts = mapList(base, 'accounts');

  final mergedAccounts = _mergeEntityListById(
    localList: localAccounts,
    remoteList: remoteAccounts,
    baseList: baseAccounts,
    onBothEdited: (l, r) {
      final out = Map<String, dynamic>.from(l);
      if ((out['iconPngBase64'] as String? ?? '').isEmpty &&
          (r['iconPngBase64'] as String? ?? '').isNotEmpty) {
        out['iconPngBase64'] = r['iconPngBase64'];
      }
      if ((out['imageUrl'] as String? ?? '').isEmpty &&
          (r['imageUrl'] as String? ?? '').isNotEmpty) {
        out['imageUrl'] = r['imageUrl'];
      }
      return out;
    },
  );

  final mergedEntries = _mergeEntityListById(
    localList: mapList(local, 'entries'),
    remoteList: mapList(remote, 'entries'),
    baseList: mapList(base, 'entries'),
  );
  mergedEntries.sort((a, b) {
    final da = DateTime.tryParse(a['date'] as String? ?? '') ?? DateTime(1970);
    final db = DateTime.tryParse(b['date'] as String? ?? '') ?? DateTime(1970);
    return db.compareTo(da);
  });

  final mergedRecurring = _mergeEntityListById(
    localList: mapList(local, 'recurring'),
    remoteList: mapList(remote, 'recurring'),
    baseList: mapList(base, 'recurring'),
  );

  // Guarantee referential integrity: never drop an account still referenced by a kept entry or recurring rule.
  final accountIds = <String>{
    for (final a in mergedAccounts) (a['id'] as String? ?? ''),
  };
  final fallbackAccounts = <String, Map<String, dynamic>>{
    for (final a in remoteAccounts)
      if ((a['id'] as String? ?? '').isNotEmpty) a['id'] as String: a,
    for (final a in localAccounts)
      if ((a['id'] as String? ?? '').isNotEmpty) a['id'] as String: a,
  };
  for (final item in [...mergedEntries, ...mergedRecurring]) {
    final aid = (item['accountId'] as String? ?? '').trim();
    if (aid.isNotEmpty && !accountIds.contains(aid)) {
      final restored = fallbackAccounts[aid];
      if (restored != null) {
        mergedAccounts.add(Map<String, dynamic>.from(restored));
        accountIds.add(aid);
      }
    }
  }

  final mergedAiHistory = _mergeEntityListById(
    localList: mapList(local, 'aiHistory'),
    remoteList: mapList(remote, 'aiHistory'),
    baseList: const [],
  );
  mergedAiHistory.sort((a, b) {
    final da =
        DateTime.tryParse(a['createdAt'] as String? ?? '') ?? DateTime(1970);
    final db =
        DateTime.tryParse(b['createdAt'] as String? ?? '') ?? DateTime(1970);
    return db.compareTo(da);
  });

  dynamic pickScalar(String key) {
    final lv = local[key];
    final rv = remote[key];
    if (_jsonEqual(lv, rv)) return lv;
    if (base != null) {
      final bv = base[key];
      if (_jsonEqual(lv, bv) && !_jsonEqual(rv, bv)) return rv;
      if (_jsonEqual(rv, bv) && !_jsonEqual(lv, bv)) return lv;
    }
    return lv ?? rv;
  }

  // Pick newer exchange rate bundle by ratesUpdatedAt timestamp.
  final localRatesAt = DateTime.tryParse(
    local['ratesUpdatedAt'] as String? ?? '',
  );
  final remoteRatesAt = DateTime.tryParse(
    remote['ratesUpdatedAt'] as String? ?? '',
  );
  final useRemoteRates =
      remoteRatesAt != null &&
      (localRatesAt == null || remoteRatesAt.isAfter(localRatesAt));
  final ratesSource = useRemoteRates ? remote : local;

  final mergedExpenseCats = _mergeStringList3Way(
    local: strList(local, 'expenseCategories'),
    remote: strList(remote, 'expenseCategories'),
    base: strList(base, 'expenseCategories'),
  );
  final mergedIncomeCats = _mergeStringList3Way(
    local: strList(local, 'incomeCategories'),
    remote: strList(remote, 'incomeCategories'),
    base: strList(base, 'incomeCategories'),
  );

  final merged = <String, dynamic>{
    ...remote,
    ...local,
    'format': 'FreeMyFinance',
    'version': math.max(
      (local['version'] as num?)?.toInt() ?? 13,
      (remote['version'] as num?)?.toInt() ?? 13,
    ),
    'expenseCategories': mergedExpenseCats,
    'incomeCategories': mergedIncomeCats,
    'aiPrompt': pickScalar('aiPrompt'),
    'aiHistory': mergedAiHistory,
    'manualRates': ratesSource['manualRates'] ?? const <String, dynamic>{},
    'rateSource': ratesSource['rateSource'] ?? 'manual',
    'rateProviderTime': ratesSource['rateProviderTime'],
    'ratesUpdatedAt': ratesSource['ratesUpdatedAt'],
    'monthlyBudgetCents': pickScalar('monthlyBudgetCents') ?? 0,
    'recurring': mergedRecurring,
    'accounts': mergedAccounts,
    'entries': mergedEntries,
  };
  return jsonEncode(merged);
}

class CloudSnapshotInfo {
  final int revision;
  final int accountCount;
  final int entryCount;
  final int bookkeepingDays;
  final String deviceName;
  final DateTime updatedAt;

  const CloudSnapshotInfo({
    required this.revision,
    required this.accountCount,
    required this.entryCount,
    this.bookkeepingDays = 0,
    required this.deviceName,
    required this.updatedAt,
  });

  factory CloudSnapshotInfo.fromJson(Map<String, dynamic> j) =>
      CloudSnapshotInfo(
        revision: (j['revision'] as num?)?.toInt() ?? 0,
        accountCount: (j['account_count'] as num?)?.toInt() ?? 0,
        entryCount: (j['entry_count'] as num?)?.toInt() ?? 0,
        bookkeepingDays: (j['bookkeeping_days'] as num?)?.toInt() ?? 0,
        deviceName: (j['device_name'] as String? ?? '').trim(),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          ((j['updated_at'] as num?)?.toInt() ?? 0) * 1000,
        ),
      );
}

class CloudMeta {
  final bool hasData;
  final int latestRevision;
  final int accountCount;
  final int entryCount;
  final int bookkeepingDays;
  final String deviceName;
  final DateTime? updatedAt;
  final List<CloudSnapshotInfo> snapshots;

  const CloudMeta({
    required this.hasData,
    this.latestRevision = 0,
    this.accountCount = 0,
    this.entryCount = 0,
    this.bookkeepingDays = 0,
    this.deviceName = '',
    this.updatedAt,
    this.snapshots = const [],
  });

  factory CloudMeta.fromJson(Map<String, dynamic> j) {
    final has = j['has_data'] == true;
    final ts = (j['updated_at'] as num?)?.toInt();
    final snaps = (j['snapshots'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(CloudSnapshotInfo.fromJson)
        .toList();
    return CloudMeta(
      hasData: has,
      latestRevision: (j['latest_revision'] as num?)?.toInt() ?? 0,
      accountCount: (j['account_count'] as num?)?.toInt() ?? 0,
      entryCount: (j['entry_count'] as num?)?.toInt() ?? 0,
      bookkeepingDays: (j['bookkeeping_days'] as num?)?.toInt() ?? 0,
      deviceName: (j['device_name'] as String? ?? '').trim(),
      updatedAt: ts == null || ts <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(ts * 1000),
      snapshots: snaps,
    );
  }
}

abstract interface class CloudSecretVault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class DeviceCloudSecretVault implements CloudSecretVault {
  final FlutterSecureStorage _storage;
  const DeviceCloudSecretVault([this._storage = const FlutterSecureStorage()]);
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SharedAiQuota {
  final bool enabled;
  final bool configured;
  final String model;
  final String month;
  final int used;
  final int limit;
  final int remaining;
  final int totalTokens;

  const SharedAiQuota({
    required this.enabled,
    required this.configured,
    required this.model,
    required this.month,
    required this.used,
    required this.limit,
    required this.remaining,
    this.totalTokens = 0,
  });

  bool get available => enabled && configured && remaining > 0;

  factory SharedAiQuota.fromJson(Map<String, dynamic> j) => SharedAiQuota(
    enabled: j['enabled'] == true,
    configured: j['configured'] == true,
    model: (j['model'] as String? ?? 'deepseek-flash').trim(),
    month: (j['month'] as String? ?? '').trim(),
    used: (j['used'] as num?)?.toInt() ?? 0,
    limit: (j['limit'] as num?)?.toInt() ?? 10,
    remaining: (j['remaining'] as num?)?.toInt() ?? 0,
    totalTokens: (j['total_tokens'] as num?)?.toInt() ?? 0,
  );
}

class CloudSyncException implements Exception {
  final String message;
  const CloudSyncException(this.message);
  @override
  String toString() => message;
}

/// Maps raw network/socket/TLS/format exceptions to friendly Chinese messages
/// without ever leaking server IPs, domains, ports, or request URIs.
String friendlyCloudError(
  Object error, {
  String fallback = '连接服务器失败，请检查网络后重试',
}) {
  if (error is CloudSyncException) return error.message;
  if (error is TimeoutException) return '连接服务器超时，请稍后重试';
  if (error is FormatException) return '服务器返回数据格式异常，请稍后重试';
  final raw = error.toString().toLowerCase();
  if (raw.contains('timeout') || raw.contains('timed out')) {
    return '连接服务器超时，请稍后重试';
  }
  if (raw.contains('refused') || raw.contains('1225') || raw.contains('econnrefused')) {
    return '服务器暂未响应，请稍后重试';
  }
  if (raw.contains('reset') || raw.contains('closed') || raw.contains('broken pipe')) {
    return '与服务器的连接已中断，请稍后重试';
  }
  if (raw.contains('failed host lookup') ||
      raw.contains('network is unreachable') ||
      raw.contains('no route to host') ||
      raw.contains('socketexception')) {
    return '当前网络不可用，请检查网络连接后重试';
  }
  if (raw.contains('handshake') ||
      raw.contains('certificate') ||
      raw.contains('tlsexception')) {
    return '安全连接建立失败，请检查网络环境或系统时间';
  }
  if (raw.contains('clientexception')) {
    return '无法连接同步服务器，请检查网络后重试';
  }
  return fallback;
}

class CloudSyncController extends ChangeNotifier {
  static const _prefMode = 'cloud_sync_mode_v1';
  static const _prefServerUrl = 'cloud_sync_server_url_v1';
  static const _prefEmail = 'cloud_sync_email_v1';
  static const _prefNickname = 'cloud_sync_nickname_v1';
  static const _prefAvatar = 'cloud_user_avatar_v1';
  static const _prefRecordedDays = 'bookkeeping_recorded_days_v1';
  static const _prefAutoSync = 'cloud_sync_auto_v1';
  static const _prefLastSyncedMs = 'cloud_sync_last_ms_v1';
  static const _prefLastRevision = 'cloud_sync_last_rev_v1';
  static const _prefLastUploadedHash = 'cloud_sync_last_hash_v1';
  static const _prefLastSyncedBackup = 'cloud_sync_last_backup_v1';
  static const _prefWebdavUrl = 'cloud_webdav_url_v1';
  static const _prefWebdavUser = 'cloud_webdav_user_v1';

  static const _secJwtToken = 'fmf_cloud_jwt_v1';
  static const _secWebdavPass = 'fmf_cloud_webdav_pass_v1';
  static const _secWebdavEncKey = 'fmf_cloud_webdav_enckey_v1';

  final bool _ownsClient;
  http.Client _client;
  final CloudSecretVault _vault;

  CloudSyncMode mode = CloudSyncMode.none;
  String serverUrl = defaultCloudSyncServerUrl;
  String email = '';
  String nickname = '';
  String avatar = '';
  String webdavUrl = '';
  String webdavUser = '';
  bool autoSync = true;
  bool syncing = false;
  bool needsInitialResolution = false;
  DateTime? lastSyncedAt;
  int lastRevision = 0;
  String _lastUploadedHash = '';
  String _lastSyncedBackup = '';
  DateTime? _lastAutoResumeSyncAt;
  String? lastError;
  SharedAiQuota? lastSharedAiQuota;
  VoidCallback? onSettingsRestored;

  final Set<int> _recordedDays = <int>{};
  String? _jwtToken;
  String? get authToken => (_jwtToken != null && _jwtToken!.isNotEmpty) ? _jwtToken : null;
  String? _webdavPass;
  String? _webdavEncKey;
  Ledger? _attachedLedger;
  ThemeController? _themeController;
  Timer? _debounce;
  bool _suppressNextAutoPush = false;
  bool _suppressThemeAutoPush = false;

  CloudSyncController({http.Client? client, CloudSecretVault? vault})
    : _ownsClient = client == null,
      _client = client ?? http.Client(),
      _vault = vault ?? const DeviceCloudSecretVault();

  bool _isTransientNetworkError(Object error) {
    if (error is TimeoutException) return true;
    final raw = error.toString().toLowerCase();
    return raw.contains('connection closed') ||
        raw.contains('connection reset') ||
        raw.contains('broken pipe') ||
        raw.contains('socketexception') ||
        raw.contains('clientexception') ||
        raw.contains('handshake') ||
        raw.contains('timed out');
  }

  /// Executes an HTTP call and automatically retries once with a fresh
  /// socket/client when a stale keep-alive TLS connection drops on mobile.
  Future<http.Response> _sendWithRetry(
    Future<http.Response> Function(http.Client client) action, {
    int maxAttempts = 2,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await action(_client);
      } catch (e) {
        if (attempt >= maxAttempts || !_isTransientNetworkError(e)) {
          rethrow;
        }
        if (_ownsClient) {
          _client.close();
          _client = http.Client();
        }
        await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
      }
    }
  }

  bool get isAccountLoggedIn =>
      mode == CloudSyncMode.account &&
      _jwtToken != null &&
      _jwtToken!.isNotEmpty;

  Map<String, String> _apiHeaders({bool json = false, bool auth = false}) {
    return <String, String>{
      if (json) 'Content-Type': 'application/json',
      if (auth) 'Authorization': 'Bearer $_jwtToken',
      'X-App-Version': appVersion,
      'X-Client-Platform': defaultTargetPlatform.name,
    };
  }

  Future<SharedAiQuota> fetchSharedAiQuota() async {
    if (!isAccountLoggedIn) {
      throw const CloudSyncException('请先登录云同步账号以使用每月免费 AI 额度');
    }
    final resp = await _sendWithRetry(
      (c) => c
          .get(
            Uri.parse('$serverUrl/api/v1/ai/quota'),
            headers: _apiHeaders(auth: true),
          )
          .timeout(const Duration(seconds: 12)),
    );
    if (resp.statusCode != 200) {
      throw CloudSyncException(_extractError(resp, '读取共享 AI 额度失败'));
    }
    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final quota = SharedAiQuota.fromJson(data);
    lastSharedAiQuota = quota;
    notifyListeners();
    return quota;
  }

  Future<Map<String, dynamic>> callSharedAiChat({
    required List<Map<String, dynamic>> messages,
    int maxTokens = 1600,
    Map<String, dynamic>? thinking,
  }) async {
    if (!isAccountLoggedIn) {
      throw const CloudSyncException('请先登录云同步账号以使用共享 AI 服务');
    }
    final payload = <String, dynamic>{
      'messages': messages,
      'max_tokens': maxTokens,
      'thinking': ?thinking,
    };
    final resp = await _client
        .post(
          Uri.parse('$serverUrl/api/v1/ai/chat'),
          headers: _apiHeaders(json: true, auth: true),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 50));
    if (resp.statusCode != 200) {
      throw CloudSyncException(_extractError(resp, '共享 AI 调用失败'));
    }
    final body =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final q = body['_quota'];
    if (q is Map<String, dynamic>) {
      lastSharedAiQuota = SharedAiQuota(
        enabled: true,
        configured: true,
        model: lastSharedAiQuota?.model ?? 'deepseek-flash',
        month: (q['month'] as String?) ?? '',
        used: (q['used'] as num?)?.toInt() ?? 0,
        limit: (q['limit'] as num?)?.toInt() ?? 10,
        remaining: (q['remaining'] as num?)?.toInt() ?? 0,
      );
      notifyListeners();
    }
    return body;
  }

  bool get isConnected =>
      (mode == CloudSyncMode.account &&
          _jwtToken != null &&
          _jwtToken!.isNotEmpty) ||
      (mode == CloudSyncMode.webdav &&
          webdavUrl.isNotEmpty &&
          _webdavPass != null &&
          _webdavPass!.isNotEmpty);

  String get displayIdentity {
    if (mode == CloudSyncMode.account) {
      return nickname.isNotEmpty ? nickname : email;
    }
    if (mode == CloudSyncMode.webdav) {
      if (nickname.isNotEmpty) return nickname;
      return webdavUser.isNotEmpty ? '$webdavUser (WebDAV)' : 'WebDAV 云盘';
    }
    return '未登录云同步';
  }

  static int _dayCode(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  /// Returns distinct bookkeeping days (merging persisted historical day stamps with active entries).
  int effectiveBookkeepingDays(Ledger ledger) {
    final currentDays = <int>{
      for (final e in ledger.entries) _dayCode(e.date),
    };
    if (ledger.isDemo) return currentDays.length;
    var added = false;
    for (final d in currentDays) {
      if (_recordedDays.add(d)) added = true;
    }
    if (added) {
      _persistRecordedDays();
    }
    return _recordedDays.isEmpty ? currentDays.length : _recordedDays.length;
  }

  Future<void> _persistRecordedDays() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sorted = _recordedDays.toList()..sort();
      await prefs.setStringList(
        _prefRecordedDays,
        [for (final d in sorted) d.toString()],
      );
    } catch (_) {}
  }

  static String normalizeServerUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw const CloudSyncException('请输入有效的服务器地址');
    }
    return trimmed;
  }

  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawMode = prefs.getString(_prefMode);
      mode = switch (rawMode) {
        'account' => CloudSyncMode.account,
        'webdav' => CloudSyncMode.webdav,
        _ => CloudSyncMode.none,
      };
      final storedUrl = prefs.getString(_prefServerUrl);
      if (storedUrl == null ||
          storedUrl.isEmpty ||
          _legacyDefaultCloudSyncServerUrls.contains(storedUrl)) {
        serverUrl = defaultCloudSyncServerUrl;
      } else {
        serverUrl = storedUrl;
      }
      email = prefs.getString(_prefEmail) ?? '';
      nickname = prefs.getString(_prefNickname) ?? '';
      avatar = prefs.getString(_prefAvatar) ?? '';
      final savedDays = prefs.getStringList(_prefRecordedDays) ?? const [];
      _recordedDays
        ..clear()
        ..addAll(savedDays.map(int.tryParse).whereType<int>());
      webdavUrl = prefs.getString(_prefWebdavUrl) ?? '';
      webdavUser = prefs.getString(_prefWebdavUser) ?? '';
      autoSync = prefs.getBool(_prefAutoSync) ?? true;
      lastRevision = prefs.getInt(_prefLastRevision) ?? 0;
      _lastUploadedHash = prefs.getString(_prefLastUploadedHash) ?? '';
      _lastSyncedBackup = prefs.getString(_prefLastSyncedBackup) ?? '';
      final ms = prefs.getInt(_prefLastSyncedMs);
      lastSyncedAt = ms == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(ms);
      if (mode == CloudSyncMode.account) {
        _jwtToken = await _vault.read(_secJwtToken);
        if (_jwtToken == null || _jwtToken!.isEmpty) {
          mode = CloudSyncMode.none;
        }
      } else if (mode == CloudSyncMode.webdav) {
        _webdavPass = await _vault.read(_secWebdavPass);
        _webdavEncKey = await _vault.read(_secWebdavEncKey);
      }
      notifyListeners();
    } catch (_) {
      // Keep offline defaults on read failure.
    }
  }

  void attachLedger(Ledger ledger) {
    if (_attachedLedger == ledger) return;
    _attachedLedger?.removeListener(_onLedgerChanged);
    _attachedLedger = ledger;
    if (!ledger.isDemo) {
      effectiveBookkeepingDays(ledger);
      ledger.addListener(_onLedgerChanged);
    }
  }

  void attachThemeController(ThemeController controller) {
    if (_themeController == controller) return;
    _themeController?.removeListener(_onThemeChanged);
    _themeController = controller;
    controller.addListener(_onThemeChanged);
  }

  void _onThemeChanged() {
    if (_suppressThemeAutoPush) return;
    scheduleAutoPush();
  }

  void _onLedgerChanged() {
    final ledger = _attachedLedger;
    if (ledger != null && !ledger.isDemo) {
      effectiveBookkeepingDays(ledger);
    }
    if (_suppressNextAutoPush) {
      _suppressNextAutoPush = false;
      return;
    }
    scheduleAutoPush();
  }

  /// Triggers a 3-second debounced cloud sync whenever ledger or app preferences change.
  void scheduleAutoPush() {
    final ledger = _attachedLedger;
    if (ledger == null ||
        ledger.isDemo ||
        !isConnected ||
        !autoSync ||
        needsInitialResolution) {
      return;
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () {
      pushLedger(ledger, silent: true);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _attachedLedger?.removeListener(_onLedgerChanged);
    _themeController?.removeListener(_onThemeChanged);
    super.dispose();
  }

  Future<void> setServerUrl(String raw) async {
    final normalized = normalizeServerUrl(raw);
    serverUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefServerUrl, normalized);
    notifyListeners();
  }

  Future<void> setAutoSync(bool value) async {
    autoSync = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoSync, value);
    notifyListeners();
  }

  void setError(String? message) {
    lastError = message;
    notifyListeners();
  }

  Future<CloudMeta> reconnect() async {
    if (!isConnected) {
      throw const CloudSyncException('请先登录云同步账号');
    }
    syncing = true;
    lastError = null;
    notifyListeners();
    try {
      if (mode == CloudSyncMode.account) {
        final ok = await checkServerHealth();
        if (!ok) {
          throw const CloudSyncException('服务器响应异常，请稍后重试');
        }
      }
      final meta = await fetchMeta();
      lastError = null;
      return meta;
    } catch (e) {
      lastError = friendlyCloudError(e, fallback: '连接服务器失败，请检查网络后重试');
      rethrow;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<bool> checkServerHealth([String? candidateUrl]) async {
    final base = normalizeServerUrl(candidateUrl ?? serverUrl);
    final resp = await _sendWithRetry(
      (c) => c
          .get(Uri.parse('$base/api/v1/health'))
          .timeout(const Duration(seconds: 10)),
    );
    if (resp.statusCode != 200) return false;
    final data = jsonDecode(utf8.decode(resp.bodyBytes));
    return data is Map && data['ok'] == true;
  }

  String _extractError(http.Response resp, String fallback) {
    try {
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      if (body is Map && body['detail'] is String) {
        return body['detail'] as String;
      }
    } catch (_) {}
    return '$fallback（HTTP ${resp.statusCode}）';
  }

  Future<String?> sendEmailCode({
    required String emailAddress,
    required String purpose,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$serverUrl/api/v1/auth/send-code'),
          headers: _apiHeaders(json: true),
          body: jsonEncode({
            'email': emailAddress.trim(),
            'purpose': purpose,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw CloudSyncException(_extractError(resp, '验证码发送失败'));
    }
    final data = jsonDecode(utf8.decode(resp.bodyBytes));
    if (data is Map && data['dev_code'] is String) {
      return data['dev_code'] as String;
    }
    return null;
  }

  Future<CloudMeta> registerWithEmail({
    required String emailAddress,
    required String code,
    required String password,
    String nicknameInput = '',
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$serverUrl/api/v1/auth/register'),
          headers: _apiHeaders(json: true),
          body: jsonEncode({
            'email': emailAddress.trim(),
            'code': code.trim(),
            'password': password,
            'nickname': nicknameInput.trim(),
            'avatar': avatar,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw CloudSyncException(_extractError(resp, '注册失败'));
    }
    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    await _resetSyncCheckpointState();
    await _saveAccountSession(data);
    return const CloudMeta(hasData: false);
  }

  Future<CloudMeta> loginWithEmail({
    required String emailAddress,
    required String password,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$serverUrl/api/v1/auth/login'),
          headers: _apiHeaders(json: true),
          body: jsonEncode({
            'email': emailAddress.trim(),
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw CloudSyncException(_extractError(resp, '登录失败'));
    }
    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    await _resetSyncCheckpointState();
    await _saveAccountSession(data);
    final meta = await fetchMeta();
    if (meta.hasData) {
      needsInitialResolution = true;
      notifyListeners();
    }
    return meta;
  }

  Future<CloudMeta> resetPasswordWithEmail({
    required String emailAddress,
    required String code,
    required String newPassword,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$serverUrl/api/v1/auth/reset-password'),
          headers: _apiHeaders(json: true),
          body: jsonEncode({
            'email': emailAddress.trim(),
            'code': code.trim(),
            'new_password': newPassword,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw CloudSyncException(_extractError(resp, '重置密码失败'));
    }
    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    await _resetSyncCheckpointState();
    await _saveAccountSession(data);
    final meta = await fetchMeta();
    if (meta.hasData) {
      needsInitialResolution = true;
      notifyListeners();
    }
    return meta;
  }

  Future<void> updateNickname(String nextNickname) async {
    final trimmed = nextNickname.trim();
    if (trimmed.isEmpty) throw const CloudSyncException('昵称不能为空');
    if (mode == CloudSyncMode.account && _jwtToken != null) {
      final resp = await _client
          .patch(
            Uri.parse('$serverUrl/api/v1/auth/profile'),
            headers: _apiHeaders(json: true, auth: true),
            body: jsonEncode({'nickname': trimmed}),
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        throw CloudSyncException(_extractError(resp, '修改昵称失败'));
      }
    }
    nickname = trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefNickname, trimmed);
    notifyListeners();
    scheduleAutoPush();
  }

  Future<void> updateAvatar(String nextAvatar) async {
    final trimmed = nextAvatar.trim();
    if (mode == CloudSyncMode.account && _jwtToken != null) {
      final resp = await _client
          .patch(
            Uri.parse('$serverUrl/api/v1/auth/profile'),
            headers: _apiHeaders(json: true, auth: true),
            body: jsonEncode({'avatar': trimmed}),
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) {
        throw CloudSyncException(_extractError(resp, '同步头像失败'));
      }
    }
    avatar = trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefAvatar, trimmed);
    notifyListeners();
    scheduleAutoPush();
  }

  Future<void> _adoptRemoteUserFields(Map<String, dynamic>? user) async {
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    final remoteEmail = (user['email'] as String? ?? '').trim();
    final remoteNick = (user['nickname'] as String? ?? '').trim();
    final remoteAvatar = (user['avatar'] as String? ?? '').trim();

    if (remoteEmail.isNotEmpty) {
      email = remoteEmail;
      await prefs.setString(_prefEmail, email);
    }
    if (remoteNick.isNotEmpty) {
      nickname = remoteNick;
      await prefs.setString(_prefNickname, nickname);
    }
    if (remoteAvatar.isNotEmpty) {
      avatar = remoteAvatar;
      await prefs.setString(_prefAvatar, avatar);
    } else if (avatar.isNotEmpty &&
        mode == CloudSyncMode.account &&
        _jwtToken != null) {
      // Push pre-selected local avatar to cloud profile once connected.
      unawaited(
        _client
            .patch(
              Uri.parse('$serverUrl/api/v1/auth/profile'),
              headers: _apiHeaders(json: true, auth: true),
              body: jsonEncode({'avatar': avatar}),
            )
            .catchError((_) => http.Response('', 500)),
      );
    }
  }

  Future<void> _saveAccountSession(Map<String, dynamic> data) async {
    final token = (data['token'] as String? ?? '').trim();
    final user = data['user'] as Map<String, dynamic>? ?? const {};
    if (token.isEmpty) throw const CloudSyncException('服务端未返回有效登录凭证');
    _jwtToken = token;
    mode = CloudSyncMode.account;
    lastError = null;
    await _vault.write(_secJwtToken, token);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefMode, 'account');
    await _adoptRemoteUserFields(user);
    notifyListeners();
  }

  Future<CloudMeta> connectWebDav({
    required String url,
    required String username,
    required String password,
    String encryptionPassword = '',
  }) async {
    final normalized = normalizeServerUrl(url);
    if (username.trim().isEmpty || password.isEmpty) {
      throw const CloudSyncException('请填写 WebDAV 用户名与应用密码');
    }
    final targetFile = '$normalized/FreeMyFinance_sync.json';
    final auth = base64Encode(utf8.encode('${username.trim()}:$password'));
    final resp = await _client
        .get(
          Uri.parse(targetFile),
          headers: {'Authorization': 'Basic $auth'},
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw const CloudSyncException('WebDAV 认证失败，请检查账号与应用密码');
    }
    if (resp.statusCode != 200 && resp.statusCode != 404) {
      throw CloudSyncException('WebDAV 连接异常（HTTP ${resp.statusCode}）');
    }

    webdavUrl = normalized;
    webdavUser = username.trim();
    _webdavPass = password;
    _webdavEncKey = encryptionPassword.trim();
    mode = CloudSyncMode.webdav;
    lastError = null;

    await _vault.write(_secWebdavPass, password);
    if (_webdavEncKey!.isNotEmpty) {
      await _vault.write(_secWebdavEncKey, _webdavEncKey!);
    } else {
      await _vault.delete(_secWebdavEncKey);
    }
    final prefs = await SharedPreferences.getInstance();
    await _resetSyncCheckpointState(prefs);
    await prefs.setString(_prefMode, 'webdav');
    await prefs.setString(_prefWebdavUrl, webdavUrl);
    await prefs.setString(_prefWebdavUser, webdavUser);

    final hasExisting = resp.statusCode == 200 && resp.bodyBytes.isNotEmpty;
    needsInitialResolution = hasExisting;
    notifyListeners();
    return CloudMeta(hasData: hasExisting);
  }

  Future<void> _resetSyncCheckpointState([SharedPreferences? existingPrefs]) async {
    lastSyncedAt = null;
    lastRevision = 0;
    _lastUploadedHash = '';
    _lastSyncedBackup = '';
    _lastAutoResumeSyncAt = null;
    final prefs = existingPrefs ?? await SharedPreferences.getInstance();
    await prefs.remove(_prefLastSyncedMs);
    await prefs.remove(_prefLastRevision);
    await prefs.remove(_prefLastUploadedHash);
    await prefs.remove(_prefLastSyncedBackup);
  }

  Future<void> logout() async {
    _debounce?.cancel();
    mode = CloudSyncMode.none;
    _jwtToken = null;
    _webdavPass = null;
    _webdavEncKey = null;
    needsInitialResolution = false;
    lastError = null;
    await _vault.delete(_secJwtToken);
    await _vault.delete(_secWebdavPass);
    await _vault.delete(_secWebdavEncKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefMode, 'none');
    await _resetSyncCheckpointState(prefs);
    notifyListeners();
  }

  Future<CloudMeta> fetchMeta() async {
    if (!isConnected) return const CloudMeta(hasData: false);
    if (mode == CloudSyncMode.account) {
      final resp = await _sendWithRetry(
        (c) => c
            .get(
              Uri.parse('$serverUrl/api/v1/sync/meta'),
              headers: _apiHeaders(auth: true),
            )
            .timeout(const Duration(seconds: 15)),
      );
      if (resp.statusCode != 200) {
        throw CloudSyncException(_extractError(resp, '读取云端状态失败'));
      }
      final decoded =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      if (decoded['user'] is Map<String, dynamic>) {
        await _adoptRemoteUserFields(decoded['user'] as Map<String, dynamic>);
        notifyListeners();
      }
      return CloudMeta.fromJson(decoded);
    }
    // WebDAV mode
    final auth = base64Encode(utf8.encode('$webdavUser:$_webdavPass'));
    final resp = await _client
        .get(
          Uri.parse('$webdavUrl/FreeMyFinance_sync.json'),
          headers: {'Authorization': 'Basic $auth'},
        )
        .timeout(const Duration(seconds: 12));
    return CloudMeta(
      hasData: resp.statusCode == 200 && resp.bodyBytes.isNotEmpty,
    );
  }

  /// Collects non-sensitive app preferences & cumulative bookkeeping day stamps for cloud sync.
  /// Never includes CVV, full card numbers, DeepSeek API keys, or biometric lock credentials.
  Future<String> _collectSyncableSettings(Ledger ledger) async {
    final prefs = await SharedPreferences.getInstance();
    effectiveBookkeepingDays(ledger);
    final sortedDays = _recordedDays.toList()..sort();
    return jsonEncode({
      'schema': 1,
      'avatar': avatar,
      'nickname': nickname,
      'recorded_days': sortedDays,
      'cumulative_entries': ledger.entries.length,
      'theme_mode': prefs.getString(themeModePreferenceKey),
      'theme_skin': prefs.getString(themeSkinPreferenceKey),
      'launcher_icon_index': prefs.getInt('launcher_icon_index_v1'),
      'show_account_balances': prefs.getBool('show_account_balances'),
      'screenshot_engine': prefs.getString(screenshotEnginePreferenceKey),
      'update_source': prefs.getString(updateSourcePreferenceKey),
      'daily_reminder_enabled': prefs.getBool('daily_reminder_enabled'),
      'daily_reminder_minutes': prefs.getInt('daily_reminder_minutes'),
      'ai_usage_stats_v1': prefs.getString('ai_usage_stats_v1'),
    });
  }

  Future<void> _applyRestoredSettings(
    String rawSettingsJson, {
    bool preferLocal = false,
  }) async {
    if (rawSettingsJson.isEmpty) return;
    try {
      final map = jsonDecode(rawSettingsJson);
      if (map is! Map<String, dynamic>) return;
      final prefs = await SharedPreferences.getInstance();

      final remoteAvatar = (map['avatar'] as String? ?? '').trim();
      if (remoteAvatar.isNotEmpty && (!preferLocal || avatar.isEmpty)) {
        avatar = remoteAvatar;
        await prefs.setString(_prefAvatar, avatar);
      }
      final remoteNick = (map['nickname'] as String? ?? '').trim();
      if (remoteNick.isNotEmpty && (!preferLocal || nickname.isEmpty)) {
        nickname = remoteNick;
        await prefs.setString(_prefNickname, nickname);
      }

      if (map['recorded_days'] is List) {
        for (final v in (map['recorded_days'] as List)) {
          if (v is num) _recordedDays.add(v.toInt());
        }
        await _persistRecordedDays();
      }

      if (map['theme_mode'] is String &&
          (!preferLocal || !prefs.containsKey(themeModePreferenceKey))) {
        await prefs.setString(
          themeModePreferenceKey,
          map['theme_mode'] as String,
        );
      }
      if (map['theme_skin'] is String &&
          (!preferLocal || !prefs.containsKey(themeSkinPreferenceKey))) {
        await prefs.setString(
          themeSkinPreferenceKey,
          map['theme_skin'] as String,
        );
      }
      if (map['launcher_icon_index'] is num &&
          (!preferLocal || !prefs.containsKey('launcher_icon_index_v1'))) {
        await prefs.setInt(
          'launcher_icon_index_v1',
          (map['launcher_icon_index'] as num).toInt().clamp(1, 4),
        );
      }
      if (map['show_account_balances'] is bool &&
          (!preferLocal || !prefs.containsKey('show_account_balances'))) {
        await prefs.setBool(
          'show_account_balances',
          map['show_account_balances'] as bool,
        );
      }
      if (map['screenshot_engine'] is String &&
          (!preferLocal ||
              !prefs.containsKey(screenshotEnginePreferenceKey))) {
        await prefs.setString(
          screenshotEnginePreferenceKey,
          map['screenshot_engine'] as String,
        );
      }
      if (map['update_source'] is String &&
          (!preferLocal || !prefs.containsKey(updateSourcePreferenceKey))) {
        await prefs.setString(
          updateSourcePreferenceKey,
          map['update_source'] as String,
        );
      }
      if (map['daily_reminder_enabled'] is bool &&
          (!preferLocal || !prefs.containsKey('daily_reminder_enabled'))) {
        await prefs.setBool(
          'daily_reminder_enabled',
          map['daily_reminder_enabled'] as bool,
        );
      }
      if (map['daily_reminder_minutes'] is num &&
          (!preferLocal || !prefs.containsKey('daily_reminder_minutes'))) {
        await prefs.setInt(
          'daily_reminder_minutes',
          (map['daily_reminder_minutes'] as num).toInt(),
        );
      }
      if (map['ai_usage_stats_v1'] is String &&
          (map['ai_usage_stats_v1'] as String).isNotEmpty) {
        await _mergeAiUsageStats(prefs, map['ai_usage_stats_v1'] as String);
      }

      if (_themeController != null) {
        _suppressThemeAutoPush = true;
        try {
          await _themeController!.reloadFromPreferences(applyNativeIcon: true);
        } finally {
          _suppressThemeAutoPush = false;
        }
      }
      onSettingsRestored?.call();
    } catch (_) {
      // Ignore optional settings parse errors to keep ledger restore resilient.
    }
  }

  Future<void> _mergeAiUsageStats(
    SharedPreferences prefs,
    String remoteRaw,
  ) async {
    try {
      final remote = jsonDecode(remoteRaw);
      if (remote is! Map<String, dynamic>) return;
      final localRaw = prefs.getString('ai_usage_stats_v1');
      if (localRaw == null || localRaw.isEmpty) {
        await prefs.setString('ai_usage_stats_v1', remoteRaw);
        return;
      }
      final local = jsonDecode(localRaw);
      if (local is! Map<String, dynamic>) {
        await prefs.setString('ai_usage_stats_v1', remoteRaw);
        return;
      }
      final merged = <String, dynamic>{...local};
      for (final key in remote.keys) {
        final rv = remote[key];
        final lv = local[key];
        if (rv is int && (lv is int || lv == null)) {
          merged[key] = math.max(lv ?? 0, rv);
        } else if (rv is num && (lv is num || lv == null)) {
          merged[key] = math.max((lv ?? 0).toDouble(), rv.toDouble());
        } else if (lv == null) {
          merged[key] = rv;
        }
      }
      await prefs.setString('ai_usage_stats_v1', jsonEncode(merged));
    } catch (_) {}
  }

  Future<String> _computeSyncHash({
    required String backupJson,
    required String rulesJson,
    required String settingsJson,
  }) async {
    final digest = await Sha256().hash(
      utf8.encode('$backupJson\u0000$rulesJson\u0000$settingsJson'),
    );
    return digest.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<({
    String ledgerPayload,
    String rulesPayload,
    String settingsPayload,
    int? revision,
    Map<String, dynamic>? user,
  })>
  _downloadRemoteSnapshot({int? revision}) async {
    if (mode == CloudSyncMode.account) {
      final query = revision == null ? '' : '?revision=$revision';
      final resp = await _sendWithRetry(
        (c) => c
            .get(
              Uri.parse('$serverUrl/api/v1/sync/ledger$query'),
              headers: _apiHeaders(auth: true),
            )
            .timeout(const Duration(seconds: 20)),
      );
      if (resp.statusCode != 200) {
        throw CloudSyncException(_extractError(resp, '拉取云端账本失败'));
      }
      final data =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return (
        ledgerPayload: data['payload'] as String? ?? '',
        rulesPayload: data['rules_json'] as String? ?? '',
        settingsPayload: data['settings_json'] as String? ?? '',
        revision: (data['revision'] as num?)?.toInt(),
        user: data['user'] is Map<String, dynamic>
            ? data['user'] as Map<String, dynamic>
            : null,
      );
    }

    final auth = base64Encode(utf8.encode('$webdavUser:$_webdavPass'));
    final resp = await _client
        .get(
          Uri.parse('$webdavUrl/FreeMyFinance_sync.json'),
          headers: {'Authorization': 'Basic $auth'},
        )
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) {
      throw CloudSyncException('云端暂无备份文件（HTTP ${resp.statusCode}）');
    }
    return _decodeWebDavSnapshotBody(utf8.decode(resp.bodyBytes));
  }

  Future<({
    String ledgerPayload,
    String rulesPayload,
    String settingsPayload,
    int? revision,
    Map<String, dynamic>? user,
  })?>
  _downloadWebDavSnapshotOrNull() async {
    final auth = base64Encode(utf8.encode('$webdavUser:$_webdavPass'));
    final resp = await _client
        .get(
          Uri.parse('$webdavUrl/FreeMyFinance_sync.json'),
          headers: {'Authorization': 'Basic $auth'},
        )
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode == 404 ||
        (resp.statusCode == 200 && resp.bodyBytes.isEmpty)) {
      return null;
    }
    if (resp.statusCode != 200) {
      throw CloudSyncException('云端暂无备份文件（HTTP ${resp.statusCode}）');
    }
    return _decodeWebDavSnapshotBody(utf8.decode(resp.bodyBytes));
  }

  Future<({
    String ledgerPayload,
    String rulesPayload,
    String settingsPayload,
    int? revision,
    Map<String, dynamic>? user,
  })>
  _decodeWebDavSnapshotBody(String rawText) async {
    final probe = jsonDecode(rawText);
    if (probe is Map && probe['format'] == 'FreeMyFinanceEncrypted') {
      if (_webdavEncKey == null || _webdavEncKey!.isEmpty) {
        throw const CloudSyncException('云端文件已加密，请在 WebDAV 设置中填写加密密码');
      }
      rawText = await decryptBackup(rawText, _webdavEncKey!);
    }
    final envelope = jsonDecode(rawText);
    if (envelope is Map && envelope['format'] == 'FreeMyFinanceWebDavSync') {
      return (
        ledgerPayload: envelope['ledger'] as String? ?? '',
        rulesPayload: envelope['rules'] as String? ?? '',
        settingsPayload: envelope['settings'] as String? ?? '',
        revision: null,
        user: null,
      );
    }
    return (
      ledgerPayload: rawText,
      rulesPayload: '',
      settingsPayload: '',
      revision: null,
      user: null,
    );
  }

  Future<void> _mergeRulesPayload(
    String rulesPayload, {
    bool preferLocal = false,
  }) async {
    if (rulesPayload.isEmpty) return;
    try {
      final list = jsonDecode(rulesPayload) as List<dynamic>;
      final store = CaptureRuleStore();
      final existing = preferLocal ? await store.loadAll() : const {};
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final rule = LearnedCaptureRule.fromJson(item);
          if ((rule.merchant.isNotEmpty || rule.keywordList.isNotEmpty) &&
              rule.category.isNotEmpty) {
            if (preferLocal && existing.containsKey(rule.storageKey)) {
              continue;
            }
            await store.saveRule(rule);
          }
        }
      }
    } catch (_) {
      // Ignore optional rules sync errors.
    }
  }

  Future<void> _persistSyncCheckpoint({
    required String backupJson,
    required String contentHash,
  }) async {
    needsInitialResolution = false;
    lastSyncedAt = DateTime.now();
    _lastUploadedHash = contentHash;
    _lastSyncedBackup = backupJson;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefLastSyncedMs, lastSyncedAt!.millisecondsSinceEpoch);
    await prefs.setInt(_prefLastRevision, lastRevision);
    await prefs.setString(_prefLastUploadedHash, contentHash);
    await prefs.setString(_prefLastSyncedBackup, backupJson);
  }

  Future<({String backupJson, String rulesJson, String settingsJson, String contentHash, int daysCount})>
  _collectLocalSyncBundle(Ledger ledger) async {
    final backupJson = ledger.exportBackup(forCloudSync: true);
    final rulesMap = await CaptureRuleStore().loadAll();
    final rulesJson = jsonEncode(
      rulesMap.values.map((r) => r.toJson()).toList(),
    );
    final daysCount = effectiveBookkeepingDays(ledger);
    final settingsJson = await _collectSyncableSettings(ledger);
    final contentHash = await _computeSyncHash(
      backupJson: backupJson,
      rulesJson: rulesJson,
      settingsJson: settingsJson,
    );
    return (
      backupJson: backupJson,
      rulesJson: rulesJson,
      settingsJson: settingsJson,
      contentHash: contentHash,
      daysCount: daysCount,
    );
  }

  Future<void> _applyRemoteAndSaveCheckpoint(
    Ledger ledger, {
    required String ledgerPayload,
    required String rulesPayload,
    required String settingsPayload,
    int? remoteRevision,
    Map<String, dynamic>? remoteUser,
  }) async {
    if (remoteUser != null) {
      await _adoptRemoteUserFields(remoteUser);
    }
    if (remoteRevision != null && remoteRevision > 0) {
      lastRevision = remoteRevision;
    }
    _suppressNextAutoPush = true;
    try {
      await ledger.restoreBackup(ledgerPayload, preserveLocalCardRefs: true);
    } catch (_) {
      _suppressNextAutoPush = false;
      rethrow;
    }
    effectiveBookkeepingDays(ledger);
    await _applyRestoredSettings(settingsPayload);
    await _mergeRulesPayload(rulesPayload);

    final bundle = await _collectLocalSyncBundle(ledger);
    await _persistSyncCheckpoint(
      backupJson: bundle.backupJson,
      contentHash: bundle.contentHash,
    );
  }

  /// Uploads a bundle. Returns `true` on success, or `false` if HTTP 409 revision conflict occurred.
  Future<bool> _uploadBundle({
    required Ledger ledger,
    required String backupJson,
    required String rulesJson,
    required String settingsJson,
    required int daysCount,
    int? baseRevision,
  }) async {
    if (mode == CloudSyncMode.account) {
      final body = <String, dynamic>{
        'payload': backupJson,
        'rules_json': rulesJson,
        'settings_json': settingsJson,
        'account_count': ledger.accounts.length,
        'entry_count': ledger.entries.length,
        'bookkeeping_days': daysCount,
        'device_name': defaultTargetPlatform.name,
        'base_revision': ?baseRevision,
      };
      final resp = await _sendWithRetry(
        (c) => c
            .put(
              Uri.parse('$serverUrl/api/v1/sync/ledger'),
              headers: _apiHeaders(json: true, auth: true),
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 20)),
      );
      if (resp.statusCode == 409) {
        return false;
      }
      if (resp.statusCode != 200) {
        throw CloudSyncException(_extractError(resp, '云端上传失败'));
      }
      final data =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      lastRevision = (data['revision'] as num?)?.toInt() ?? lastRevision;
      return true;
    }

    if (mode == CloudSyncMode.webdav) {
      var bodyToPut = jsonEncode({
        'format': 'FreeMyFinanceWebDavSync',
        'updatedAt': DateTime.now().toIso8601String(),
        'bookkeepingDays': daysCount,
        'ledger': backupJson,
        'rules': rulesJson,
        'settings': settingsJson,
      });
      if (_webdavEncKey != null && _webdavEncKey!.isNotEmpty) {
        bodyToPut = await encryptBackup(bodyToPut, _webdavEncKey!);
      }
      final auth = base64Encode(utf8.encode('$webdavUser:$_webdavPass'));
      final resp = await _client
          .put(
            Uri.parse('$webdavUrl/FreeMyFinance_sync.json'),
            headers: {
              'Authorization': 'Basic $auth',
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: utf8.encode(bodyToPut),
          )
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw CloudSyncException('WebDAV 上传失败（HTTP ${resp.statusCode}）');
      }
      return true;
    }
    return false;
  }

  /// Pulls remote latest snapshot, 3-way merges with local ledger, applies locally, and uploads.
  Future<void> _mergeWithRemoteAndPush(
    Ledger ledger, {
    ({
      String ledgerPayload,
      String rulesPayload,
      String settingsPayload,
      int? revision,
      Map<String, dynamic>? user,
    })?
    prefetchedRemote,
  }) async {
    final localBackup = ledger.exportBackup(forCloudSync: true);
    final remote = prefetchedRemote ?? await _downloadRemoteSnapshot();
    if (remote.user != null) {
      await _adoptRemoteUserFields(remote.user);
    }
    final remoteRev = remote.revision ?? lastRevision;

    final mergedPayload = mergeLedgerBackups(
      localJson: localBackup,
      remoteJson: remote.ledgerPayload,
      baseJson: _lastSyncedBackup.isNotEmpty ? _lastSyncedBackup : null,
    );

    _suppressNextAutoPush = true;
    try {
      await ledger.restoreBackup(mergedPayload, preserveLocalCardRefs: true);
    } catch (_) {
      _suppressNextAutoPush = false;
      rethrow;
    }
    effectiveBookkeepingDays(ledger);
    await _applyRestoredSettings(remote.settingsPayload, preferLocal: true);
    await _mergeRulesPayload(remote.rulesPayload, preferLocal: true);

    final mergedBundle = await _collectLocalSyncBundle(ledger);
    final uploaded = await _uploadBundle(
      ledger: ledger,
      backupJson: mergedBundle.backupJson,
      rulesJson: mergedBundle.rulesJson,
      settingsJson: mergedBundle.settingsJson,
      daysCount: mergedBundle.daysCount,
      baseRevision: mode == CloudSyncMode.account ? remoteRev : null,
    );
    if (!uploaded) {
      // One more retry without throwing if another device pushed in the same instant.
      final latestRemote = await _downloadRemoteSnapshot();
      final retryMerged = mergeLedgerBackups(
        localJson: mergedBundle.backupJson,
        remoteJson: latestRemote.ledgerPayload,
        baseJson: remote.ledgerPayload,
      );
      _suppressNextAutoPush = true;
      try {
        await ledger.restoreBackup(retryMerged, preserveLocalCardRefs: true);
      } catch (_) {
        _suppressNextAutoPush = false;
        rethrow;
      }
      await _applyRestoredSettings(
        latestRemote.settingsPayload,
        preferLocal: true,
      );
      await _mergeRulesPayload(latestRemote.rulesPayload, preferLocal: true);
      final retryBundle = await _collectLocalSyncBundle(ledger);
      final ok = await _uploadBundle(
        ledger: ledger,
        backupJson: retryBundle.backupJson,
        rulesJson: retryBundle.rulesJson,
        settingsJson: retryBundle.settingsJson,
        daysCount: retryBundle.daysCount,
        baseRevision: mode == CloudSyncMode.account
            ? (latestRemote.revision ?? remoteRev)
            : null,
      );
      if (!ok) {
        throw const CloudSyncException('多设备同时写入冲突，请稍后重试同步');
      }
      await _persistSyncCheckpoint(
        backupJson: retryBundle.backupJson,
        contentHash: retryBundle.contentHash,
      );
      return;
    }
    await _persistSyncCheckpoint(
      backupJson: mergedBundle.backupJson,
      contentHash: mergedBundle.contentHash,
    );
  }

  /// Smart bidirectional sync for multi-device usage:
  /// - Pulls automatically when another device pushed a newer revision and local has no edits.
  /// - Performs a 3-way merge when both devices made changes.
  /// - Pushes when only local has changes, with automatic 409 conflict merge-retry.
  Future<CloudSyncOutcome> syncNow(
    Ledger ledger, {
    bool silent = false,
  }) async {
    if (ledger.isDemo || !isConnected || needsInitialResolution) {
      return CloudSyncOutcome.skipped;
    }
    if (syncing) return CloudSyncOutcome.skipped;

    syncing = true;
    lastError = null;
    notifyListeners();

    try {
      final localBundle = await _collectLocalSyncBundle(ledger);
      final hasLocalChanges =
          _lastUploadedHash.isEmpty ||
          localBundle.contentHash != _lastUploadedHash;

      if (mode == CloudSyncMode.account) {
        final meta = await fetchMeta();
        final remoteAhead = meta.hasData && meta.latestRevision > lastRevision;

        if (remoteAhead) {
          if (!hasLocalChanges && _lastUploadedHash.isNotEmpty) {
            final remote = await _downloadRemoteSnapshot();
            await _applyRemoteAndSaveCheckpoint(
              ledger,
              ledgerPayload: remote.ledgerPayload,
              rulesPayload: remote.rulesPayload,
              settingsPayload: remote.settingsPayload,
              remoteRevision: remote.revision ?? meta.latestRevision,
              remoteUser: remote.user,
            );
            return CloudSyncOutcome.pulled;
          }
          await _mergeWithRemoteAndPush(ledger);
          return CloudSyncOutcome.merged;
        }

        if (!hasLocalChanges && meta.hasData) {
          return CloudSyncOutcome.upToDate;
        }

        final ok = await _uploadBundle(
          ledger: ledger,
          backupJson: localBundle.backupJson,
          rulesJson: localBundle.rulesJson,
          settingsJson: localBundle.settingsJson,
          daysCount: localBundle.daysCount,
          baseRevision: lastRevision > 0 ? lastRevision : null,
        );
        if (!ok) {
          await _mergeWithRemoteAndPush(ledger);
          return CloudSyncOutcome.merged;
        }
        await _persistSyncCheckpoint(
          backupJson: localBundle.backupJson,
          contentHash: localBundle.contentHash,
        );
        return CloudSyncOutcome.pushed;
      }

      if (mode == CloudSyncMode.webdav) {
        final remote = await _downloadWebDavSnapshotOrNull();
        if (remote != null) {
          final remoteHash = await _computeSyncHash(
            backupJson: remote.ledgerPayload,
            rulesJson: remote.rulesPayload,
            settingsJson: remote.settingsPayload,
          );
          if (remoteHash == localBundle.contentHash) {
            await _persistSyncCheckpoint(
              backupJson: localBundle.backupJson,
              contentHash: localBundle.contentHash,
            );
            return CloudSyncOutcome.upToDate;
          }
          if (!hasLocalChanges && _lastUploadedHash.isNotEmpty) {
            await _applyRemoteAndSaveCheckpoint(
              ledger,
              ledgerPayload: remote.ledgerPayload,
              rulesPayload: remote.rulesPayload,
              settingsPayload: remote.settingsPayload,
            );
            return CloudSyncOutcome.pulled;
          }
          if (remote.ledgerPayload.isNotEmpty &&
              remote.ledgerPayload != _lastSyncedBackup) {
            await _mergeWithRemoteAndPush(ledger, prefetchedRemote: remote);
            return CloudSyncOutcome.merged;
          }
        }
        if (!hasLocalChanges && remote != null) {
          return CloudSyncOutcome.upToDate;
        }
        await _uploadBundle(
          ledger: ledger,
          backupJson: localBundle.backupJson,
          rulesJson: localBundle.rulesJson,
          settingsJson: localBundle.settingsJson,
          daysCount: localBundle.daysCount,
        );
        await _persistSyncCheckpoint(
          backupJson: localBundle.backupJson,
          contentHash: localBundle.contentHash,
        );
        return CloudSyncOutcome.pushed;
      }

      return CloudSyncOutcome.skipped;
    } catch (e) {
      lastError = friendlyCloudError(e, fallback: '同步失败，请检查网络连接');
      if (!silent) rethrow;
      return CloudSyncOutcome.skipped;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  /// Automatically checks & syncs changes from other devices on startup or foreground resume,
  /// throttled by a 15-second cooldown unless `force` is true.
  Future<CloudSyncOutcome> syncOnResume(
    Ledger ledger, {
    bool force = false,
  }) async {
    if (ledger.isDemo ||
        !isConnected ||
        !autoSync ||
        needsInitialResolution ||
        syncing) {
      return CloudSyncOutcome.skipped;
    }
    final now = DateTime.now();
    if (!force &&
        _lastAutoResumeSyncAt != null &&
        now.difference(_lastAutoResumeSyncAt!) < const Duration(seconds: 15)) {
      return CloudSyncOutcome.skipped;
    }
    _lastAutoResumeSyncAt = now;
    return syncNow(ledger, silent: true);
  }

  /// Returns `true` if a new snapshot was uploaded, or `false` if skipped because
  /// the content SHA-256 hash matches the latest uploaded snapshot.
  /// Automatically merges with remote when the server rejects a stale `base_revision` (HTTP 409)
  /// unless `forceOverwrite` is explicitly true.
  Future<bool> pushLedger(
    Ledger ledger, {
    bool silent = false,
    bool forceOverwrite = false,
  }) async {
    if (ledger.isDemo || !isConnected) return false;
    if (syncing) return false;

    final bundle = await _collectLocalSyncBundle(ledger);

    // Skip upload when content hash matches the latest uploaded snapshot.
    if (!forceOverwrite &&
        _lastUploadedHash.isNotEmpty &&
        bundle.contentHash == _lastUploadedHash) {
      return false;
    }

    syncing = true;
    lastError = null;
    notifyListeners();

    try {
      final ok = await _uploadBundle(
        ledger: ledger,
        backupJson: bundle.backupJson,
        rulesJson: bundle.rulesJson,
        settingsJson: bundle.settingsJson,
        daysCount: bundle.daysCount,
        baseRevision: (!forceOverwrite && mode == CloudSyncMode.account && lastRevision > 0)
            ? lastRevision
            : null,
      );
      if (!ok) {
        await _mergeWithRemoteAndPush(ledger);
        return true;
      }
      await _persistSyncCheckpoint(
        backupJson: bundle.backupJson,
        contentHash: bundle.contentHash,
      );
      return true;
    } catch (e) {
      lastError = friendlyCloudError(e, fallback: '同步失败，请检查网络连接');
      if (!silent) rethrow;
      return false;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> pullAndRestore(Ledger ledger, {int? revision}) async {
    if (ledger.isDemo) {
      throw const CloudSyncException('请先退出演示模式再从云端恢复账本');
    }
    if (!isConnected) throw const CloudSyncException('请先登录云账号');
    if (syncing) return;
    syncing = true;
    lastError = null;
    notifyListeners();

    try {
      final remote = await _downloadRemoteSnapshot(revision: revision);
      await _applyRemoteAndSaveCheckpoint(
        ledger,
        ledgerPayload: remote.ledgerPayload,
        rulesPayload: remote.rulesPayload,
        settingsPayload: remote.settingsPayload,
        remoteRevision: remote.revision,
        remoteUser: remote.user,
      );
    } catch (e) {
      _suppressNextAutoPush = false;
      lastError = friendlyCloudError(e, fallback: '云端恢复失败，请检查网络后重试');
      rethrow;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }
}
