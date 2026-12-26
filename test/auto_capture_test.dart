import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/auto_capture.dart';
import 'package:free_my_finance/auto_capture_page.dart';
import 'package:free_my_finance/ledger.dart';
import 'package:free_my_finance/screenshot_capture.dart';

class _FakeAutoCaptureBridge extends AutoCaptureBridge {
  bool granted = true;
  bool enabled = true;
  final List<RawCapturedNotification> queue;

  _FakeAutoCaptureBridge({List<RawCapturedNotification>? queue})
    : queue = queue ?? [];

  @override
  bool get isSupported => true;

  @override
  Future<bool> isPermissionGranted() async => granted;

  @override
  Future<bool> isAccessibilityGranted() async => true;

  @override
  Future<bool> isPostNotificationGranted() async => true;

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> setEnabled(bool value) async => enabled = value;

  @override
  Future<bool> isFlipOcrSupported() async => true;

  @override
  Future<bool> isFlipOcrEnabled() async => false;

  @override
  Future<void> setFlipOcrEnabled(bool value) async {}

  @override
  Future<bool> isFlipOcrPaymentAppsOnly() async => true;

  @override
  Future<void> setFlipOcrPaymentAppsOnly(bool value) async {}

  @override
  Future<List<RawCapturedNotification>> getPendingRaw() async =>
      List.unmodifiable(queue);

  @override
  Future<void> removePending(String id, {bool forgetFingerprint = false}) async =>
      queue.removeWhere((item) => item.id == id);

  @override
  Future<void> clearPending() async => queue.clear();

  @override
  Future<List<String>> getDebugLogs() async => const [];
}

void main() {
  test('parses WeChat expense, income, and ignores chat messages', () {
    final expense = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: '1',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '你已向星巴克付款32.50元（零钱）',
        postTime: DateTime(2026, 12, 11, 10, 30),
      ),
    );
    expect(expense, isNotNull);
    expect(expense!.source, CaptureSource.wechat);
    expect(expense.cents, 3250);
    expect(expense.income, isFalse);
    expect(expense.merchant, '星巴克');
    expect(expense.paymentMethod, '零钱');

    final income = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: '2',
        packageName: 'com.tencent.mm',
        title: '微信收款助手',
        text: '微信支付收款100.00元',
        postTime: DateTime(2026, 12, 11, 11, 0),
      ),
    );
    expect(income, isNotNull);
    expect(income!.cents, 10000);
    expect(income.income, isTrue);

    final chat = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: '3',
        packageName: 'com.tencent.mm',
        title: '张三',
        text: '今晚请我吃50元火锅吧，我已经付款了',
        postTime: DateTime(2026, 12, 11, 12, 0),
      ),
    );
    expect(chat, isNull);
  });

  test('parses Alipay card payment without confusing last4 digits and filters promos', () {
    final alipay = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'a1',
        packageName: 'com.eg.android.AlipayGphone',
        title: '支付宝通知',
        text: '通过招商银行信用卡(1234)向美团外卖付款28.50元，收款方：美团外卖，支付时间 2026-12-08 14:22:10',
        postTime: DateTime(2026, 12, 11, 12, 15),
      ),
    );
    expect(alipay, isNotNull);
    expect(alipay!.source, CaptureSource.alipay);
    expect(alipay.cents, 2850);
    expect(alipay.income, isFalse);
    expect(alipay.merchant, '美团外卖');
    expect(alipay.paymentMethod, '招商银行信用卡(1234)');
    expect(alipay.capturedAt, DateTime(2026, 12, 8, 14, 22, 10));

    final promo = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'a2',
        packageName: 'com.eg.android.AlipayGphone',
        title: '支付宝',
        text: '领红包立减10元，马上支付享优惠',
        postTime: DateTime(2026, 12, 11, 13, 0),
      ),
    );
    expect(promo, isNull);
  });

  test('rule store learns merchant category and account', () async {
    SharedPreferences.setMockInitialValues({});
    final ledger = await Ledger.load();
    await ledger.addAccount(Account(id: 'wx', name: '微信零钱', openingCents: 10000));
    await ledger.addAccount(Account(id: 'cc', name: '招行信用卡', openingCents: 0));

    final store = CaptureRuleStore();
    final payment = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'r1',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '你已向楼下便利店付款15.00元',
        postTime: DateTime(2026, 12, 11, 14, 0),
      ),
    )!;

    final initial = store.suggest(payment, ledger, await store.loadAll());
    expect(initial.matchedRule, isFalse);
    expect(initial.category, '购物');
    expect(initial.accountId, 'wx');

    await store.saveRule(
      const LearnedCaptureRule(
        merchant: '楼下便利店',
        category: '餐饮',
        accountId: 'cc',
        income: false,
      ),
    );
    final learned = store.suggest(payment, ledger, await store.loadAll());
    expect(learned.matchedRule, isTrue);
    expect(learned.category, '餐饮');
    expect(learned.accountId, 'cc');

    // Fuzzy branch-suffix match ("楼下便利店(万象城店)" matches learned "楼下便利店").
    final branchPayment = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'r2',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '你已向楼下便利店(万象城店)付款18.00元',
        postTime: DateTime(2026, 12, 11, 14, 30),
      ),
    )!;
    final branchSuggested = store.suggest(
      branchPayment,
      ledger,
      await store.loadAll(),
    );
    expect(branchSuggested.matchedRule, isTrue);
    expect(branchSuggested.category, '餐饮');
    expect(branchSuggested.accountId, 'cc');

    // Learns automatically from user's historical ledger entries even without explicit rule.
    await ledger.addCategory('咖啡', income: false);
    await ledger.addEntry(
      Entry(
        id: 'hist-1',
        accountId: 'cc',
        cents: 2200,
        income: false,
        category: '咖啡',
        note: '瑞幸咖啡',
        date: DateTime(2026, 12, 10),
      ),
    );
    final historyPayment = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'r3',
        packageName: 'com.eg.android.AlipayGphone',
        title: '支付宝通知',
        text: '你已向瑞幸咖啡(科技园店)付款19.90元',
        postTime: DateTime(2026, 12, 11, 15, 0),
      ),
    )!;
    final historySuggested = store.suggest(
      historyPayment,
      ledger,
      await store.loadAll(),
    );
    expect(historySuggested.matchedRule, isTrue);
    expect(historySuggested.category, '咖啡');
    expect(historySuggested.accountId, 'cc');
  });

  test('matches WeChat 零钱 and bank card tail strictly or leaves null for manual selection', () async {
    SharedPreferences.setMockInitialValues({});
    final store = CaptureRuleStore();
    final ledger = await Ledger.load();
    await ledger.addAccount(Account(id: 'cash', name: '现金', openingCents: 1000));
    await ledger.addAccount(Account(id: 'cmb', name: '招行储蓄卡', lastFour: '7890', openingCents: 1000));

    final lingqianPayment = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'lq-1',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '微信支付：向便利店付款¥12.00（零钱）',
        postTime: DateTime(2026, 12, 20, 12, 0),
      ),
    )!;
    // No 微信 account yet -> must be null so user picks manually.
    expect(store.suggest(lingqianPayment, ledger, const {}).accountId, isNull);

    await ledger.addAccount(Account(id: 'wx', name: '微信钱包', openingCents: 1000));
    expect(store.suggest(lingqianPayment, ledger, const {}).accountId, 'wx');

    final cmbPayment = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'cmb-1',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '微信支付：向超市付款¥88.00（招商银行储蓄卡(7890)）',
        postTime: DateTime(2026, 12, 20, 12, 5),
      ),
    )!;
    expect(store.suggest(cmbPayment, ledger, const {}).accountId, 'cmb');

    final unknownCardPayment = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'icbc-1',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '微信支付：向超市付款¥55.00（工商银行信用卡(4321)）',
        postTime: DateTime(2026, 12, 20, 12, 10),
      ),
    )!;
    expect(store.suggest(unknownCardPayment, ledger, const {}).accountId, isNull);
  });

  test('separated keywords match rawText, explicit paymentMethod beats rule account, and category collisions are fixed', () async {
    SharedPreferences.setMockInitialValues({});
    final store = CaptureRuleStore();
    final ledger = await Ledger.load();
    await ledger.addAccount(Account(id: 'wx', name: '微信零钱', openingCents: 1000));
    await ledger.addAccount(Account(id: 'cmb', name: '招行信用卡', lastFour: '7890', openingCents: 1000));

    // Rule saved with separated keywords and default account = cmb
    await store.saveRule(
      const LearnedCaptureRule(
        merchant: '',
        keywords: '拿铁, 咖啡, 拼好饭',
        category: '餐饮',
        accountId: 'cmb',
        income: false,
      ),
    );
    final rules = await store.loadAll();

    // Paid with 微信零钱 -> must use wx (NOT override with rule's cmb!), yet match rule's 餐饮 via keyword 拿铁 in rawText
    final kwPayment = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'kw-1',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '微信支付：向上海某饮品公司付款¥19.90 拿铁（零钱）',
        postTime: DateTime(2026, 12, 25, 10, 0),
      ),
    )!;
    final kwSuggestion = store.suggest(kwPayment, ledger, rules);
    expect(kwSuggestion.matchedRule, isTrue);
    expect(kwSuggestion.category, '餐饮');
    expect(kwSuggestion.accountId, 'wx');

    // 美团单车 must classify as 交通 (before 美团 -> 餐饮)
    expect(
      PaymentNotificationParser.guessCategory(
        '美团单车',
        '美团单车骑行扣款1.50元',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '交通',
    );

    // 平面设计 must NOT falsely classify as 餐饮 from single-char '面'
    expect(
      PaymentNotificationParser.guessCategory(
        '平面设计工作室',
        '付款100元',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      isNot('餐饮'),
    );

    // Official WeChat Pay MCC codes and category labels
    expect(
      PaymentNotificationParser.guessCategory(
        '某店铺',
        '商户类别代码: 5814 快餐店',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '餐饮',
    );
    expect(
      PaymentNotificationParser.guessCategory(
        '某店铺',
        'MCC 7523',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '交通',
    );
    expect(
      PaymentNotificationParser.guessCategory(
        '某店铺',
        '行业编码: 8062',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '医疗',
    );
    expect(
      PaymentNotificationParser.guessCategory(
        '福奈特干洗店',
        '洗衣消费',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '购物',
    );
    // Official Alipay bill category labels & industry codes
    expect(
      PaymentNotificationParser.guessCategory(
        '某商户',
        '账单分类 餐饮美食',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '餐饮',
    );
    expect(
      PaymentNotificationParser.guessCategory(
        '某商户',
        '账单分类 文化休闲',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '娱乐',
    );
    expect(
      PaymentNotificationParser.guessCategory(
        '某商户',
        '账单分类 爱车养车',
        income: false,
        availableCategories: ledger.categoriesFor(false),
      ),
      '交通',
    );
  });

  test('AiScreenshotRecognizer extracts product and suggestedCategory and suggest() uses them', () async {
    SharedPreferences.setMockInitialValues({});
    final ledger = await Ledger.load();
    await ledger.addAccount(Account(id: 'wx', name: '微信零钱', openingCents: 1000));
    final parsed = AiScreenshotRecognizer.parseModelOutput(
      '{"items":[{"source":"wechat","amount":"28.50","income":false,"merchant":"山姆会员商店","product":"瑞士卷","category":"餐饮","payment_method":"零钱","date":"2026-12-25 14:20"}]}',
    );
    expect(parsed.length, 1);
    expect(parsed.first.merchant, '山姆会员商店 - 瑞士卷');
    expect(parsed.first.suggestedCategory, '餐饮');

    final suggestion = CaptureRuleStore().suggest(
      parsed.first,
      ledger,
      const {},
    );
    expect(suggestion.category, '餐饮');
    expect(suggestion.accountId, 'wx');
  });

  testWidgets('AutoCapturePage confirms pending capture into ledger and learns rule', (t) async {
    t.view.physicalSize = const Size(420, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final ledger = await Ledger.load();
    await ledger.addAccount(Account(id: 'wx', name: '微信零钱', openingCents: 10000));

    final bridge = _FakeAutoCaptureBridge(
      queue: [
        RawCapturedNotification(
          id: 'cap-1',
          packageName: 'com.tencent.mm',
          title: '微信支付',
          text: '你已向星巴克付款32.50元（零钱）',
          postTime: DateTime(2026, 12, 11, 15, 0),
        ),
      ],
    );

    await t.pumpWidget(
      MaterialApp(
        home: AutoCapturePage(ledger: ledger, bridge: bridge),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('待确认账单 (1)'), findsOneWidget);
    expect(find.text('星巴克'), findsOneWidget);
    expect(find.text('-¥ 32.50'), findsOneWidget);

    await t.ensureVisible(find.text('确认入账'));
    await t.pumpAndSettle();
    await t.tap(find.text('确认入账'));
    await t.pumpAndSettle();

    expect(ledger.entries.length, 1);
    expect(ledger.entries.first.cents, 3250);
    expect(ledger.entries.first.category, '餐饮');
    expect(ledger.balance('wx'), 6750);
    expect(find.text('待确认账单 (0)'), findsOneWidget);
    expect(find.text('分类记忆规则 (1)'), findsOneWidget);

    // Same merchant + amount + date is automatically detected as duplicate.
    final duplicate = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'cap-dup',
        packageName: 'com.tencent.mm',
        title: '微信支付',
        text: '你已向星巴克付款32.50元（零钱）',
        postTime: DateTime(2026, 12, 11, 15, 0),
      ),
    )!;
    expect(CaptureRuleStore.isDuplicateInLedger(duplicate, ledger), isTrue);
  });

  test('LocalOcrBillParser parses WeChat detail, red packet, and multi-row bill list', () {
    final wechatDetail = LocalOcrBillParser.parseLines([
      '全部账单',
      '星巴克咖啡',
      '-32.50',
      '当前状态',
      '支付成功',
      '支付时间',
      '2026-12-08 14:22:10',
      '支付方式',
      '零钱',
      '交易单号',
      '42000020261208123456',
    ], now: DateTime(2026, 12, 11));
    expect(wechatDetail.length, 1);
    expect(wechatDetail.first.source, CaptureSource.wechat);
    expect(wechatDetail.first.cents, 3250);
    expect(wechatDetail.first.income, isFalse);
    expect(wechatDetail.first.merchant, '星巴克咖啡');
    expect(wechatDetail.first.capturedAt, DateTime(2026, 12, 8, 14, 22, 10));

    final redPacket = LocalOcrBillParser.parseLines([
      '张三的红包',
      '恭喜发财，大吉大利',
      '8.88',
      '元',
      '已存入零钱，可直接消费',
    ], now: DateTime(2026, 12, 11, 20, 0));
    expect(redPacket.length, 1);
    expect(redPacket.first.cents, 888);
    expect(redPacket.first.income, isTrue);
    expect(redPacket.first.merchant, '张三红包');

    final multi = LocalOcrBillParser.parseLines([
      '2026年12月',
      '美团外卖',
      '-28.50',
      '12月8日 12:15',
      '滴滴出行',
      '-16.00',
      '12月8日 09:05',
      '收到转账',
      '+100.00',
      '12月7日 18:30',
    ], now: DateTime(2026, 12, 11));
    expect(multi.length, 3);
    expect(multi[0].cents, 2850);
    expect(multi[0].merchant, '美团外卖');
    expect(multi[1].cents, 1600);
    expect(multi[2].income, isTrue);
    expect(multi[2].cents, 10000);

    // Same-row merged 2-column WeChat OCR lines + OCR misreading '-' as '一'.
    final mergedWechat = LocalOcrBillParser.parseLines([
      '21:53 5G 80%',
      '全部账单',
      '扫二维码付款-给楼下早餐店',
      '一12.50',
      '当前状态 支付成功',
      '支付时间 2026年12月08日 08:15:00',
      '支付方式 零钱',
    ], now: DateTime(2026, 12, 11));
    expect(mergedWechat.length, 1);
    expect(mergedWechat.first.merchant, '楼下早餐店');
    expect(mergedWechat.first.cents, 1250);
    expect(mergedWechat.first.income, isFalse);
    expect(mergedWechat.first.capturedAt, DateTime(2026, 12, 8, 8, 15, 0));
  });

  test('LocalOcrBillParser parses 4 real WeChat & Alipay bill screenshots accurately', () {
    final wechatMixue = LocalOcrBillParser.parseLines([
      '蜜雪冰城',
      '交易详情',
      '-8.80',
      '蜜雪冰城',
      '当前状态',
      '支付成功',
      '支付时间',
      '2026年12月25日 14:22:28',
      '商品',
      '蜜雪冰城946283店',
      '商户全称',
      '蜜雪冰城股份有限公司',
      '收单机构',
      '上海富友支付服务股份有限公司',
      '支付方式',
      '工商银行储蓄卡(0990)',
      '交易单号',
      '4500000401202612256839588812',
    ], now: DateTime(2026, 12, 25));
    expect(wechatMixue.length, 1);
    expect(wechatMixue.first.source, CaptureSource.wechat);
    expect(wechatMixue.first.cents, 880);
    expect(wechatMixue.first.merchant, '蜜雪冰城股份有限公司 - 蜜雪冰城946283店');
    expect(wechatMixue.first.paymentMethod, '工商银行储蓄卡(0990)');
    expect(wechatMixue.first.capturedAt, DateTime(2026, 12, 25, 14, 22, 28));

    final wechatVending = LocalOcrBillParser.parseLines([
      '全部账单',
      '先购后付',
      '-14.80',
      '当前状态',
      '支付成功',
      '支付时间',
      '2026年12月24日 15:37:29',
      '商品',
      '先购后付',
      '商户全称',
      '内蒙古数科数字营销有限公司',
      '收单机构',
      '财付通支付科技有限公司',
      '支付方式',
      '零钱',
    ], now: DateTime(2026, 12, 25));
    expect(wechatVending.length, 1);
    expect(wechatVending.first.source, CaptureSource.wechat);
    expect(wechatVending.first.cents, 1480);
    expect(wechatVending.first.merchant, '内蒙古数科数字营销有限公司 - 先购后付');
    expect(wechatVending.first.paymentMethod, '零钱');

    final alipayCloud = LocalOcrBillParser.parseLines([
      '账单详情',
      '阿里云',
      '-1.75',
      '交易成功',
      '支付时间',
      '2026-12-19 17:52:50',
      '付款方式',
      '工商银行储蓄卡(0990) >',
      '商品说明',
      '阿里云服务购买',
      '收款方全称',
      '阿里云计算有限公司',
      '账单分类',
      '日用百货 >',
    ], now: DateTime(2026, 12, 25));
    expect(alipayCloud.length, 1);
    expect(alipayCloud.first.source, CaptureSource.alipay);
    expect(alipayCloud.first.cents, 175);
    expect(alipayCloud.first.merchant, '阿里云计算有限公司 - 阿里云服务购买');
    expect(alipayCloud.first.paymentMethod, '工商银行储蓄卡(0990)');
    expect(alipayCloud.first.suggestedCategory, '日用百货');

    final alipayBath = LocalOcrBillParser.parseLines([
      '账单详情',
      '重庆汇贤优策科技有限公司',
      '-0.20',
      '交易成功',
      '支付时间',
      '2026-12-25 15:39:34',
      '付款方式',
      '工商银行储蓄卡(0990) >',
      '商品说明',
      '洗浴服务-奉贤7号楼1单元6层605号',
      '收款方全称',
      '重庆汇贤优策科技有限公司',
      '账单分类',
      '生活服务 >',
    ], now: DateTime(2026, 12, 25));
    expect(alipayBath.length, 1);
    expect(alipayBath.first.source, CaptureSource.alipay);
    expect(alipayBath.first.cents, 20);
    expect(alipayBath.first.merchant, '重庆汇贤优策科技有限公司 - 洗浴服务-奉贤7号楼1单元6层605号');
    expect(alipayBath.first.paymentMethod, '工商银行储蓄卡(0990)');
    expect(alipayBath.first.suggestedCategory, '生活服务');

    // End-to-end: synthesized strings from Android PaymentAccessibilityService.kt
    // (with spaces around "-", digits like "946283", and length > 24)
    final synthWechat = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'synth-1',
        packageName: CaptureSource.wechat.packageName,
        title: '微信支付',
        text: '微信支付：向蜜雪冰城股份有限公司 - 蜜雪冰城946283店付款¥8.80（工商银行储蓄卡(0990)）',
        postTime: DateTime(2026, 12, 25, 14, 22),
      ),
    )!;
    expect(synthWechat.merchant, '蜜雪冰城股份有限公司 - 蜜雪冰城946283店');
    expect(synthWechat.cents, 880);
    expect(synthWechat.paymentMethod, '工商银行储蓄卡(0990)');

    final synthAlipay = PaymentNotificationParser.parse(
      RawCapturedNotification(
        id: 'synth-2',
        packageName: CaptureSource.alipay.packageName,
        title: '支付宝通知',
        text: '支付宝：向重庆汇贤优策科技有限公司 - 洗浴服务-奉贤7号楼1单元6层605号付款¥0.20（工商银行储蓄卡(0990)）',
        postTime: DateTime(2026, 12, 25, 15, 39),
      ),
    )!;
    expect(synthAlipay.merchant, '重庆汇贤优策科技有限公司 - 洗浴服务-奉贤7号楼1单元6层605号');
    expect(synthAlipay.cents, 20);
    expect(synthAlipay.paymentMethod, '工商银行储蓄卡(0990)');
  });

  test('preferredScreenshotEngine and AiScreenshotRecognizer parse JSON output', () {
    expect(preferredScreenshotEngine(null), ScreenshotEngine.localOcr);
    expect(preferredScreenshotEngine('ai'), ScreenshotEngine.ai);

    final parsed = AiScreenshotRecognizer.parseModelOutput('''
```json
{"items":[
  {"source":"wechat","amount":"32.50","income":false,"merchant":"星巴克","payment_method":"零钱","date":"2026-12-08 14:22"},
  {"source":"alipay","amount":"100.00","income":true,"merchant":"张三","payment_method":"余额","date":"2026-12-09 09:00"}
]}
```
''', now: DateTime(2026, 12, 11));
    expect(parsed.length, 2);
    expect(parsed[0].source, CaptureSource.wechat);
    expect(parsed[0].cents, 3250);
    expect(parsed[0].merchant, '星巴克');
    expect(parsed[0].capturedAt, DateTime(2026, 12, 8, 14, 22));
    expect(parsed[1].source, CaptureSource.alipay);
    expect(parsed[1].income, isTrue);
    expect(parsed[1].cents, 10000);
  });
}
