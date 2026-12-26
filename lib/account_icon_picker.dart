import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'account_icon.dart';

class InstalledAppIcon {
  final String name, packageName;
  final String? iconUrl;
  const InstalledAppIcon(this.name, this.packageName, {this.iconUrl});
}

Future<String> encodeAccountIcon(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 96);
  try {
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (data == null) throw const FormatException('图片无效');
    final icon = data.buffer.asUint8List();
    if (icon.length > 150000) throw const FormatException('图片过大');
    return base64Encode(icon);
  } finally {
    codec.dispose();
  }
}

abstract interface class AppIconSource {
  Future<List<InstalledAppIcon>> listApps();
  Future<String> loadIcon(String packageName);
}

abstract interface class SearchableAppIconSource implements AppIconSource {
  Future<List<InstalledAppIcon>> searchApps(String query);
}

class AndroidAppIconSource implements AppIconSource {
  const AndroidAppIconSource();
  static const channel = MethodChannel(
    'org.freemyfinance.free_my_finance/app_icons',
  );
  @override
  Future<List<InstalledAppIcon>> listApps() async {
    final raw =
        await channel.invokeListMethod<Map<dynamic, dynamic>>('listApps') ?? [];
    return [
      for (final app in raw)
        InstalledAppIcon(app['name'] as String, app['packageName'] as String),
    ];
  }

  @override
  Future<String> loadIcon(String packageName) async =>
      await channel.invokeMethod<String>('loadIcon', {
        'packageName': packageName,
      }) ??
      '';
}

const _genericAccountIconNames = <String>{
  '现金',
  '银行卡',
  '储蓄卡',
  '借记卡',
  '信用卡',
  '股票',
  '基金',
  '投资',
  '贵金属',
  '加密货币',
  '虚拟账户',
  '负债',
  '应收账款',
  '钱包',
  '默认账户',
  '其他',
};

const _financeAppAliases = <String, String>{
  '工行': '中国工商银行',
  '招行': '招商银行',
  '建行': '中国建设银行',
  '农行': '中国农业银行',
  '中行': '中国银行',
  '交行': '交通银行',
  '邮储': '邮储银行',
  '邮政': '邮储银行',
  '广发': '广发银行',
  '浦发': '浦发银行',
  '兴业': '兴业银行',
  '中信': '中信银行',
  '民生': '民生银行',
  '光大': '光大银行',
  '平安': '平安口袋银行',
  '华夏': '华夏银行',
  '渤海': '渤海银行',
  '浙商': '浙商银行',
  '恒丰': '恒丰银行',
  '微众': '微众银行',
  '网商': '网商银行',
  '花呗': '支付宝',
  '余额宝': '支付宝',
  '微信零钱': '微信',
  '微信钱包': '微信',
  '零钱通': '微信',
  '白条': '京东金融',
  '京东白条': '京东金融',
  '美团月付': '美团',
  '抖币': '抖音',
  '抖音月付': '抖音',
};

const _accountSuffixes = <String>[
  '储蓄卡',
  '信用卡',
  '借记卡',
  '工资卡',
  '一类卡',
  '二类卡',
  '联名卡',
  '主卡',
  '副卡',
  '零钱',
  '钱包',
  '账户',
  '账号',
  '余额',
  '卡',
];

const _quickSearchSuggestions = <String>[
  '微信',
  '支付宝',
  '招商银行',
  '中国工商银行',
  '中国建设银行',
  '中国银行',
  '中国农业银行',
  '云闪付',
  '美团',
  '京东金融',
];

String normalizeAccountIconQuery(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (_genericAccountIconNames.contains(trimmed)) return '';
  final directAlias = _financeAppAliases[trimmed];
  if (directAlias != null) return directAlias;

  var stem = trimmed;
  for (final suffix in _accountSuffixes) {
    if (stem.endsWith(suffix) && stem.length > suffix.length) {
      final candidate = stem.substring(0, stem.length - suffix.length).trim();
      if (candidate.length >= 2) {
        stem = candidate;
        break;
      }
    }
  }
  if (_genericAccountIconNames.contains(stem)) return '';
  return _financeAppAliases[stem] ?? stem;
}

bool _appNameMatchesQuery(String appName, String query) {
  final normQuery = query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (normQuery.isEmpty) return false;
  final fullApp = appName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (fullApp.isEmpty) return false;
  final primaryApp = appName
      .split(RegExp(r'[-—:：|·•]'))
      .first
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '');
  return fullApp.contains(normQuery) ||
      normQuery.contains(fullApp) ||
      (primaryApp.length >= 2 &&
          (primaryApp.contains(normQuery) || normQuery.contains(primaryApp)));
}

class AppStoreIconSource implements SearchableAppIconSource {
  final http.Client? client;
  final Future<String> Function(Uint8List bytes) _iconEncoder;
  final Map<String, List<InstalledAppIcon>> _searchCache = {};
  final Map<String, String> _iconUrlsByPackage = {};
  final Map<String, String> _encodedIconCache = {};

  AppStoreIconSource({
    this.client,
    Future<String> Function(Uint8List bytes)? iconEncoder,
  }) : _iconEncoder = iconEncoder ?? encodeAccountIcon;

  Future<http.Response> _get(Uri uri, Duration timeout) async {
    final injected = client;
    if (injected != null) {
      return injected.get(uri).timeout(timeout);
    }
    final localClient = http.Client();
    try {
      return await localClient.get(uri).timeout(timeout);
    } finally {
      localClient.close();
    }
  }

  Future<List<InstalledAppIcon>> _queryStore(
    String term, {
    required String country,
    String? lang,
    int limit = 18,
  }) async {
    final params = <String, String>{
      'term': term,
      'country': country,
      'entity': 'software',
      'limit': '$limit',
      'lang': ?lang,
    };
    final uri = Uri.https('itunes.apple.com', '/search', params);
    final resp = await _get(uri, const Duration(seconds: 8));
    if (resp.statusCode != 200) {
      throw const FormatException('App Store 搜索服务暂不可用');
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map<String, dynamic>) return const [];
    final results = decoded['results'];
    if (results is! List) return const [];
    final out = <InstalledAppIcon>[];
    for (final item in results) {
      if (item is! Map<String, dynamic>) continue;
      final name = (item['trackName'] as String? ?? '').trim();
      final bundleId = (item['bundleId'] as String? ?? '').trim();
      final rawUrl =
          (item['artworkUrl100'] as String? ??
                  item['artworkUrl512'] as String? ??
                  item['artworkUrl60'] as String? ??
                  '')
              .trim();
      if (name.isEmpty || bundleId.isEmpty || rawUrl.isEmpty) continue;
      final parsedUrl = Uri.tryParse(rawUrl);
      if (parsedUrl == null || parsedUrl.scheme != 'https') continue;
      _iconUrlsByPackage[bundleId] = rawUrl;
      out.add(InstalledAppIcon(name, bundleId, iconUrl: rawUrl));
    }
    return out;
  }

  @override
  Future<List<InstalledAppIcon>> listApps() async => const [];

  @override
  Future<List<InstalledAppIcon>> searchApps(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final cacheKey = trimmed.toLowerCase();
    final cached = _searchCache[cacheKey];
    if (cached != null) return cached;

    final merged = <InstalledAppIcon>[];
    final seen = <String>{};

    void addAll(List<InstalledAppIcon> items) {
      for (final app in items) {
        if (seen.add(app.packageName)) {
          merged.add(app);
        }
      }
    }

    addAll(await _queryStore(trimmed, country: 'cn', lang: 'zh_cn'));

    final hasAsciiLetters = RegExp(r'[A-Za-z]').hasMatch(trimmed);
    if (merged.isEmpty || (hasAsciiLetters && merged.length < 4)) {
      try {
        addAll(await _queryStore(trimmed, country: 'us', limit: 12));
      } catch (_) {
        if (merged.isEmpty) rethrow;
      }
    }

    _searchCache[cacheKey] = merged;
    return merged;
  }

  @override
  Future<String> loadIcon(String packageName) async {
    final url = packageName.startsWith('https://')
        ? packageName
        : _iconUrlsByPackage[packageName];
    if (url == null || url.isEmpty) {
      throw const FormatException('未找到应用图标地址');
    }
    final cached = _encodedIconCache[url];
    if (cached != null) return cached;
    final resp = await _get(Uri.parse(url), const Duration(seconds: 10));
    if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
      throw const FormatException('下载应用图标失败');
    }
    final encoded = await _iconEncoder(resp.bodyBytes);
    _encodedIconCache[url] = encoded;
    return encoded;
  }
}

final AppStoreIconSource _sharedAppStoreIconSource = AppStoreIconSource();

AppIconSource defaultAppIconSource() {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return const AndroidAppIconSource();
  }
  return _sharedAppStoreIconSource;
}

Future<String?> matchInstalledAccountIcon(
  String accountName, [
  AppIconSource? source,
]) async {
  final effectiveSource = source ?? defaultAppIconSource();
  if (effectiveSource is SearchableAppIconSource) {
    final normalized = normalizeAccountIconQuery(accountName);
    if (normalized.isEmpty) return null;
    final apps = await effectiveSource.searchApps(normalized);
    for (final app in apps) {
      if (_appNameMatchesQuery(app.name, normalized) ||
          _appNameMatchesQuery(app.name, accountName)) {
        return effectiveSource.loadIcon(app.packageName);
      }
    }
    return null;
  }
  final query = accountName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (query.isEmpty) return null;
  final apps = await effectiveSource.listApps();
  for (final app in apps) {
    final name = app.name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (name.isNotEmpty && (name.contains(query) || query.contains(name))) {
      return effectiveSource.loadIcon(app.packageName);
    }
  }
  return null;
}

Future<String?> showAccountIconPicker(
  BuildContext context, {
  required String accountName,
  required String currentIcon,
  AppIconSource? source,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _AccountIconSheet(
    accountName: accountName,
    currentIcon: currentIcon,
    source: source ?? defaultAppIconSource(),
  ),
);

class _AccountIconSheet extends StatefulWidget {
  final String accountName, currentIcon;
  final AppIconSource source;
  const _AccountIconSheet({
    required this.accountName,
    required this.currentIcon,
    required this.source,
  });
  @override
  State<_AccountIconSheet> createState() => _AccountIconSheetState();
}

class _AccountIconSheetState extends State<_AccountIconSheet> {
  late AppIconSource _source;
  List<InstalledAppIcon>? apps;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  int _searchSerial = 0;
  String search = '';
  bool searching = false, busy = false;
  final iconFutures = <String, Future<String>>{};

  bool get _isOnlineSource => _source is SearchableAppIconSource;

  @override
  void initState() {
    super.initState();
    _source = widget.source;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<List<InstalledAppIcon>> getApps() async {
    if (apps != null) return apps!;
    final result = await _source.listApps();
    apps = result;
    return result;
  }

  void message(String value) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));
    }
  }

  Future<void> pickApp(InstalledAppIcon app) async {
    setState(() => busy = true);
    try {
      final icon = await _source.loadIcon(app.packageName);
      if (mounted) Navigator.pop(context, icon);
    } catch (_) {
      message('无法读取此应用图标');
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _runOnlineSearch(String rawQuery) async {
    final onlineSource = _source;
    if (onlineSource is! SearchableAppIconSource) return;
    final query = rawQuery.trim();
    final serial = ++_searchSerial;
    if (query.isEmpty) {
      setState(() {
        apps = const [];
        busy = false;
      });
      return;
    }
    setState(() => busy = true);
    try {
      final results = await onlineSource.searchApps(query);
      if (!mounted || serial != _searchSerial) return;
      setState(() {
        apps = results;
        busy = false;
      });
    } catch (_) {
      if (!mounted || serial != _searchSerial) return;
      message('搜索 App Store 图标失败，请检查网络连接');
      setState(() => busy = false);
    }
  }

  void _onSearchChanged(String value) {
    setState(() => search = value);
    if (_isOnlineSource) {
      _searchDebounce?.cancel();
      if (value.trim().isEmpty) {
        _searchSerial++;
        setState(() {
          apps = const [];
          busy = false;
        });
        return;
      }
      _searchDebounce = Timer(
        const Duration(milliseconds: 350),
        () => _runOnlineSearch(value),
      );
    }
  }

  Future<void> quickMatch() async {
    setState(() => busy = true);
    try {
      if (_source is SearchableAppIconSource) {
        final online = _source as SearchableAppIconSource;
        final term = normalizeAccountIconQuery(widget.accountName);
        if (term.isEmpty) {
          message('当前账户名较宽泛，请使用「搜索添加」查找图标');
          if (mounted) setState(() => busy = false);
          return;
        }
        final items = await online.searchApps(term);
        if (items.isEmpty) {
          message('未在 App Store 找到匹配应用，可尝试搜索其他关键词');
          if (mounted) setState(() => busy = false);
          return;
        }
        final exact = items.where(
          (app) =>
              _appNameMatchesQuery(app.name, term) ||
              _appNameMatchesQuery(app.name, widget.accountName),
        );
        if (exact.isNotEmpty) {
          await pickApp(exact.first);
          return;
        }
        if (mounted) {
          _searchController.text = term;
          setState(() {
            search = term;
            apps = items;
            searching = true;
            busy = false;
          });
        }
        return;
      }

      final items = await getApps();
      final query = widget.accountName.trim().toLowerCase().replaceAll(
        RegExp(r'\s+'),
        '',
      );
      final matches = items.where((app) {
        final name = app.name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
        return query.isNotEmpty &&
            (name.contains(query) || query.contains(name));
      }).toList();
      if (matches.isEmpty) {
        message('没有找到匹配的本机应用，可搜索或使用名称首字');
        if (mounted) setState(() => busy = false);
        return;
      }
      await pickApp(matches.first);
    } on MissingPluginException {
      _source = _sharedAppStoreIconSource;
      if (mounted) {
        await quickMatch();
      }
    } catch (_) {
      message(_isOnlineSource ? '连接 App Store 获取图标失败' : '读取本机应用失败');
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openSearch() async {
    if (_isOnlineSource) {
      final initial = normalizeAccountIconQuery(widget.accountName);
      _searchController.text = initial;
      setState(() {
        searching = true;
        search = initial;
        apps = const [];
      });
      if (initial.isNotEmpty) {
        await _runOnlineSearch(initial);
      }
      return;
    }

    setState(() {
      searching = true;
      busy = true;
    });
    try {
      await getApps();
    } on MissingPluginException {
      _source = _sharedAppStoreIconSource;
      if (mounted) {
        setState(() => busy = false);
        await openSearch();
      }
      return;
    } catch (_) {
      message('读取本机应用失败');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> upload() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      if ((await file.length() ?? 0) > 10 * 1024 * 1024) {
        message('图片超过 10 MB，请换一张较小的图片');
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        message('图片超过 10 MB，请换一张较小的图片');
        return;
      }
      final icon = await encodeAccountIcon(bytes);
      if (mounted) Navigator.pop(context, icon);
    } catch (_) {
      message('读取图片失败，请换一张图片');
    }
  }

  Widget action(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 10,
        ),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFFE7F5EF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: const Color(0xFF159F73)),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: busy ? null : onTap,
      ),
    ),
  );

  Widget _buildAppLeading(InstalledAppIcon app) {
    final url = app.iconUrl;
    if (url != null && url.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(40 * .26),
        child: Image.network(
          url,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              AccountIcon(name: app.name, pngBase64: '', size: 40),
        ),
      );
    }
    final icon = iconFutures.putIfAbsent(
      app.packageName,
      () => _source.loadIcon(app.packageName),
    );
    return FutureBuilder<String>(
      future: icon,
      builder: (context, snapshot) => AccountIcon(
        name: app.name,
        pngBase64: snapshot.data ?? '',
        size: 40,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _isOnlineSource
        ? (apps ?? const <InstalledAppIcon>[])
        : (apps ?? const <InstalledAppIcon>[])
            .where(
              (app) =>
                  app.name.toLowerCase().contains(search.trim().toLowerCase()),
            )
            .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .78,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '账户图标',
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
                  ),
                ),
                AccountIcon(
                  name: widget.accountName,
                  pngBase64: widget.currentIcon,
                  size: 48,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('选择一种方式设置账户图标', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 12),
            if (!searching)
              Expanded(
                child: ListView(
                  children: [
                    action(
                      '快速匹配',
                      _isOnlineSource
                          ? '按账户名从 App Store 匹配应用图标'
                          : '按账户名匹配本机应用图标',
                      Icons.auto_awesome,
                      quickMatch,
                    ),
                    action(
                      '使用名称首字',
                      '自动生成颜色和首字图标',
                      Icons.text_fields,
                      () => Navigator.pop(context, ''),
                    ),
                    action(
                      '搜索添加',
                      _isOnlineSource
                          ? '从 App Store 搜索并下载应用图标'
                          : '从本机应用中选择图标',
                      Icons.search,
                      openSearch,
                    ),
                    action(
                      '本地上传',
                      '选择一张本地图片作为账户图标',
                      Icons.image_outlined,
                      upload,
                    ),
                  ],
                ),
              )
            else ...[
              TextField(
                controller: _searchController,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: _isOnlineSource ? '搜索 App Store 应用' : '搜索本机应用',
                  hintText: _isOnlineSource ? '如 微信、支付宝、招商银行、PayPal' : null,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: search.isNotEmpty
                      ? IconButton(
                          tooltip: '清空',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                ),
                onChanged: _onSearchChanged,
                onSubmitted: _isOnlineSource ? _runOnlineSearch : null,
              ),
              if (_isOnlineSource) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final term in _quickSearchSuggestions)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            label: Text(term),
                            onPressed: busy
                                ? null
                                : () {
                                    _searchDebounce?.cancel();
                                    _searchController.text = term;
                                    setState(() => search = term);
                                    _runOnlineSearch(term);
                                  },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              if (busy) const LinearProgressIndicator(),
              Expanded(
                child: shown.isEmpty && !busy
                    ? Center(
                        child: Text(
                          _isOnlineSource && search.trim().isEmpty
                              ? '输入应用名称或点击上方快捷词搜索图标'
                              : '没有匹配的应用',
                        ),
                      )
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (context, index) {
                          final app = shown[index];
                          return ListTile(
                            leading: _buildAppLeading(app),
                            title: Text(
                              app.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              app.packageName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: busy ? null : () => pickApp(app),
                          );
                        },
                      ),
              ),
            ],
            TextButton(
              onPressed: () => searching
                  ? setState(() => searching = false)
                  : Navigator.pop(context),
              child: Text(searching ? '返回方式选择' : '取消'),
            ),
          ],
        ),
      ),
    );
  }
}
