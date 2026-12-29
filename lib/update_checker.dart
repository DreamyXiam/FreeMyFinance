import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cloud_sync.dart';

const appVersion = '1.2.1';

enum UpdateSource { server, github, markdown }

const updateSourcePreferenceKey = 'update_source';
UpdateSource preferredUpdateSource(String? stored) => switch (stored) {
  'github' => UpdateSource.github,
  'markdown' => UpdateSource.markdown,
  _ => UpdateSource.server,
};

class AvailableUpdate {
  final String version, url, notes;
  final bool forceUpdate;
  final bool isBeta;
  const AvailableUpdate(
    this.version,
    this.url,
    this.notes, {
    this.forceUpdate = false,
    this.isBeta = false,
  });
}

class UpdateChecker {
  final http.Client client;
  UpdateChecker({http.Client? client}) : client = client ?? http.Client();

  static int _compare(String left, String right) {
    final a = left.replaceFirst(RegExp(r'^v'), '').split('.');
    final b = right.replaceFirst(RegExp(r'^v'), '').split('.');
    if (a.length != 3 || b.length != 3) throw const FormatException('版本号无效');
    for (var i = 0; i < 3; i++) {
      final difference = int.parse(a[i]).compareTo(int.parse(b[i]));
      if (difference != 0) return difference;
    }
    return 0;
  }

  Future<AvailableUpdate?> check(
    String installedVersion, {
    UpdateSource source = UpdateSource.github,
    String serverUrl = defaultCloudSyncServerUrl,
    String? authToken,
  }) async {
    if (source == UpdateSource.server) {
      return _checkFromServer(
        installedVersion,
        serverUrl,
        authToken: authToken,
      );
    }
    return _checkFromGithub(installedVersion, source: source);
  }

  Future<AvailableUpdate?> _checkFromServer(
    String installedVersion,
    String rawServerUrl, {
    String? authToken,
  }) async {
    var base = rawServerUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final headers = <String, String>{
      'X-App-Version': installedVersion,
    };
    final token = authToken?.trim();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    late http.Response response;
    for (var attempt = 1; ; attempt++) {
      try {
        response = await client
            .get(Uri.parse('$base/api/v1/app/update'), headers: headers)
            .timeout(const Duration(seconds: 10));
        break;
      } catch (e) {
        if (attempt >= 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }
    if (response.statusCode != 200) throw const FormatException('更新源不可用');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map<String, dynamic>) throw const FormatException('更新响应无效');
    final version = ((data['version'] as String?) ?? '')
        .trim()
        .replaceFirst(RegExp(r'^v'), '');
    if (version.isEmpty || _compare(version, installedVersion) <= 0) {
      return null;
    }
    final rawUrl = ((data['download_url'] as String?) ?? '').trim();
    final candidate = Uri.tryParse(rawUrl);
    if (candidate == null ||
        candidate.scheme != 'https' ||
        candidate.host.isEmpty ||
        candidate.userInfo.isNotEmpty ||
        !candidate.path.toLowerCase().endsWith('.apk')) {
      throw const FormatException('服务端下发的 APK 下载链接无效');
    }
    return AvailableUpdate(
      version,
      candidate.toString(),
      (data['notes'] as String?) ?? '',
      forceUpdate: data['force_update'] == true,
      isBeta: data['channel'] == 'beta',
    );
  }

  Future<AvailableUpdate?> _checkFromGithub(
    String installedVersion, {
    required UpdateSource source,
  }) async {
    final response = await client
        .get(
          Uri.https(
            'api.github.com',
            '/repos/DreamyXiam/FreeMyFinance/releases/latest',
          ),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 6));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw const FormatException('更新源不可用');
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final version = (data['tag_name'] as String).replaceFirst(
      RegExp(r'^v'),
      '',
    );
    final url = Uri.tryParse(data['html_url'] as String? ?? '');
    if (url == null || url.scheme != 'https' || url.host != 'github.com') {
      throw const FormatException('发布链接无效');
    }
    if (_compare(version, installedVersion) <= 0) return null;
    var downloadUrl = url.toString();
    if (source == UpdateSource.github) {
      final assets = data['assets'] as List<dynamic>? ?? [];
      final apk = assets.cast<Map<String, dynamic>>().firstWhere(
        (asset) => (asset['name'] as String? ?? '').endsWith('.apk'),
        orElse: () => throw const FormatException('发布页缺少 Android APK'),
      );
      final assetUrl = Uri.tryParse(
        apk['browser_download_url'] as String? ?? '',
      );
      if (assetUrl == null ||
          assetUrl.scheme != 'https' ||
          assetUrl.host != 'github.com' ||
          !assetUrl.path.endsWith('.apk')) {
        throw const FormatException('APK 下载链接无效');
      }
      downloadUrl = assetUrl.toString();
    }
    if (source == UpdateSource.markdown) {
      final manifest = await client
          .get(
            Uri.https(
              'raw.githubusercontent.com',
              '/DreamyXiam/FreeMyFinance/main/update_sources.md',
            ),
          )
          .timeout(const Duration(seconds: 6));
      if (manifest.statusCode != 200 || manifest.bodyBytes.length > 16384) {
        throw const FormatException('备用更新源不可用');
      }
      final line = utf8
          .decode(manifest.bodyBytes)
          .split('\n')
          .firstWhere(
            (line) => line.trimLeft().startsWith('download_url:'),
            orElse: () => '',
          );
      final candidate = Uri.tryParse(line.split(':').skip(1).join(':').trim());
      if (candidate == null ||
          candidate.scheme != 'https' ||
          candidate.host.isEmpty ||
          candidate.userInfo.isNotEmpty) {
        throw const FormatException('备用更新链接必须是 HTTPS 地址');
      }
      downloadUrl = candidate.toString();
    }
    return AvailableUpdate(version, downloadUrl, data['body'] as String? ?? '');
  }

  void close() => client.close();
}
