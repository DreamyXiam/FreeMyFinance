import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:free_my_finance/account_icon_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeAppIcons implements AppIconSource {
  @override
  Future<List<InstalledAppIcon>> listApps() async => [
    const InstalledAppIcon('支付宝', 'com.example.alipay'),
    const InstalledAppIcon('微信', 'com.example.wechat'),
  ];
  @override
  Future<String> loadIcon(String packageName) async => 'icon-from-$packageName';
}

class FakeSearchableAppIcons implements SearchableAppIconSource {
  final List<String> searchedTerms = [];

  @override
  Future<List<InstalledAppIcon>> listApps() async => const [];

  @override
  Future<List<InstalledAppIcon>> searchApps(String query) async {
    searchedTerms.add(query);
    if (query.contains('招商')) {
      return const [
        InstalledAppIcon('招商银行', 'com.cmbchina.MPB'),
        InstalledAppIcon('掌上生活', 'com.cmbchina.life'),
      ];
    }
    if (query.contains('PayPal')) {
      return const [
        InstalledAppIcon('PayPal', 'com.yourcompany.PPClient'),
      ];
    }
    return const [];
  }

  @override
  Future<String> loadIcon(String packageName) async => 'online-$packageName';
}

void main() {
  test(
    'name matching returns an installed icon and ignores unmatched names',
    () async {
      expect(
        await matchInstalledAccountIcon('支付宝账户', FakeAppIcons()),
        'icon-from-com.example.alipay',
      );
      expect(await matchInstalledAccountIcon('不存在', FakeAppIcons()), isNull);
    },
  );

  test(
    'normalizeAccountIconQuery strips suffixes, expands Chinese bank aliases, and skips generic names',
    () {
      expect(normalizeAccountIconQuery('招行信用卡'), '招商银行');
      expect(normalizeAccountIconQuery('工行工资卡'), '中国工商银行');
      expect(normalizeAccountIconQuery('微信零钱'), '微信');
      expect(normalizeAccountIconQuery('支付宝余额'), '支付宝');
      expect(normalizeAccountIconQuery('现金'), '');
      expect(normalizeAccountIconQuery('储蓄卡'), '');
      expect(normalizeAccountIconQuery('PayPal'), 'PayPal');
    },
  );

  test(
    'AppStoreIconSource searches CN store, falls back to US store, and caches downloaded icons',
    () async {
      final requestedUrls = <Uri>[];
      final mockClient = MockClient((req) async {
        requestedUrls.add(req.url);
        if (req.url.host == 'itunes.apple.com') {
          final country = req.url.queryParameters['country'];
          final term = req.url.queryParameters['term'];
          if (term == '招商银行' && country == 'cn') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'results': [
                    {
                      'trackName': '招商银行',
                      'bundleId': 'com.cmbchina.MPB',
                      'artworkUrl100': 'https://is1-ssl.mzstatic.com/cmb.png',
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (term == 'Revolut' && country == 'cn') {
            return http.Response(jsonEncode({'results': const []}), 200);
          }
          if (term == 'Revolut' && country == 'us') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'results': [
                    {
                      'trackName': 'Revolut: Spend, Save, Trade',
                      'bundleId': 'com.revolut.revolut',
                      'artworkUrl100': 'https://is1-ssl.mzstatic.com/rev.png',
                    },
                  ],
                }),
              ),
              200,
            );
          }
          return http.Response(jsonEncode({'results': const []}), 200);
        }
        if (req.url.toString() == 'https://is1-ssl.mzstatic.com/cmb.png') {
          return http.Response.bytes(Uint8List.fromList([1, 2, 3, 4]), 200);
        }
        if (req.url.toString() == 'https://is1-ssl.mzstatic.com/rev.png') {
          return http.Response.bytes(Uint8List.fromList([5, 6, 7, 8]), 200);
        }
        return http.Response('not found', 404);
      });

      final source = AppStoreIconSource(
        client: mockClient,
        iconEncoder: (bytes) async => 'encoded-${bytes.join(',')}',
      );

      expect(
        await matchInstalledAccountIcon('招行信用卡', source),
        'encoded-1,2,3,4',
      );
      expect(await matchInstalledAccountIcon('现金', source), isNull);

      final overseas = await source.searchApps('Revolut');
      expect(overseas.map((e) => e.packageName), ['com.revolut.revolut']);
      expect(await source.loadIcon('com.revolut.revolut'), 'encoded-5,6,7,8');
      // Cached second call should not hit network again.
      final countBefore = requestedUrls.length;
      expect(await source.loadIcon('com.revolut.revolut'), 'encoded-5,6,7,8');
      expect(requestedUrls.length, countBefore);
    },
  );

  testWidgets(
    'quick match picks an installed app icon, while initials stay available',
    (tester) async {
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => selected = await showAccountIconPicker(
                  context,
                  accountName: '支付宝',
                  currentIcon: '',
                  source: FakeAppIcons(),
                ),
                child: const Text('打开图标选择'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开图标选择'));
      await tester.pumpAndSettle();
      expect(find.text('快速匹配'), findsOneWidget);
      await tester.tap(find.text('快速匹配'));
      await tester.pumpAndSettle();
      expect(selected, 'icon-from-com.example.alipay');
      await tester.tap(find.text('打开图标选择'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('本地上传'),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('本地上传'), findsOneWidget);
      await tester.ensureVisible(find.text('使用名称首字'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用名称首字'));
      await tester.pumpAndSettle();
      expect(selected, '');
    },
  );

  testWidgets(
    'iOS/online SearchableAppIconSource supports quick match and App Store search',
    (tester) async {
      String? selected;
      final onlineSource = FakeSearchableAppIcons();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => selected = await showAccountIconPicker(
                  context,
                  accountName: '招行信用卡',
                  currentIcon: '',
                  source: onlineSource,
                ),
                child: const Text('打开在线图标'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开在线图标'));
      await tester.pumpAndSettle();
      expect(find.text('按账户名从 App Store 匹配应用图标'), findsOneWidget);
      await tester.tap(find.text('快速匹配'));
      await tester.pumpAndSettle();
      expect(selected, 'online-com.cmbchina.MPB');

      // Open search view and search for PayPal
      await tester.tap(find.text('打开在线图标'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('搜索添加'));
      await tester.pumpAndSettle();
      expect(find.text('招商银行'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'PayPal');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'PayPal'));
      await tester.pumpAndSettle();
      expect(selected, 'online-com.yourcompany.PPClient');
    },
  );
}
