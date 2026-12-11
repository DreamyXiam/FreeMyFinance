import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ledger.dart';

enum CaptureSource { wechat, alipay }

extension CaptureSourceMeta on CaptureSource {
  String get label => switch (this) {
    CaptureSource.wechat => '微信',
    CaptureSource.alipay => '支付宝',
  };

  String get packageName => switch (this) {
    CaptureSource.wechat => 'com.tencent.mm',
    CaptureSource.alipay => 'com.eg.android.AlipayGphone',
  };
}

class RawCapturedNotification {
  final String id;
  final String packageName;
  final String title;
  final String text;
  final DateTime postTime;

  const RawCapturedNotification({
    required this.id,
    required this.packageName,
    required this.title,
    required this.text,
    required this.postTime,
  });

  factory RawCapturedNotification.fromMap(Map<dynamic, dynamic> map) =>
      RawCapturedNotification(
        id: (map['id'] as String? ?? '').trim(),
        packageName: (map['packageName'] as String? ?? '').trim(),
        title: (map['title'] as String? ?? '').trim(),
        text: (map['text'] as String? ?? '').trim(),
        postTime: DateTime.fromMillisecondsSinceEpoch(
          (map['postTime'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
      );
}

class ParsedPayment {
  final String id;
  final CaptureSource source;
  final int cents;
  final bool income;
  final String merchant;
  final String paymentMethod;
  final String rawTitle;
  final String rawText;
  final DateTime capturedAt;

  const ParsedPayment({
    required this.id,
    required this.source,
    required this.cents,
    required this.income,
    required this.merchant,
    required this.paymentMethod,
    required this.rawTitle,
    required this.rawText,
    required this.capturedAt,
  });
}

class LearnedCaptureRule {
  final String merchant;
  final String category;
  final String accountId;
  final bool income;

  const LearnedCaptureRule({
    required this.merchant,
    required this.category,
    required this.accountId,
    required this.income,
  });

  Map<String, dynamic> toJson() => {
    'merchant': merchant,
    'category': category,
    'accountId': accountId,
    'income': income,
  };

  factory LearnedCaptureRule.fromJson(Map<String, dynamic> json) =>
      LearnedCaptureRule(
        merchant: json['merchant'] as String? ?? '',
        category: json['category'] as String? ?? '',
        accountId: json['accountId'] as String? ?? '',
        income: json['income'] as bool? ?? false,
      );
}

class SuggestedCapture {
  final ParsedPayment payment;
  final String category;
  final String? accountId;
  final bool matchedRule;

  const SuggestedCapture({
    required this.payment,
    required this.category,
    required this.accountId,
    required this.matchedRule,
  });
}

class PaymentNotificationParser {
  static const _ignoreKeywords = [
    '领红包',
    '优惠券',
    '立减金',
    '签到',
    '蚂蚁森林',
    '庄园',
    '抽奖',
    '邀请好友',
    '广告',
  ];

  static const _paymentKeywords = [
    '支付',
    '付款',
    '消费',
    '收款',
    '扣款',
    '到账',
    '支出',
    '收入',
    '转账',
    '退款',
    '花呗',
    '余额宝',
    '零钱',
  ];

  static const _wechatMarkers = [
    '微信支付',
    '微信收款',
    '收款助手',
    '服务通知',
    '支付凭证',
    '零钱',
    '收款到账',
  ];

  static final _amountPatterns = [
    RegExp(r'(?:¥|￥|RMB|CNY)\s*(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)', caseSensitive: false),
    RegExp(r'(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)\s*元'),
    RegExp(
      r'(?:金额|付款|支付|消费|收款|扣款|支出|收入|到账|退款|转账)[^\d]{0,6}(\d{1,9}(?:,\d{3})*(?:\.\d{1,2})?)',
    ),
  ];

  static final _merchantPatterns = [
    RegExp(r'(?:向|给)([^，,。:：\s\d¥￥]{1,24}?)(?:付款|支付|转账)'),
    RegExp(r'(?:商户|商家|收款方|交易对象|对方)[：:]\s*([^\n，,。]{1,28})'),
    RegExp(r'(?:在|于)([^，,。:：\s\d¥￥]{1,24}?)(?:消费|支付|付款)'),
  ];

  static final _bankCardPattern = RegExp(
    r'(?:通过|使用|由|从)?([^\s，,。()（）通过由从]{2,12}(?:信用卡|储蓄卡|借记卡|银行卡)(?:[（(]\d{4}[）)])?)',
  );

  static ParsedPayment? parse(RawCapturedNotification raw) {
    final source = switch (raw.packageName) {
      'com.tencent.mm' => CaptureSource.wechat,
      'com.eg.android.AlipayGphone' => CaptureSource.alipay,
      _ => null,
    };
    if (source == null) return null;

    final combined = '${raw.title} ${raw.text}'.trim();
    if (combined.isEmpty) return null;
    if (_ignoreKeywords.any(combined.contains)) return null;
    if (!_paymentKeywords.any(combined.contains)) return null;
    if (source == CaptureSource.wechat &&
        !_wechatMarkers.any(combined.contains)) {
      return null;
    }

    final cents = _extractCents(combined);
    if (cents == null || cents <= 0) return null;

    final income = _detectIncome(combined);
    final merchant = _extractMerchant(combined, source);
    final paymentMethod = _extractPaymentMethod(combined, source);

    return ParsedPayment(
      id: raw.id.isEmpty ? raw.postTime.microsecondsSinceEpoch.toString() : raw.id,
      source: source,
      cents: cents,
      income: income,
      merchant: merchant,
      paymentMethod: paymentMethod,
      rawTitle: raw.title,
      rawText: raw.text,
      capturedAt: raw.postTime,
    );
  }

  static int? _extractCents(String text) {
    for (final pattern in _amountPatterns) {
      final match = pattern.firstMatch(text);
      if (match == null) continue;
      final normalized = match.group(1)!.replaceAll(',', '');
      final parts = normalized.split('.');
      final whole = int.tryParse(parts[0]);
      if (whole == null) continue;
      final fraction = parts.length > 1
          ? int.tryParse(parts[1].padRight(2, '0'))
          : 0;
      if (fraction == null) continue;
      final cents = whole * 100 + fraction;
      if (cents > 0) return cents;
    }
    return null;
  }

  static bool _detectIncome(String text) {
    // Strip "收款方"/"收款人" so expense notifications naming a payee aren't misread as income.
    final cleaned = text.replaceAll(RegExp(r'收款[方人]'), '');
    const incomeMarkers = ['退款', '收款', '到账', '收入', '转入', '收到'];
    const expenseMarkers = ['付款', '消费', '扣款', '支出', '转出', '支付给', '已支付', '花呗'];
    final hasIncome = incomeMarkers.any(cleaned.contains);
    final hasExpense = expenseMarkers.any(cleaned.contains);
    if (hasIncome && !hasExpense) return true;
    if (hasIncome && cleaned.contains('退款')) return true;
    return false;
  }

  static String _extractMerchant(String text, CaptureSource source) {
    for (final pattern in _merchantPatterns) {
      final match = pattern.firstMatch(text);
      final candidate = match?.group(1)?.trim() ?? '';
      if (candidate.isNotEmpty) return candidate;
    }
    return source == CaptureSource.wechat ? '微信支付' : '支付宝';
  }

  static String _extractPaymentMethod(String text, CaptureSource source) {
    final bankMatch = _bankCardPattern.firstMatch(text);
    if (bankMatch != null) return bankMatch.group(1)!.trim();
    for (final keyword in const ['花呗', '余额宝', '零钱通', '零钱']) {
      if (text.contains(keyword)) return keyword;
    }
    return source.label;
  }

  static String guessCategory(
    String merchant,
    String rawText, {
    required bool income,
    required List<String> availableCategories,
  }) {
    final fallback = availableCategories.isNotEmpty
        ? availableCategories.last
        : (income ? '其他收入' : '其他支出');
    if (income) {
      if (availableCategories.contains('转入') &&
          ('$merchant $rawText').contains('转账')) {
        return '转入';
      }
      return availableCategories.contains('其他收入') ? '其他收入' : fallback;
    }
    final text = '$merchant $rawText'.toLowerCase();
    const keywordMap = <String, List<String>>{
      '餐饮': [
        '美团',
        '饿了么',
        '星巴克',
        '瑞幸',
        '麦当劳',
        '肯德基',
        '霸王茶姬',
        '喜茶',
        '蜜雪',
        '餐',
        '饭',
        '面',
        '咖啡',
        '奶茶',
        '烧烤',
        '火锅',
      ],
      '交通': ['滴滴', '高德', '地铁', '公交', '12306', '铁路', '打车', '停车', '加油', '充电', '高速'],
      '购物': ['淘宝', '天猫', '京东', '拼多多', '超市', '便利店', '7-11', '罗森', '全家', '山姆', '盒马'],
      '住房': ['房租', '物业', '水费', '电费', '燃气', '宽带'],
      '医疗': ['医院', '药房', '药店', '诊所', '体检'],
      '娱乐': ['电影', '影院', 'steam', '游戏', '会员', '音乐', '视频', 'ktv'],
    };
    for (final entry in keywordMap.entries) {
      if (availableCategories.contains(entry.key) &&
          entry.value.any(text.contains)) {
        return entry.key;
      }
    }
    return availableCategories.contains('其他支出') ? '其他支出' : fallback;
  }
}

class CaptureRuleStore {
  static const _prefsKey = 'auto_capture_rules_v1';

  Future<Map<String, LearnedCaptureRule>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return {};
      final result = <String, LearnedCaptureRule>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map<String, dynamic>) {
          final rule = LearnedCaptureRule.fromJson(
            entry.value as Map<String, dynamic>,
          );
          if (rule.merchant.isNotEmpty && rule.category.isNotEmpty) {
            result[entry.key] = rule;
          }
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveRule(LearnedCaptureRule rule) async {
    final key = _normalizeKey(rule.merchant);
    if (key.isEmpty || key == '微信支付' || key == '支付宝') return;
    final all = await loadAll();
    all[key] = rule;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
    );
  }

  Future<void> deleteRule(String merchant) async {
    final key = _normalizeKey(merchant);
    final all = await loadAll();
    if (all.remove(key) == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
    );
  }

  static String _normalizeKey(String merchant) =>
      merchant.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

  SuggestedCapture suggest(
    ParsedPayment payment,
    Ledger ledger,
    Map<String, LearnedCaptureRule> rules,
  ) {
    final key = _normalizeKey(payment.merchant);
    final learned = rules[key];
    final categories = ledger.categoriesFor(payment.income);

    String? matchedAccountId;
    if (learned != null &&
        ledger.accounts.any((a) => a.id == learned.accountId)) {
      matchedAccountId = learned.accountId;
    } else {
      matchedAccountId = _matchAccount(payment, ledger.accounts);
    }

    if (learned != null && learned.income == payment.income) {
      return SuggestedCapture(
        payment: payment,
        category: learned.category,
        accountId: matchedAccountId,
        matchedRule: true,
      );
    }

    final category = PaymentNotificationParser.guessCategory(
      payment.merchant,
      payment.rawText,
      income: payment.income,
      availableCategories: categories,
    );
    return SuggestedCapture(
      payment: payment,
      category: category,
      accountId: matchedAccountId,
      matchedRule: false,
    );
  }

  static String? _matchAccount(ParsedPayment payment, List<Account> accounts) {
    if (accounts.isEmpty) return null;
    final method = payment.paymentMethod.toLowerCase();
    final source = payment.source.label.toLowerCase();
    for (final a in accounts) {
      final name = a.name.toLowerCase();
      if (method.isNotEmpty && (name.contains(method) || method.contains(name))) {
        return a.id;
      }
    }
    for (final a in accounts) {
      if (a.name.toLowerCase().contains(source)) return a.id;
    }
    final cny = accounts.where((a) => a.currency == 'CNY');
    return cny.isNotEmpty ? cny.first.id : accounts.first.id;
  }
}

class AutoCaptureBridge {
  static const channel = MethodChannel(
    'org.freemyfinance.free_my_finance/auto_capture',
  );

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> isPermissionGranted() async {
    if (!isSupported) return false;
    try {
      return await channel.invokeMethod<bool>('isPermissionGranted') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openNotificationListenerSettings() async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('openNotificationListenerSettings');
  }

  Future<void> openBatteryOptimizationSettings() async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('openBatteryOptimizationSettings');
  }

  Future<bool> isEnabled() async {
    if (!isSupported) return false;
    try {
      return await channel.invokeMethod<bool>('isEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('setEnabled', {'enabled': enabled});
  }

  Future<List<RawCapturedNotification>> getPendingRaw() async {
    if (!isSupported) return const [];
    try {
      final rawList =
          await channel.invokeListMethod<Map<dynamic, dynamic>>(
            'getPendingCaptures',
          ) ??
          const [];
      return [
        for (final item in rawList) RawCapturedNotification.fromMap(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<List<ParsedPayment>> getPendingPayments() async {
    final raw = await getPendingRaw();
    final parsed = <ParsedPayment>[];
    for (final item in raw) {
      final payment = PaymentNotificationParser.parse(item);
      if (payment != null) {
        parsed.add(payment);
      } else if (item.id.isNotEmpty) {
        // Drop unparseable noise from the native queue automatically.
        await removePending(item.id);
      }
    }
    return parsed;
  }

  Future<void> removePending(String id) async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('removePendingCapture', {'id': id});
  }

  Future<void> clearPending() async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('clearPendingCaptures');
  }
}
