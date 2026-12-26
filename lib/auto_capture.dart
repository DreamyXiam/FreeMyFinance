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
  final String? suggestedCategory;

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
    this.suggestedCategory,
  });
}

class LearnedCaptureRule {
  final String merchant;
  final String keywords;
  final String category;
  final String accountId;
  final bool income;

  const LearnedCaptureRule({
    this.merchant = '',
    this.keywords = '',
    required this.category,
    required this.accountId,
    required this.income,
  });

  List<String> get keywordList => keywords
      .split(RegExp(r'[,，;；、\s]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  String get displayTitle => merchant.trim().isNotEmpty
      ? merchant.trim()
      : keywordList.join(' / ');

  String get storageKey {
    final dir = income ? 'inc' : 'exp';
    final m = CaptureRuleStore.normalizeMerchantKey(merchant);
    if (m.isNotEmpty) return '$dir:$m';
    final kws = keywordList.map((e) => e.toLowerCase()).toList()..sort();
    return kws.isNotEmpty ? '$dir:kw:${kws.join('|')}' : '';
  }

  Map<String, dynamic> toJson() => {
    'merchant': merchant,
    'keywords': keywords,
    'category': category,
    'accountId': accountId,
    'income': income,
  };

  factory LearnedCaptureRule.fromJson(Map<String, dynamic> json) =>
      LearnedCaptureRule(
        merchant: json['merchant'] as String? ?? '',
        keywords: json['keywords'] as String? ?? '',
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
    '收钱',
    '扣款',
    '到账',
    '支出',
    '收入',
    '转账',
    '红包',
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
    RegExp(r'(?:向|给)([^，,。:：¥￥]{1,80}?)(?:付款|支付|转账)'),
    RegExp(r'收到([^，,。:：¥￥]{1,80}?)的(?:收款|转账|红包)'),
    RegExp(r'(?:商户|商家|收款方|交易对象|对方)[：:]\s*([^\n，,。]{1,80})'),
    RegExp(r'(?:在|于)([^，,。:：¥￥]{1,80}?)(?:消费|支付|付款)'),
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
    final billDate = _extractDate(combined, raw.postTime);

    return ParsedPayment(
      id: raw.id.isEmpty ? raw.postTime.microsecondsSinceEpoch.toString() : raw.id,
      source: source,
      cents: cents,
      income: income,
      merchant: merchant,
      paymentMethod: paymentMethod,
      rawTitle: raw.title,
      rawText: raw.text,
      capturedAt: billDate,
    );
  }

  static DateTime _extractDate(String text, DateTime fallback) {
    final full = RegExp(
      r'(20\d{2})[-/年](\d{1,2})[-/月](\d{1,2})日?(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?',
    ).firstMatch(text);
    if (full != null) {
      final y = int.parse(full.group(1)!);
      final m = int.parse(full.group(2)!);
      final d = int.parse(full.group(3)!);
      final h = full.group(4) == null ? 12 : int.parse(full.group(4)!);
      final min = full.group(5) == null ? 0 : int.parse(full.group(5)!);
      final sec = full.group(6) == null ? 0 : int.parse(full.group(6)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31 && h <= 23 && min <= 59) {
        return DateTime(y, m, d, h, min, sec);
      }
    }
    return fallback;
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
    final text = '$merchant $rawText'.toLowerCase();

    // 1. Direct match against user's own category names (longest first, excluding generic "其他*").
    final customSorted = availableCategories
        .where((c) => c.length >= 2 && !c.startsWith('其他') && !c.startsWith('未分类'))
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final cat in customSorted) {
      if (text.contains(cat.toLowerCase())) return cat;
    }

    if (income) {
      const incomeMap = <String, List<String>>{
        '工资': ['工资', '薪资', '发薪', '薪酬', '代发'],
        '奖金': ['奖金', '绩效', '年终', '报销', '补贴', '津贴', '红包'],
        '转入': ['转账', '收钱', '收款', '退款', '退还', '零钱通', '余额宝'],
      };
      for (final entry in incomeMap.entries) {
        if (availableCategories.contains(entry.key) &&
            entry.value.any(text.contains)) {
          return entry.key;
        }
      }
      return availableCategories.contains('其他收入') ? '其他收入' : fallback;
    }

    // 2. Official WeChat Pay MCC (商户行业编码) exact label match when present.
    const wechatMccMap = <String, String>{
      // 餐饮
      '5811': '餐饮', '5812': '餐饮', '5813': '餐饮', '5814': '餐饮',
      '5422': '餐饮', '5441': '餐饮', '5451': '餐饮', '5462': '餐饮',
      '5499': '餐饮', '5715': '餐饮', '5921': '餐饮',
      // 交通
      '4011': '交通', '4111': '交通', '4112': '交通', '4121': '交通',
      '4131': '交通', '4411': '交通', '4511': '交通', '4582': '交通',
      '4784': '交通', '5541': '交通', '5542': '交通', '7512': '交通',
      '7513': '交通', '7519': '交通', '7523': '交通', '7531': '交通',
      '7534': '交通', '7535': '交通', '7538': '交通', '7542': '交通',
      '7549': '交通', '5511': '交通', '5521': '交通', '5531': '交通',
      '5532': '交通', '5533': '交通', '5571': '交通', '5940': '交通',
      // 购物
      '5200': '购物', '5309': '购物', '5310': '购物', '5311': '购物',
      '5331': '购物', '5411': '购物', '5611': '购物', '5621': '购物',
      '5631': '购物', '5641': '购物', '5651': '购物', '5655': '购物',
      '5661': '购物', '5681': '购物', '5691': '购物', '5697': '购物',
      '5698': '购物', '5699': '购物', '5712': '购物', '5713': '购物',
      '5714': '购物', '5719': '购物', '5722': '购物', '5732': '购物',
      '5733': '购物', '5734': '购物', '5735': '购物', '5931': '购物',
      '5932': '购物', '5941': '购物', '5942': '购物', '5943': '购物',
      '5944': '购物', '5945': '购物', '5946': '购物', '5947': '购物',
      '5948': '购物', '5949': '购物', '5950': '购物', '5970': '购物',
      '5977': '购物', '5992': '购物', '5993': '购物', '5994': '购物',
      '5995': '购物', '5997': '购物', '5999': '购物', '5094': '购物',
      '5044': '购物', '5045': '购物', '5131': '购物', '5192': '购物',
      '5231': '购物', '5251': '购物', '5261': '购物',
      // 住房 / 公共事业 / 通讯
      '4900': '住房', '4812': '住房', '4814': '住房', '4815': '住房',
      '4816': '住房', '4899': '住房', '7217': '住房', '7295': '住房',
      '7342': '住房', '7349': '住房', '7622': '住房', '7623': '住房',
      '7629': '住房', '7641': '住房', '7699': '住房',
      // 医疗
      '4119': '医疗', '5047': '医疗', '5912': '医疗', '5975': '医疗',
      '5976': '医疗', '7280': '医疗', '8011': '医疗', '8021': '医疗',
      '8031': '医疗', '8041': '医疗', '8042': '医疗', '8043': '医疗',
      '8049': '医疗', '8050': '医疗', '8062': '医疗', '8071': '医疗',
      '8099': '医疗',
      // 娱乐 / 酒店 / 旅游
      '4722': '娱乐', '4733': '娱乐', '7011': '娱乐', '7012': '娱乐',
      '7032': '娱乐', '7033': '娱乐', '7829': '娱乐', '7832': '娱乐',
      '7841': '娱乐', '7911': '娱乐', '7922': '娱乐', '7932': '娱乐',
      '7933': '娱乐', '7941': '娱乐', '7991': '娱乐', '7992': '娱乐',
      '7993': '娱乐', '7994': '娱乐', '7996': '娱乐', '7997': '娱乐',
      '7998': '娱乐', '7297': '娱乐', '7298': '娱乐',
      // 教育
      '8211': '教育', '8220': '教育', '8241': '教育', '8244': '教育',
      '8249': '教育', '8299': '教育', '8351': '教育',
    };
    final mccMatch = RegExp(
      r'(?:mcc|商户类别(?:代码)?|行业编码|类目代码)[\s:：#]*(\d{4})',
      caseSensitive: false,
    ).firstMatch(text);
    if (mccMatch != null) {
      final mapped = wechatMccMap[mccMatch.group(1)];
      if (mapped != null && availableCategories.contains(mapped)) {
        return mapped;
      }
    }

    // 2b. Official Alipay bill category labels (visible on Alipay bill detail pages) & industry codes.
    const alipayCategoryMap = <String, String>{
      '餐饮美食': '餐饮',
      '交通出行': '交通',
      '爱车养车': '交通',
      '日用百货': '购物',
      '服饰装扮': '购物',
      '数码电器': '购物',
      '家居家装': '购物',
      '美容美发': '购物',
      '母婴亲子': '购物',
      '宠物': '购物',
      '住房物业': '住房',
      '充值缴费': '住房',
      '医疗健康': '医疗',
      '文化休闲': '娱乐',
      '运动户外': '娱乐',
      '酒店旅游': '娱乐',
      '教育培训': '教育',
      // Alipay industry codes
      'a0001': '餐饮',
      'a0002': '购物',
      'a0006': '交通',
      'a0008': '教育',
      'xs1001': '教育',
      'xs1002': '医疗',
      'xs1006': '交通',
    };
    for (final entry in alipayCategoryMap.entries) {
      if (text.contains(entry.key) &&
          availableCategories.contains(entry.value)) {
        return entry.value;
      }
    }

    // 3. Expanded built-in Chinese merchant & scenario dictionary (enriched with WeChat Pay MCC labels).
    // Check specific categories (e.g. 交通 with 美团单车) BEFORE broader ones (e.g. 餐饮 with 美团).
    const drinkKeywords = [
      '星巴克', '瑞幸', '库迪', 'luckin', '古茗', '茶百道', '一点点', '沪上阿姨',
      '奈雪', '霸王茶姬', '喜茶', '蜜雪', '茶颜', '咖啡', '奶茶', '果茶', '饮品', '冷饮店',
    ];
    for (final cat in const ['奶茶咖啡', '咖啡奶茶', '咖啡', '饮品', '茶饮']) {
      if (availableCategories.contains(cat) &&
          drinkKeywords.any(text.contains)) {
        return cat;
      }
    }

    const keywordMap = <String, List<String>>{
      '交通': [
        '滴滴', '高德打车', '高德', '曹操', 't3出行', '享道', '哈啰', '青桔', '美团单车',
        '单车', '自行车', '地铁', '公交', '通勤', '乘车码', '一卡通', '羊城通', '岭南通', '交通卡',
        '12306', '铁路', '高铁', '火车', '公路客运', '航旅', '航空', '机场', '机票', '轮渡',
        '携程', '去哪儿', '飞猪', '同程', '打车', '出租车', '网约车', '停车', '泊车', 'etc',
        '高速', '路桥', '通行费', '过路费', '中石化', '中石油', '壳牌', '加油', '充电',
        '特来电', '星星充电', '蔚来', '小鹏', '特斯拉', '洗车', '汽车服务', '轮胎', '汽修',
      ],
      '餐饮': [
        '美团外卖', '饿了么', '美团', '星巴克', '瑞幸', '库迪', 'luckin', '古茗', '茶百道',
        '一点点', '沪上阿姨', '奈雪', '霸王茶姬', '喜茶', '蜜雪', '茶颜', '麦当劳', '肯德基',
        'kfc', '汉堡王', '塔斯汀', '华莱士', '必胜客', '海底捞', '萨莉亚', '杨国福', '张亮',
        '沙县', '拉面', '牛肉面', '米线', '螺蛳粉', '麻辣烫', '包子', '早餐', '午餐', '晚餐',
        '食堂', '餐厅', '餐馆', '就餐', '饭店', '酒楼', '烧烤', '烤肉', '烤鱼', '火锅',
        '日料', '寿司', '炸鸡', '披萨', '甜品', '蛋糕', '糕点', '面包', '烘焙', '乳制品',
        '咖啡', '奶茶', '果茶', '冷饮', '饮品', '糖果', '坚果', '水果', '生鲜', '肉类',
        '菜市场', '买菜', '叮咚', '朴朴', '小象超市', '外卖', '快餐', '酒吧', '酒馆', '宴会',
      ],
      '购物': [
        '淘宝', '天猫', '京东', '拼多多', '抖音商城', '小红书', '得物', '唯品会', '亚马逊',
        '小米', 'apple', '苹果', '华为', '名创优品', '屈臣氏', '无印良品', '优衣库',
        '迪卡侬', '宜家', '山姆', '盒马', '永辉', '沃尔玛', '大润发', '华润万家', '胖东来',
        '便利店', '杂货店', '免税店', '折扣店', '7-11', '罗森', '全家', '美宜佳', '超市',
        '超级市场', '百货', '商城', '旗舰店', '专卖店', '服装', '成衣', '鞋店', '箱包',
        '皮具', '珠宝', '钟表', '化妆品', '花店', '书店', '文具', '办公用品', '玩具',
        '宠物商店', '五金', '家居', '家具', '家电', '电器', '电子设备', '眼镜店', '干洗', '洗衣',
        '理发', '美容', '复印', '快递', '邮政',
      ],
      '住房': [
        '房租', '租金', '自如', '贝壳', '链家', '物业', '家政', '清洁服务', '水费', '自来水',
        '电费', '电力', '电网', '燃气', '煤气', '天然气', '供暖', '暖气', '公共事业',
        '宽带', '话费', '电信', '中国移动', '中国联通', '中国电信', '有线电视', '维修',
      ],
      '医疗': [
        '医院', '公立医院', '私人医院', '诊所', '口腔', '牙科', '眼科', '正骨', '体检',
        '药房', '药店', '大药房', '叮当快药', '老百姓', '益丰', '一心堂', '海王星辰',
        '医保', '挂号', '医疗', '救护车', '护理', '助听器',
      ],
      '娱乐': [
        '电影', '影院', '猫眼', '淘票票', '大麦', '演出', '戏剧', '门票', '景点', '展览',
        '游乐园', '水族馆', '海洋馆', '旅行社', '酒店', '旅馆', '民宿', '度假村', '露营',
        'steam', '腾讯视频', '爱奇艺', '优酷', '哔哩哔哩', 'b站', '网易云', 'qq音乐',
        'spotify', 'ktv', '歌舞厅', '剧本杀', '密室', '网吧', '电子游戏', '健身', '游泳',
        '台球', '保龄球', '高尔夫', '按摩', 'spa', '体育', '游戏', '会员',
      ],
      '教育': [
        '学校', '中学', '小学', '高校', '大学', '学院', '成人教育', '培训', '保育', '学费',
        '教育', '课程',
      ],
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
          if ((rule.merchant.isNotEmpty || rule.keywordList.isNotEmpty) &&
              rule.category.isNotEmpty) {
            result[entry.key] = rule;
          }
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveRule(
    LearnedCaptureRule rule, {
    bool allowGeneric = false,
  }) async {
    final key = rule.storageKey;
    if (key.isEmpty) return;
    final normMerchant = normalizeMerchantKey(rule.merchant);
    if (!allowGeneric &&
        rule.keywordList.isEmpty &&
        (normMerchant == '微信支付' || normMerchant == '支付宝')) {
      return;
    }
    final all = await loadAll();
    // Clean up legacy unprefixed entry for the same merchant & direction on save.
    if (normMerchant.isNotEmpty) {
      final legacy = all[normMerchant];
      if (legacy != null && legacy.income == rule.income) {
        all.remove(normMerchant);
      }
    }
    all[key] = rule;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
    );
  }

  Future<void> deleteRule(String merchantOrKey) async {
    final all = await loadAll();
    final directRemoved = all.remove(merchantOrKey) != null;
    final isPrefixed =
        merchantOrKey.startsWith('exp:') || merchantOrKey.startsWith('inc:');
    var extraRemoved = false;
    if (!isPrefixed) {
      final normalizedKey = normalizeMerchantKey(merchantOrKey);
      if (normalizedKey.isNotEmpty) {
        if (all.remove(normalizedKey) != null) extraRemoved = true;
        if (all.remove('exp:$normalizedKey') != null) extraRemoved = true;
        if (all.remove('inc:$normalizedKey') != null) extraRemoved = true;
      }
    }
    if (!directRemoved && !extraRemoved) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
    );
  }

  static String normalizeMerchantKey(String merchant) {
    var s = merchant.trim().toLowerCase();
    // Strip branch/store suffixes like "(万象城店)", "（朝阳店）", "股份有限公司", "有限公司" for better matching.
    s = s.replaceAll(RegExp(r'[（(][^）)]{1,20}[）)]'), '');
    s = s.replaceAll(
      RegExp(r'(?:股份有限公司|有限责任公司|有限公司|个体工商户|分店|旗舰店|专卖店)$'),
      '',
    );
    return s.replaceAll(RegExp(r'[\s\-_·]+'), '');
  }

  static const strictDuplicatePrefKey = 'auto_capture_strict_dedupe_v1';

  static Future<bool> isStrictDuplicateEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(strictDuplicatePrefKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static bool isDuplicateInLedger(
    ParsedPayment payment,
    Ledger ledger, {
    bool strict = true,
  }) {
    final targetKey = normalizeMerchantKey(payment.merchant);
    for (final e in ledger.entries) {
      if (e.transferId.isNotEmpty) continue;
      if (e.cents != payment.cents || e.income != payment.income) continue;
      final sameDay =
          e.date.year == payment.capturedAt.year &&
          e.date.month == payment.capturedAt.month &&
          e.date.day == payment.capturedAt.day;
      if (!sameDay) continue;
      final entryKey = normalizeMerchantKey(e.note);
      final sameMerchant =
          targetKey.isNotEmpty &&
          entryKey.isNotEmpty &&
          (entryKey == targetKey ||
              (targetKey.length >= 2 &&
                  entryKey.length >= 2 &&
                  (entryKey.contains(targetKey) ||
                      targetKey.contains(entryKey))));
      final closeTime =
          e.date.difference(payment.capturedAt).abs() <=
          const Duration(minutes: 2);
      if (strict ? (sameMerchant || closeTime) : (sameMerchant && closeTime)) {
        return true;
      }
    }
    return false;
  }

  LearnedCaptureRule? _findMatchingRule(
    ParsedPayment payment,
    Map<String, LearnedCaptureRule> rules,
  ) {
    final merchantHead = payment.merchant
        .split(RegExp(r'\s+[-—–]\s+'))
        .first
        .trim();
    final merchantKey = normalizeMerchantKey(merchantHead);
    final fullMerchantKey = normalizeMerchantKey(payment.merchant);
    final fullText = '${payment.merchant} ${payment.rawTitle} ${payment.rawText}'
        .toLowerCase();

    LearnedCaptureRule? best;
    var bestScore = 0;
    for (final rule in rules.values) {
      if (rule.income != payment.income) continue;

      final ruleMerchantKey = normalizeMerchantKey(rule.merchant);
      final kws = rule.keywordList;
      final merchantMatched = ruleMerchantKey.length >= 2 &&
          ((merchantKey.isNotEmpty &&
                  (merchantKey == ruleMerchantKey ||
                      merchantKey.contains(ruleMerchantKey) ||
                      ruleMerchantKey.contains(merchantKey))) ||
              (fullMerchantKey.isNotEmpty &&
                  (fullMerchantKey == ruleMerchantKey ||
                      fullMerchantKey.contains(ruleMerchantKey) ||
                      ruleMerchantKey.contains(fullMerchantKey))) ||
              fullText.contains(rule.merchant.trim().toLowerCase()));

      var matchedKwScore = 0;
      for (final kw in kws) {
        final lowerKw = kw.toLowerCase();
        if (lowerKw.isNotEmpty && fullText.contains(lowerKw)) {
          final kwScore = 70 + lowerKw.length;
          if (kwScore > matchedKwScore) matchedKwScore = kwScore;
        }
      }

      // If a rule specifies BOTH merchant and keywords, a combined match scores highest
      // so specific rules (e.g. "美团 + 单车 -> 交通") override broad ones ("美团 -> 餐饮").
      var score = 0;
      if (merchantMatched && matchedKwScore > 0) {
        score = 200 + ruleMerchantKey.length + matchedKwScore;
      } else if (merchantMatched && kws.isEmpty) {
        score = 100 + ruleMerchantKey.length;
      } else if (merchantMatched) {
        // Still match the merchant even if the optional keyword isn't present in this bill.
        score = 60 + ruleMerchantKey.length;
      } else if (matchedKwScore > 0) {
        score = matchedKwScore;
      }

      if (score > bestScore) {
        bestScore = score;
        best = rule;
      }
    }
    return best;
  }

  Entry? _findHistoryMatch(ParsedPayment payment, Ledger ledger) {
    final key = normalizeMerchantKey(payment.merchant);
    if (key.length < 2 || key == '微信支付' || key == '支付宝') return null;
    Entry? best;
    var bestScore = 0;
    for (final entry in ledger.entries.reversed) {
      if (entry.transferId.isNotEmpty || entry.income != payment.income) {
        continue;
      }
      final noteKey = normalizeMerchantKey(entry.note);
      if (noteKey.length < 2) continue;
      if (noteKey == key) return entry;
      if (key.contains(noteKey) || noteKey.contains(key)) {
        final score = noteKey.length < key.length ? noteKey.length : key.length;
        if (score > bestScore) {
          bestScore = score;
          best = entry;
        }
      }
    }
    return best;
  }

  SuggestedCapture suggest(
    ParsedPayment payment,
    Ledger ledger,
    Map<String, LearnedCaptureRule> rules,
  ) {
    final categories = ledger.categoriesFor(payment.income);
    final rawMethod = payment.paymentMethod.trim();
    final hasExplicitPaymentMethod =
        rawMethod.isNotEmpty &&
        rawMethod != '微信支付' &&
        rawMethod != '微信' &&
        rawMethod != '支付宝' &&
        rawMethod != '支付宝通知';
    final matchedMethodAccount = _matchAccount(payment, ledger.accounts);
    final learned = _findMatchingRule(payment, rules);

    if (learned != null && categories.contains(learned.category)) {
      // Always honor an explicit payment method on the bill (e.g. 零钱 / card tail)
      // before falling back to the rule's saved default account.
      final accountId = hasExplicitPaymentMethod
          ? matchedMethodAccount
          : (ledger.accounts.any((a) => a.id == learned.accountId)
                ? learned.accountId
                : matchedMethodAccount);
      return SuggestedCapture(
        payment: payment,
        category: learned.category,
        accountId: accountId,
        matchedRule: true,
      );
    }

    // Fallback to learning from user's own historical ledger entries!
    final historyMatch = _findHistoryMatch(payment, ledger);
    if (historyMatch != null && categories.contains(historyMatch.category)) {
      final accountId = hasExplicitPaymentMethod
          ? matchedMethodAccount
          : (ledger.accounts.any((a) => a.id == historyMatch.accountId)
                ? historyMatch.accountId
                : matchedMethodAccount);
      return SuggestedCapture(
        payment: payment,
        category: historyMatch.category,
        accountId: accountId,
        matchedRule: true,
      );
    }

    // 3. Trust AI-provided category (when verified to exist in user's categories).
    final aiCat = payment.suggestedCategory?.trim();
    if (aiCat != null && aiCat.isNotEmpty && categories.contains(aiCat)) {
      return SuggestedCapture(
        payment: payment,
        category: aiCat,
        accountId: matchedMethodAccount,
        matchedRule: false,
      );
    }

    // 4. Fallback to official MCC codes, Alipay bill category labels & built-in dictionary.
    final category = PaymentNotificationParser.guessCategory(
      payment.merchant,
      payment.rawText,
      income: payment.income,
      availableCategories: categories,
    );
    return SuggestedCapture(
      payment: payment,
      category: category,
      accountId: matchedMethodAccount,
      matchedRule: false,
    );
  }

  static String? _matchAccount(ParsedPayment payment, List<Account> accounts) {
    if (accounts.isEmpty) return null;
    final rawMethod = payment.paymentMethod.trim();
    final method = rawMethod.toLowerCase();
    final source = payment.source.label.toLowerCase();

    // 1. Bank card with optional 4-digit tail: strictly match that card or return null for manual selection.
    final tailMatch = RegExp(r'(?:[（(]|尾号\s*)(\d{4})(?:[）)])?').firstMatch(rawMethod);
    final isBankCard =
        RegExp(r'信用卡|储蓄卡|借记卡|银行卡').hasMatch(rawMethod) ||
        tailMatch != null;
    if (isBankCard) {
      final tail = tailMatch?.group(1);
      if (tail != null) {
        for (final a in accounts) {
          if (a.lastFour.trim() == tail || a.name.contains(tail)) {
            return a.id;
          }
        }
        // Explicit 4-digit card tail present but unmatched: never fuzzy-match another card.
        return null;
      }
      for (final a in accounts) {
        final name = a.name.toLowerCase();
        if (method.isNotEmpty &&
            (name.contains(method) || method.contains(name))) {
          return a.id;
        }
      }
      return null;
    }

    // 2. WeChat 零钱 / 零钱通: match account named 微信 or 零钱; otherwise let user choose manually.
    if (method.contains('零钱')) {
      for (final a in accounts) {
        final name = a.name.toLowerCase();
        if (name.contains('微信') || name.contains('零钱')) {
          return a.id;
        }
      }
      return null;
    }

    // 3. Other payment methods (e.g. 花呗, 余额宝) or fallback to source name.
    for (final a in accounts) {
      final name = a.name.toLowerCase();
      if (method.isNotEmpty &&
          (name.contains(method) || method.contains(name))) {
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

class NotificationAction {
  final String action;
  final String captureId;
  const NotificationAction({required this.action, required this.captureId});
}

class AutoCaptureBridge {
  static const channel = MethodChannel(
    'org.freemyfinance.free_my_finance/auto_capture',
  );

  void setChannelHandlers({
    void Function(NotificationAction action)? onAction,
    void Function(String imagePath)? onSharedImage,
  }) {
    if (!isSharedImageSupported) return;
    if (onAction == null && onSharedImage == null) {
      channel.setMethodCallHandler(null);
      return;
    }
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationAction' &&
          call.arguments is Map &&
          onAction != null) {
        final map = call.arguments as Map<dynamic, dynamic>;
        final action = (map['action'] as String? ?? '').trim();
        final id = (map['id'] as String? ?? '').trim();
        if (action.isNotEmpty) {
          onAction(NotificationAction(action: action, captureId: id));
        }
      } else if (call.method == 'onSharedImage' &&
          call.arguments is String &&
          onSharedImage != null) {
        final path = (call.arguments as String).trim();
        if (path.isNotEmpty) onSharedImage(path);
      }
    });
  }

  Future<String?> consumeSharedImage() async {
    if (!isSharedImageSupported) return null;
    try {
      final path = await channel.invokeMethod<String>('consumeSharedImage');
      return (path == null || path.trim().isEmpty) ? null : path.trim();
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> ocrImage(String path) async {
    if (!isSupported) return const [];
    final raw = await channel.invokeListMethod<String>('ocrImage', {
      'path': path,
    });
    return raw ?? const [];
  }

  Future<NotificationAction?> consumePendingAction() async {
    if (!isSupported) return null;
    try {
      final raw = await channel.invokeMapMethod<dynamic, dynamic>(
        'consumePendingAction',
      );
      if (raw == null) return null;
      final action = (raw['action'] as String? ?? '').trim();
      final id = (raw['id'] as String? ?? '').trim();
      if (action.isEmpty) return null;
      return NotificationAction(action: action, captureId: id);
    } catch (_) {
      return null;
    }
  }

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isSharedImageSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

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

  Future<bool> isAccessibilityGranted() async {
    if (!isSupported) return false;
    try {
      return await channel.invokeMethod<bool>('isAccessibilityGranted') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openAccessibilitySettings() async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('openAccessibilitySettings');
  }

  Future<bool> isPostNotificationGranted() async {
    if (!isSupported) return false;
    try {
      return await channel.invokeMethod<bool>('isPostNotificationGranted') ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestPostNotificationPermission() async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('requestPostNotificationPermission');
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

  Future<bool> isFlipOcrSupported() async {
    if (!isSupported) return false;
    try {
      return await channel.invokeMethod<bool>('isFlipOcrSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isFlipOcrEnabled() async {
    if (!isSupported) return false;
    try {
      return await channel.invokeMethod<bool>('isFlipOcrEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setFlipOcrEnabled(bool enabled) async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('setFlipOcrEnabled', {'enabled': enabled});
  }

  Future<bool> isFlipOcrPaymentAppsOnly() async {
    if (!isSupported) return true;
    try {
      return await channel.invokeMethod<bool>('isFlipOcrPaymentAppsOnly') ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setFlipOcrPaymentAppsOnly(bool onlyPaymentApps) async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('setFlipOcrPaymentAppsOnly', {
      'onlyPaymentApps': onlyPaymentApps,
    });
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

  Future<void> removePending(String id, {bool forgetFingerprint = false}) async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('removePendingCapture', {
      'id': id,
      'forgetFingerprint': forgetFingerprint,
    });
  }

  Future<void> clearPending() async {
    if (!isSupported) return;
    await channel.invokeMethod<void>('clearPendingCaptures');
  }

  Future<List<String>> getDebugLogs() async {
    if (!isSupported) return const [];
    try {
      final raw = await channel.invokeListMethod<String>('getDebugLogs');
      return raw ?? const [];
    } catch (_) {
      return const [];
    }
  }
}
