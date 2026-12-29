import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/ai_prompts.dart';
import 'package:free_my_finance/be_ui.dart';
import 'package:free_my_finance/card_number_store.dart';
import 'package:free_my_finance/category_visuals.dart';
import 'package:free_my_finance/cloud_sync.dart';
import 'package:free_my_finance/launcher_icon_switcher.dart';
import 'package:free_my_finance/ledger.dart';
import 'package:free_my_finance/main.dart';
import 'package:free_my_finance/my_page.dart';
import 'package:free_my_finance/theme_controller.dart';
import 'package:free_my_finance/update_checker.dart';

class _MemVault implements CloudSecretVault {
  final Map<String, String> _m = {};
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
  @override
  Future<void> delete(String key) async => _m.remove(key);
}

class _MemCardStore implements CardNumberStore {
  final Map<String, String> _m = {};
  @override
  Future<String?> read(String reference) async => _m[reference];
  @override
  Future<void> write(String reference, String value) async =>
      _m[reference] = value;
  @override
  Future<void> delete(String reference) async => _m.remove(reference);
}

void main() {
  test('CloudSyncController syncs avatar, bookkeeping days, and app settings while strictly excluding CVV', () async {
    SharedPreferences.setMockInitialValues({});
    String? storedPayload;
    String? storedSettings;
    int storedDays = 0;
    String storedAvatar = '';
    int storedRev = 0;

    http.Response jsonResp(Map<String, dynamic> data, [int code = 200]) =>
        http.Response.bytes(
          utf8.encode(jsonEncode(data)),
          code,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

    final mockClient = MockClient((req) async {
      final path = req.url.path;
      if (path == '/api/v1/health') {
        return jsonResp({'ok': true});
      }
      if (path == '/api/v1/auth/send-code') {
        return jsonResp({'ok': true, 'dev_code': '654321'});
      }
      if (path == '/api/v1/auth/register') {
        return jsonResp({
          'token': 'jwt-test-token',
          'user': {'id': 1, 'email': 'stu@sitmc.club', 'nickname': '学霸君'},
        });
      }
      if (path == '/api/v1/auth/profile' && req.method == 'PATCH') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (body['avatar'] is String) {
          storedAvatar = body['avatar'] as String;
        }
        return jsonResp({
          'user': {
            'id': 1,
            'email': 'stu@sitmc.club',
            'nickname': '学霸君',
            'avatar': storedAvatar,
          },
        });
      }
      if (path == '/api/v1/sync/ledger' && req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        storedPayload = body['payload'] as String;
        storedSettings = body['settings_json'] as String?;
        storedDays = (body['bookkeeping_days'] as num?)?.toInt() ?? 0;
        storedRev += 1;
        return jsonResp({
          'ok': true,
          'revision': storedRev,
          'updated_at': 1797078000,
        });
      }
      if (path == '/api/v1/sync/meta') {
        return jsonResp({
          'has_data': storedPayload != null,
          'latest_revision': storedRev,
          'account_count': 1,
          'entry_count': 2,
          'bookkeeping_days': storedDays,
          'updated_at': 1797078000,
          'user': {
            'id': 1,
            'email': 'stu@sitmc.club',
            'nickname': '学霸君',
            'avatar': storedAvatar,
          },
          'snapshots': [
            if (storedPayload != null)
              {
                'revision': storedRev,
                'account_count': 1,
                'entry_count': 2,
                'bookkeeping_days': storedDays,
                'device_name': 'android',
                'updated_at': 1797078000,
              },
          ],
        });
      }
      if (path == '/api/v1/sync/ledger' && req.method == 'GET') {
        return jsonResp({
          'revision': storedRev,
          'updated_at': 1797078000,
          'bookkeeping_days': storedDays,
          'payload': storedPayload ?? '',
          'rules_json': '[]',
          'settings_json': storedSettings ?? '',
          'user': {
            'id': 1,
            'email': 'stu@sitmc.club',
            'nickname': '学霸君',
            'avatar': storedAvatar,
          },
        });
      }
      return http.Response('not found', 404);
    });

    final sync = CloudSyncController(client: mockClient, vault: _MemVault());
    await sync.initialize();
    expect(await sync.checkServerHealth(), isTrue);

    final devCode = await sync.sendEmailCode(
      emailAddress: 'stu@sitmc.club',
      purpose: 'register',
    );
    expect(devCode, '654321');

    await sync.registerWithEmail(
      emailAddress: 'stu@sitmc.club',
      code: '654321',
      password: 'Password123!',
      nicknameInput: '学霸君',
    );
    expect(sync.isConnected, isTrue);
    expect(sync.displayIdentity, '学霸君');

    await sync.updateAvatar('preset:cat');
    expect(sync.avatar, 'preset:cat');

    final prefsA = await SharedPreferences.getInstance();
    await prefsA.setString(themeSkinPreferenceKey, 'violet');
    await prefsA.setBool('show_account_balances', false);

    final ledgerA = await Ledger.load();
    final cardStoreA = _MemCardStore();
    await AccountWriter(ledgerA, cardStoreA).save(
      Account(
        id: 'a1',
        name: '校园联名信用卡',
        kind: 'credit',
        lastFour: '7890',
        openingCents: 30000,
      ),
      cardNumber: '6222021234567890',
      cvv: '839',
    );
    // CVV & full card number exist only in local CardNumberStore
    expect(await cardStoreA.read(cvvStorageRef('a1')), '839');
    expect(ledgerA.exportBackup(), isNot(contains('839')));
    expect(ledgerA.exportBackup(), isNot(contains('6222021234567890')));

    await ledgerA.addEntry(
      Entry(
        id: 'e1',
        accountId: 'a1',
        cents: 1500,
        income: false,
        category: '餐饮',
        note: '食堂套餐',
        date: DateTime(2026, 12, 12),
      ),
    );
    await ledgerA.addEntry(
      Entry(
        id: 'e2',
        accountId: 'a1',
        cents: 1000,
        income: false,
        category: '餐饮',
        note: '早餐豆浆',
        date: DateTime(2026, 12, 13),
      ),
    );

    expect(await sync.pushLedger(ledgerA), isTrue);
    expect(sync.lastRevision, 1);
    // Both automatic silent push and manual push with identical content hash must be skipped
    expect(await sync.pushLedger(ledgerA, silent: true), isFalse);
    expect(await sync.pushLedger(ledgerA), isFalse);
    expect(sync.lastRevision, 1);
    expect(storedDays, 2);
    // Verify cloud payload strictly omits CVV, full card number, and local cardRef pointer
    expect(storedPayload, isNot(contains('839')));
    expect(storedPayload, isNot(contains('6222021234567890')));
    final cloudAccountJson =
        (jsonDecode(storedPayload!)['accounts'] as List).first
            as Map<String, dynamic>;
    expect(cloudAccountJson['cardRef'], isEmpty);

    // Simulate clean new device (empty SharedPreferences & empty ledger) and pull from cloud
    SharedPreferences.setMockInitialValues({});
    final freshTheme = ThemeController();
    sync.attachThemeController(freshTheme);
    final freshLedger = await Ledger.load();
    expect(freshLedger.accounts, isEmpty);

    await sync.pullAndRestore(freshLedger);
    expect(freshLedger.accounts.length, 1);
    expect(freshLedger.accounts.first.name, '校园联名信用卡');
    expect(freshLedger.accounts.first.cardRef, isEmpty);
    expect(freshLedger.entries.length, 2);
    expect(freshLedger.balance('a1'), 27500);
    expect(sync.avatar, 'preset:cat');
    expect(sync.effectiveBookkeepingDays(freshLedger), 2);
    expect(freshTheme.skin, BeSkin.violet);
    final prefsB = await SharedPreferences.getInstance();
    expect(prefsB.getBool('show_account_balances'), isFalse);
  });

  test('CategoryVisuals assigns distinct colorful icons and ThemeSkin switches palettes', () {
    final dining = CategoryVisuals.resolve('餐饮', income: false, isDark: false);
    final tea = CategoryVisuals.resolve('奶茶咖啡', income: false, isDark: false);
    final salary = CategoryVisuals.resolve('工资', income: true, isDark: false);
    expect(dining.icon, isNot(equals(tea.icon)));
    expect(dining.icon, isNot(equals(salary.icon)));

    final mintLight = BeColors.forSkin(BeSkin.mint, isDark: false);
    final violetDark = BeColors.forSkin(BeSkin.violet, isDark: true);
    expect(mintLight.accent, isNot(equals(violetDark.accent)));
    expect(LauncherIconSwitcher.options.length, 4);
    expect(builtInAiPrompts.length, greaterThanOrEqualTo(6));
    expect(
      matchBuiltInAiPrompt(builtInAiPrompts[1].prompt)?.id,
      'student',
    );
  });

  testWidgets('merged Overview+Bills, Bento Reports, and top-right three-dots 我的 work seamlessly', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'last_seen_app_version_v1': '1.1.0',
      'has_seen_initial_auth_v1': true,
      'onboarding_never_show_v1': true,
      'new_year_2027_auto_shown_v1': true,
        'spring_festival_2027_auto_shown_v1': true,
    });
    final ledger = await Ledger.load();
    await ledger.addAccount(Account(id: 'a1', name: '生活费卡', openingCents: 200000));
    await ledger.addEntry(
      Entry(
        id: 'e1',
        accountId: 'a1',
        cents: 2500,
        income: false,
        category: '餐饮',
        note: '午餐',
        date: DateTime.now(),
      ),
    );
    await ledger.setMonthlyBudget(150000);
    final themeCtrl = ThemeController();

    await tester.pumpWidget(
      ThemeScope(
        controller: themeCtrl,
        child: MaterialApp(
          theme: beTheme(themeCtrl.skin),
          home: Home(
            ledger: ledger,
            cloudSync: CloudSyncController(vault: _MemVault()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder verticalScrollableIn(Finder parent) => find.descendant(
          of: parent,
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );

    // Unified home tab shows Overview hero card + daily allowance + Bills section
    expect(find.textContaining('接下来日均可花'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('午餐'),
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    expect(find.text('午餐'), findsOneWidget);

    // Switch to redesigned Bento Reports tab
    await tester.tap(find.text('统计'));
    await tester.pumpAndSettle();
    expect(find.textContaining('净结余'), findsOneWidget);
    expect(find.textContaining('日均支出'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('支出分类占比'),
      200,
      scrollable: verticalScrollableIn(find.byType(ReportView)),
    );
    expect(find.text('支出分类占比'), findsOneWidget);

    // Tap top-right three-dots button to open 「我的」
    await tester.tap(find.byTooltip('我的'));
    await tester.pumpAndSettle();

    expect(find.text('登录 / 注册云同步'), findsOneWidget);
    expect(find.text('记账天数'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('外观、主题与桌面图标'),
      200,
      scrollable: verticalScrollableIn(find.byType(MyPageScreen)),
    );
    expect(find.text('外观、主题与桌面图标'), findsOneWidget);
  });

  test('CloudSyncController sends X-App-Version on auth, profile, AI, and sync requests', () async {
    SharedPreferences.setMockInitialValues({});
    final recorded = <String, String?>{};
    final sampleBackup = (await Ledger.load()).exportBackup(forCloudSync: true);

    http.Response jsonResp(Map<String, dynamic> data, [int code = 200]) =>
        http.Response.bytes(
          utf8.encode(jsonEncode(data)),
          code,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

    final mockClient = MockClient((req) async {
      recorded['${req.method} ${req.url.path}'] = req.headers['X-App-Version'];
      switch ('${req.method} ${req.url.path}') {
        case 'POST /api/v1/auth/send-code':
          return jsonResp({'ok': true, 'dev_code': '123456'});
        case 'POST /api/v1/auth/register':
        case 'POST /api/v1/auth/login':
        case 'POST /api/v1/auth/reset-password':
          return jsonResp({
            'token': 'jwt-ver-token',
            'user': {
              'id': 1,
              'email': 'ver@sitmc.club',
              'nickname': '测试员',
              'avatar': 'preset:cat',
            },
          });
        case 'PATCH /api/v1/auth/profile':
          return jsonResp({
            'user': {
              'id': 1,
              'email': 'ver@sitmc.club',
              'nickname': '新昵称',
              'avatar': 'preset:dog',
            },
          });
        case 'GET /api/v1/sync/meta':
          return jsonResp({
            'has_data': true,
            'latest_revision': 1,
            'account_count': 0,
            'entry_count': 0,
            'bookkeeping_days': 0,
            'updated_at': 1797078000,
            'snapshots': const [],
          });
        case 'PUT /api/v1/sync/ledger':
          return jsonResp({'ok': true, 'revision': 2, 'updated_at': 1797078001});
        case 'GET /api/v1/sync/ledger':
          return jsonResp({
            'revision': 2,
            'updated_at': 1797078001,
            'bookkeeping_days': 1,
            'payload': sampleBackup,
            'rules_json': '[]',
            'settings_json': '',
          });
        case 'GET /api/v1/ai/quota':
          return jsonResp({
            'enabled': true,
            'configured': true,
            'model': 'deepseek-flash',
            'month': '2026-12',
            'used': 1,
            'limit': 10,
            'remaining': 9,
          });
        case 'POST /api/v1/ai/chat':
          return jsonResp({
            'choices': const [],
            '_quota': {
              'month': '2026-12',
              'used': 2,
              'limit': 10,
              'remaining': 8,
            },
          });
        default:
          return http.Response('not found', 404);
      }
    });

    final sync = CloudSyncController(client: mockClient, vault: _MemVault());
    await sync.initialize();
    final ledger = await Ledger.load();

    await sync.sendEmailCode(emailAddress: 'ver@sitmc.club', purpose: 'register');
    await sync.registerWithEmail(
      emailAddress: 'ver@sitmc.club',
      code: '123456',
      password: 'Password123!',
    );
    await sync.loginWithEmail(
      emailAddress: 'ver@sitmc.club',
      password: 'Password123!',
    );
    await sync.resetPasswordWithEmail(
      emailAddress: 'ver@sitmc.club',
      code: '123456',
      newPassword: 'Password456!',
    );
    await sync.updateNickname('新昵称');
    await sync.updateAvatar('preset:dog');
    await sync.fetchMeta();
    await sync.pushLedger(ledger);
    await sync.pullAndRestore(ledger);
    await sync.fetchSharedAiQuota();
    await sync.callSharedAiChat(
      messages: const [
        {'role': 'user', 'content': 'hi'},
      ],
    );

    for (final endpoint in const [
      'POST /api/v1/auth/send-code',
      'POST /api/v1/auth/register',
      'POST /api/v1/auth/login',
      'POST /api/v1/auth/reset-password',
      'PATCH /api/v1/auth/profile',
      'GET /api/v1/sync/meta',
      'PUT /api/v1/sync/ledger',
      'GET /api/v1/sync/ledger',
      'GET /api/v1/ai/quota',
      'POST /api/v1/ai/chat',
    ]) {
      expect(
        recorded[endpoint],
        appVersion,
        reason: '$endpoint should include X-App-Version header',
      );
    }
  });

  test('mergeLedgerBackups preserves concurrent multi-device additions and respects single-side deletions', () async {
    SharedPreferences.setMockInitialValues({});
    final baseLedger = await Ledger.load();
    await baseLedger.addAccount(
      Account(id: 'a1', name: '招商银行', openingCents: 10000),
    );
    await baseLedger.addEntry(
      Entry(
        id: 'e_keep',
        accountId: 'a1',
        cents: 1500,
        income: false,
        category: '餐饮',
        note: '早餐',
        date: DateTime(2026, 12, 20, 8),
      ),
    );
    await baseLedger.addEntry(
      Entry(
        id: 'e_delete_on_remote',
        accountId: 'a1',
        cents: 800,
        income: false,
        category: '交通',
        note: '地铁',
        date: DateTime(2026, 12, 20, 9),
      ),
    );
    final baseJson = baseLedger.exportBackup(forCloudSync: true);

    // Device A (local): adds e_local_only
    await baseLedger.addEntry(
      Entry(
        id: 'e_local_only',
        accountId: 'a1',
        cents: 3200,
        income: false,
        category: '餐饮',
        note: 'Android 午饭',
        date: DateTime(2026, 12, 21, 12),
      ),
    );
    final localJson = baseLedger.exportBackup(forCloudSync: true);

    // Device B (remote): deletes e_delete_on_remote, adds e_remote_only and account a2
    SharedPreferences.setMockInitialValues({});
    final remoteLedger = await Ledger.load();
    await remoteLedger.restoreBackup(baseJson);
    await remoteLedger.deleteEntry('e_delete_on_remote');
    await remoteLedger.addAccount(
      Account(id: 'a2', name: '微信', openingCents: 5000),
    );
    await remoteLedger.addEntry(
      Entry(
        id: 'e_remote_only',
        accountId: 'a2',
        cents: 4500,
        income: false,
        category: '购物',
        note: 'iPhone 咖啡',
        date: DateTime(2026, 12, 21, 15),
      ),
    );
    final remoteJson = remoteLedger.exportBackup(forCloudSync: true);

    final mergedJson = mergeLedgerBackups(
      localJson: localJson,
      remoteJson: remoteJson,
      baseJson: baseJson,
    );

    SharedPreferences.setMockInitialValues({});
    final verifyLedger = await Ledger.load();
    await verifyLedger.restoreBackup(mergedJson);

    expect(verifyLedger.accounts.map((a) => a.id).toSet(), {'a1', 'a2'});
    expect(
      verifyLedger.entries.map((e) => e.id).toSet(),
      {'e_keep', 'e_local_only', 'e_remote_only'},
    );
  });

  test('CloudSyncController.syncNow pulls updates and auto-merges on HTTP 409 revision conflict', () async {
    SharedPreferences.setMockInitialValues({});
    final ledger = await Ledger.load();
    await ledger.addAccount(
      Account(id: 'a1', name: '微信', openingCents: 10000),
    );
    await ledger.addEntry(
      Entry(
        id: 'e1',
        accountId: 'a1',
        cents: 1000,
        income: false,
        category: '餐饮',
        note: '初始账单',
        date: DateTime(2026, 12, 20),
      ),
    );

    var serverRev = 1;
    var serverPayload = ledger.exportBackup(forCloudSync: true);

    http.Response jsonResp(Map<String, dynamic> data, [int code = 200]) =>
        http.Response.bytes(
          utf8.encode(jsonEncode(data)),
          code,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/v1/auth/login') {
        return jsonResp({
          'token': 'jwt-sync-token',
          'user': {'id': 1, 'email': 'multi@sitmc.club', 'nickname': '多端'},
        });
      }
      if (req.url.path == '/api/v1/sync/meta') {
        return jsonResp({
          'has_data': true,
          'latest_revision': serverRev,
          'account_count': 1,
          'entry_count': 1,
          'bookkeeping_days': 1,
          'updated_at': 1797078000,
          'snapshots': const [],
        });
      }
      if (req.url.path == '/api/v1/sync/ledger' && req.method == 'GET') {
        return jsonResp({
          'revision': serverRev,
          'updated_at': 1797078000,
          'bookkeeping_days': 1,
          'payload': serverPayload,
          'rules_json': '[]',
          'settings_json': '',
        });
      }
      if (req.url.path == '/api/v1/sync/ledger' && req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final baseRev = (body['base_revision'] as num?)?.toInt();
        if (baseRev != null && baseRev < serverRev) {
          return jsonResp({
            'detail': '云端已有更新版本',
            'code': 'revision_conflict',
            'latest_revision': serverRev,
          }, 409);
        }
        serverRev += 1;
        serverPayload = body['payload'] as String;
        return jsonResp({'ok': true, 'revision': serverRev});
      }
      return http.Response('not found', 404);
    });

    final sync = CloudSyncController(client: mockClient, vault: _MemVault());
    await sync.initialize();
    await sync.loginWithEmail(
      emailAddress: 'multi@sitmc.club',
      password: 'Password123!',
    );
    await sync.pullAndRestore(ledger);
    expect(sync.lastRevision, 1);

    // Simulate another device pushing rev 2 with entry e_other
    final otherData = jsonDecode(serverPayload) as Map<String, dynamic>;
    (otherData['entries'] as List).add(
      Entry(
        id: 'e_other',
        accountId: 'a1',
        cents: 2200,
        income: false,
        category: '交通',
        note: 'iPad 记录',
        date: DateTime(2026, 12, 22),
      ).toJson(),
    );
    serverPayload = jsonEncode(otherData);
    serverRev = 2;

    // Local has NO edits -> syncNow should cleanly pull rev 2
    final pullOutcome = await sync.syncNow(ledger);
    expect(pullOutcome, CloudSyncOutcome.pulled);
    expect(sync.lastRevision, 2);
    expect(ledger.entries.map((e) => e.id).toSet(), {'e1', 'e_other'});

    // Now simulate concurrent edits: remote pushes rev 3 (e_remote_3), local adds e_local_3 while still at rev 2
    final remote3 = jsonDecode(serverPayload) as Map<String, dynamic>;
    (remote3['entries'] as List).add(
      Entry(
        id: 'e_remote_3',
        accountId: 'a1',
        cents: 3300,
        income: false,
        category: '餐饮',
        note: '另一台手机记录',
        date: DateTime(2026, 12, 23),
      ).toJson(),
    );
    serverPayload = jsonEncode(remote3);
    serverRev = 3;

    await ledger.addEntry(
      Entry(
        id: 'e_local_3',
        accountId: 'a1',
        cents: 4400,
        income: false,
        category: '购物',
        note: '本机离线记录',
        date: DateTime(2026, 12, 23, 18),
      ),
    );

    // Pushing with stale base_revision=2 hits 409 -> auto-merges -> uploads rev 4 with BOTH entries!
    final pushed = await sync.pushLedger(ledger);
    expect(pushed, isTrue);
    expect(sync.lastRevision, 4);
    expect(
      ledger.entries.map((e) => e.id).toSet(),
      {'e1', 'e_other', 'e_remote_3', 'e_local_3'},
    );
  });
}
