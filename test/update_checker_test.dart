import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:free_my_finance/update_checker.dart';

void main() {
  test('missing preference defaults to domestic server direct source', () {
    expect(preferredUpdateSource(null), UpdateSource.server);
    expect(preferredUpdateSource('server'), UpdateSource.server);
    expect(preferredUpdateSource('github'), UpdateSource.github);
    expect(preferredUpdateSource('markdown'), UpdateSource.markdown);
  });

  test('domestic server direct source fetches compact JSON without touching GitHub', () async {
    final checker = UpdateChecker(
      client: MockClient((request) async {
        expect(request.url.host, 'sync.dexyumc0.bond');
        expect(request.url.port, 4433);
        expect(request.url.path, '/api/v1/app/update');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'version': '1.1.2',
              'download_url': 'https://cloud.sitmc.club/f/demo/FreeMyFinance-v1.1.2-android.apk',
              'notes': '国内直连秒更说明',
              'force_update': false,
            }),
          ),
          200,
        );
      }),
    );
    final update = await checker.check(
      '1.1.0',
      source: UpdateSource.server,
      serverUrl: 'http://sync.dexyumc0.bond:4433',
    );
    expect(update?.version, '1.1.2');
    expect(
      update?.url,
      'https://cloud.sitmc.club/f/demo/FreeMyFinance-v1.1.2-android.apk',
    );
    expect(update?.notes, '国内直连秒更说明');
    expect(
      await checker.check(
        '1.1.2',
        source: UpdateSource.server,
        serverUrl: 'http://sync.dexyumc0.bond:4433',
      ),
      isNull,
    );
    checker.close();
  });

  test(
    'alternative source reads a download URL from the repository Markdown',
    () async {
      final checker = UpdateChecker(
        client: MockClient((request) async {
          if (request.url.host == 'api.github.com') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'tag_name': 'v1.0.3',
                  'html_url': 'https://github.com/DreamyXiam/FreeMyFinance/releases/tag/v1.0.3',
                  'body': '修复说明',
                }),
              ),
              200,
            );
          }
          expect(
            request.url.path,
            '/DreamyXiam/FreeMyFinance/main/update_sources.md',
          );
          return http.Response.bytes(
            utf8.encode(
              '''# 下载源\n\ndownload_url: https://example.com/app-1.0.3.apk\n''',
            ),
            200,
          );
        }),
      );
      final update = await checker.check(
        '1.0.2',
        source: UpdateSource.markdown,
      );
      expect(update?.version, '1.0.3');
      expect(update?.url, 'https://example.com/app-1.0.3.apk');
      checker.close();
    },
  );

  test(
    'alternative source rejects an unsafe or missing download URL',
    () async {
      final checker = UpdateChecker(
        client: MockClient((request) async {
          if (request.url.host == 'api.github.com') {
            return http.Response(
              jsonEncode({
                'tag_name': 'v1.0.3',
                'html_url': 'https://github.com/DreamyXiam/FreeMyFinance/releases/tag/v1.0.3',
              }),
              200,
            );
          }
          return http.Response('download_url: http://example.com/app.apk', 200);
        }),
      );
      expect(
        () => checker.check('1.0.2', source: UpdateSource.markdown),
        throwsFormatException,
      );
      checker.close();
    },
  );

  test('only newer stable GitHub releases prompt an update', () async {
    final checker = UpdateChecker(
      client: MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.github.com/repos/DreamyXiam/FreeMyFinance/releases/latest',
        );
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'tag_name': 'v1.1.0',
              'html_url': 'https://github.com/DreamyXiam/FreeMyFinance/releases/tag/v1.1.0',
              'body': '更新说明',
              'assets': [
                {
                  'name': 'FreeMyFinance-v1.1.0-android.apk',
                  'browser_download_url': 'https://github.com/DreamyXiam/FreeMyFinance/releases/download/v1.1.0/app.apk',
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    final update = await checker.check('1.0.0');
    expect(update?.version, '1.1.0');
    expect(
      update?.url,
      'https://github.com/DreamyXiam/FreeMyFinance/releases/download/v1.1.0/app.apk',
    );
    expect(await checker.check('1.1.0'), isNull);
    expect(await checker.check('2.0.0'), isNull);
    checker.close();
  });
}
