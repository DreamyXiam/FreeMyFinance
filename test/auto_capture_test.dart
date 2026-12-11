import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:free_my_finance/auto_capture.dart';
import 'package:free_my_finance/auto_capture_page.dart';
import 'package:free_my_finance/ledger.dart';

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
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> setEnabled(bool value) async => enabled = value;

  @override
  Future<List<RawCapturedNotification>> getPendingRaw() async =>
      List.unmodifiable(queue);

  @override
  Future<void> removePending(String id) async =>
      queue.removeWhere((item) => item.id == id);

  @override
  Future<void> clearPending() async => queue.clear();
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
        text: '通过招商银行信用卡(1234)向美团外卖付款28.50元，收款方：美团外卖',
        postTime: DateTime(2026, 12, 11, 12, 15),
      ),
    );
    expect(alipay, isNotNull);
    expect(alipay!.source, CaptureSource.alipay);
    expect(alipay.cents, 2850);
    expect(alipay.income, isFalse);
    expect(alipay.merchant, '美团外卖');
    expect(alipay.paymentMethod, '招商银行信用卡(1234)');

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
  });

  testWidgets('AutoCapturePage confirms pending capture into ledger and learns rule', (t) async {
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

    await t.tap(find.text('确认入账'));
    await t.pumpAndSettle();

    expect(ledger.entries.length, 1);
    expect(ledger.entries.first.cents, 3250);
    expect(ledger.entries.first.category, '餐饮');
    expect(ledger.balance('wx'), 6750);
    expect(find.text('待确认账单 (0)'), findsOneWidget);
    expect(find.text('已学习的商户规则 (1)'), findsOneWidget);
  });
}
