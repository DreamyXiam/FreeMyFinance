import 'auto_capture.dart';
import 'ledger.dart';

/// Builds a rich, strictly in-memory [Ledger] for Demo Mode.
/// Never reads or writes SharedPreferences / FlutterSecureStorage.
Ledger createDemoLedger({DateTime? now}) {
  final today = now ?? DateTime.now();
  final y = today.year;
  final m = today.month;
  final d = today.day;

  DateTime dayInMonth(int day, {int monthOffset = 0, int hour = 12, int minute = 0}) {
    final base = DateTime(y, m + monthOffset, 1);
    final maxDay = DateTime(base.year, base.month + 1, 0).day;
    final clamped = day < 1 ? 1 : (day > maxDay ? maxDay : day);
    return DateTime(base.year, base.month, clamped, hour, minute);
  }

  final accounts = [
    Account(
      id: 'demo-cmb-debit',
      name: '招商银行一卡通',
      openingCents: 2680000,
      imageUrl:
          'https://aircards.org/originals/35a12ff29fe0896fffce1dd6cc597ce58f282bb88952f9fea39a4fa5cd376b6f.jpg',
      currency: 'CNY',
      kind: 'debit',
      lastFour: '6288',
      expiry: '08/2031',
      note: '工资卡 · 私人银行',
      showNoteOnCard: true,
    ),
    Account(
      id: 'demo-cmb-credit',
      name: '招行 Young 信用卡',
      openingCents: -145000,
      imageUrl:
          'https://aircards.org/originals/f900b9da54414003db99ecf9fa62c5366488a131e83e973e17ca0d6aaad8622d.png',
      currency: 'CNY',
      kind: 'credit',
      lastFour: '9527',
      expiry: '11/2029',
      creditLimitCents: 5000000,
      statementDay: 5,
      paymentDay: 23,
      note: '日常消费主卡 · 额度 5 万',
      showNoteOnCard: true,
    ),
    Account(
      id: 'demo-hk-stock',
      name: '汇丰香港万事达扣账卡',
      openingCents: 2680000,
      imageUrl:
          'https://aircards.org/originals/02e46fcb14f7a61511783f1c8b447ac5370b758f240e3b7cd277277c16b0b411.png',
      currency: 'HKD',
      kind: 'debit',
      lastFour: '8812',
      expiry: '09/2029',
      note: '港币跨境消费与投资',
      showNoteOnCard: true,
    ),
    Account(
      id: 'demo-usd-debit',
      name: '中信万事达世界卡',
      openingCents: 342000,
      imageUrl:
          'https://aircards.org/originals/a7c2528a576426868f803f2c2b49fc57d121720b2effb36f605e6e0c41d7db63.png',
      currency: 'USD',
      kind: 'debit',
      lastFour: '4091',
      expiry: '06/2030',
      note: '美元海淘与海外订阅',
      showNoteOnCard: true,
    ),
    Account(
      id: 'demo-apple-card',
      name: 'Apple Card',
      openingCents: -42000,
      imageUrl:
          'https://aircards.org/originals/003090b943d5294a2638f49e4af6d0000e9e99bff5d7ea842eba8e94315cf580.png',
      currency: 'USD',
      kind: 'credit',
      lastFour: '3104',
      expiry: '12/2029',
      creditLimitCents: 1000000,
      statementDay: 1,
      paymentDay: 28,
      note: '钛金属信用卡 · 2% Daily Cash',
      showNoteOnCard: true,
    ),
    Account(
      id: 'demo-wechat',
      name: '微信零钱',
      openingCents: 312000,
      currency: 'CNY',
      kind: 'virtual',
      note: '日常小额消费',
      showNoteOnCard: true,
    ),
    Account(
      id: 'demo-alipay',
      name: '支付宝余额宝',
      openingCents: 1520000,
      currency: 'CNY',
      kind: 'fund',
      note: '活期理财备用金',
      showNoteOnCard: true,
    ),
  ];

  final entries = <Entry>[
    // Current month income
    Entry(
      id: 'demo-e-salary',
      accountId: 'demo-cmb-debit',
      cents: 1850000,
      income: true,
      category: '工资',
      note: '本月薪资入账',
      date: dayInMonth(d >= 10 ? 10 : 1, hour: 10, minute: 15),
    ),
    Entry(
      id: 'demo-e-bonus',
      accountId: 'demo-alipay',
      cents: 220000,
      income: true,
      category: '奖金',
      note: '项目绩效激励',
      date: dayInMonth(d > 3 ? d - 2 : 1, hour: 16, minute: 30),
    ),
    // Current month expenses across multiple days & categories
    Entry(
      id: 'demo-e-rent',
      accountId: 'demo-cmb-debit',
      cents: 380000,
      income: false,
      category: '住房',
      note: '本月房租与物业',
      date: dayInMonth(1, hour: 9, minute: 0),
    ),
    Entry(
      id: 'demo-e-lunch',
      accountId: 'demo-wechat',
      cents: 4250,
      income: false,
      category: '餐饮',
      note: '工作日午餐 · 轻食沙拉',
      date: dayInMonth(d, hour: 12, minute: 20),
    ),
    Entry(
      id: 'demo-e-dinner',
      accountId: 'demo-cmb-credit',
      cents: 26800,
      income: false,
      category: '餐饮',
      note: '朋友聚餐 · 潮汕牛肉火锅',
      date: dayInMonth(d > 1 ? d - 1 : 1, hour: 19, minute: 45),
    ),
    Entry(
      id: 'demo-e-subway',
      accountId: 'demo-wechat',
      cents: 1800,
      income: false,
      category: '交通',
      note: '地铁通勤乘车码',
      date: dayInMonth(d, hour: 8, minute: 40),
    ),
    Entry(
      id: 'demo-e-shopping',
      accountId: 'demo-cmb-credit',
      cents: 89900,
      income: false,
      category: '购物',
      note: '京东自营 · 机械键盘',
      date: dayInMonth(d > 2 ? d - 2 : 1, hour: 21, minute: 10),
    ),
    Entry(
      id: 'demo-e-supermarket',
      accountId: 'demo-alipay',
      cents: 23680,
      income: false,
      category: '购物',
      note: '山姆会员店日用品补货',
      date: dayInMonth(d > 4 ? d - 4 : 2, hour: 17, minute: 25),
    ),
    Entry(
      id: 'demo-e-movie',
      accountId: 'demo-wechat',
      cents: 9800,
      income: false,
      category: '娱乐',
      note: '周末 IMAX 电影票两张',
      date: dayInMonth(d > 5 ? d - 5 : 2, hour: 20, minute: 0),
    ),
    Entry(
      id: 'demo-e-medical',
      accountId: 'demo-alipay',
      cents: 15600,
      income: false,
      category: '医疗',
      note: '体检复查与常规药品',
      date: dayInMonth(d > 6 ? d - 6 : 3, hour: 14, minute: 5),
    ),
    // Pending recurring bill (demonstrates "待付款 · 点击标记为已付款")
    Entry(
      id: 'demo-e-pending',
      accountId: 'demo-alipay',
      cents: 12900,
      income: false,
      category: '住房',
      note: '千兆宽带与云存储（待付款示例）',
      pending: true,
      date: dayInMonth(d, hour: 9, minute: 30),
    ),
    // Internal transfer pair (demonstrates transfer linking)
    Entry(
      id: 'demo-e-tr-out',
      accountId: 'demo-cmb-debit',
      cents: 300000,
      income: false,
      category: '转账',
      note: '转入余额宝备用金',
      transferId: 'demo-tr-1',
      date: dayInMonth(d > 3 ? d - 3 : 1, hour: 11, minute: 0),
    ),
    Entry(
      id: 'demo-e-tr-in',
      accountId: 'demo-alipay',
      cents: 300000,
      income: true,
      category: '转账',
      note: '转入余额宝备用金',
      transferId: 'demo-tr-1',
      date: dayInMonth(d > 3 ? d - 3 : 1, hour: 11, minute: 0),
    ),
    // Multi-currency entries
    Entry(
      id: 'demo-e-usd-sub',
      accountId: 'demo-usd-debit',
      cents: 2000,
      income: false,
      category: '娱乐',
      note: '云端开发工具月度订阅',
      date: dayInMonth(d > 2 ? d - 2 : 1, hour: 10, minute: 0),
    ),
    Entry(
      id: 'demo-e-hkd-div',
      accountId: 'demo-hk-stock',
      cents: 65000,
      income: true,
      category: '其他收入',
      note: '港股季度现金分红',
      date: dayInMonth(d > 4 ? d - 4 : 1, hour: 15, minute: 0),
    ),
    // Previous month entries (for month switching / comparison)
    Entry(
      id: 'demo-e-prev-salary',
      accountId: 'demo-cmb-debit',
      cents: 1850000,
      income: true,
      category: '工资',
      note: '上月薪资入账',
      date: dayInMonth(10, monthOffset: -1, hour: 10, minute: 0),
    ),
    Entry(
      id: 'demo-e-prev-rent',
      accountId: 'demo-cmb-debit',
      cents: 380000,
      income: false,
      category: '住房',
      note: '上月房租',
      date: dayInMonth(1, monthOffset: -1, hour: 9, minute: 0),
    ),
    Entry(
      id: 'demo-e-prev-food',
      accountId: 'demo-wechat',
      cents: 142000,
      income: false,
      category: '餐饮',
      note: '上月餐饮汇总',
      date: dayInMonth(18, monthOffset: -1, hour: 18, minute: 30),
    ),
  ];

  final nextMonth = DateTime(y, m + 1, 1);
  final recurring = <Recurring>[
    Recurring(
      id: 'demo-r-salary',
      accountId: 'demo-cmb-debit',
      cents: 1850000,
      income: true,
      category: '工资',
      note: '每月固定薪资',
      day: 10,
      nextDate: DateTime(nextMonth.year, nextMonth.month, 10),
    ),
    Recurring(
      id: 'demo-r-rent',
      accountId: 'demo-cmb-debit',
      cents: 380000,
      income: false,
      category: '住房',
      note: '每月房租与物业',
      day: 1,
      nextDate: DateTime(nextMonth.year, nextMonth.month, 1),
    ),
    Recurring(
      id: 'demo-r-net',
      accountId: 'demo-alipay',
      cents: 12900,
      income: false,
      category: '住房',
      note: '千兆宽带与云存储',
      day: 15,
      nextDate: DateTime(nextMonth.year, nextMonth.month, 15),
    ),
  ];

  final periodLabel = '$y-${m.toString().padLeft(2, '0')}';
  final aiHistory = <AiAnalysisRecord>[
    AiAnalysisRecord(
      id: 'demo-ai-1',
      createdAt: today.subtract(const Duration(hours: 2)),
      period: periodLabel,
      currency: 'CNY',
      scope: '全部账户',
      prompt: defaultAiAnalysisPrompt,
      summary: '演示模式 · $periodLabel 人民币全账户月度汇总',
      response: '''### 本月收支概览（演示报告）
- **总收入**：¥20,700.00（工资 ¥18,500.00 + 奖金 ¥2,200.00）
- **已入账支出**：¥5,518.30，占月度预算（¥8,000.00）的 **68.98%**
- **当月结余**：¥15,181.70，整体现金流健康。

### 主要支出结构
1. **住房**（¥3,800.00，占比 68.9%）：固定房租与物业支出。
2. **购物**（¥1,135.80，占比 20.6%）：数码外设与日用品补货。
3. **餐饮**（¥310.50，占比 5.6%）：聚餐与工作日轻食。

### 可执行建议
1. 本月还有 1 笔 ¥129.00 待付款账单，建议在「账单」页核对后及时标记为已付款。
2. 信用卡当前待还额度可控，可在账单日（5 日）后通过「账户间转账」提前安排还款。
3. 可开启自动记账或截图一键记账，将零散餐饮、通勤支出实时入账。''',
    ),
  ];

  return Ledger.inMemory(
    accounts: accounts,
    entries: entries,
    monthlyBudgetCents: 800000,
    recurring: recurring,
    manualRates: const {
      'HKD': 925000,
      'USD': 7240000,
      'EUR': 7850000,
      'GBP': 9180000,
    },
    ratesUpdatedAt: today,
    rateSource: 'manual',
    aiHistory: aiHistory,
  );
}

/// Builds sample pending captures displayed as dashed bill items on the Bills page in Demo Mode.
List<ParsedPayment> createDemoPendingCaptures({DateTime? now}) {
  final today = now ?? DateTime.now();
  return [
    ParsedPayment(
      id: 'demo-cap-1',
      source: CaptureSource.wechat,
      cents: 1850,
      income: false,
      merchant: '瑞幸咖啡（科技园店）',
      paymentMethod: '零钱',
      rawTitle: '微信支付',
      rawText: '已支付¥18.50，商户瑞幸咖啡（科技园店）',
      capturedAt: today.subtract(const Duration(minutes: 25)),
    ),
    ParsedPayment(
      id: 'demo-cap-2',
      source: CaptureSource.alipay,
      cents: 3240,
      income: false,
      merchant: '滴滴出行',
      paymentMethod: '余额宝',
      rawTitle: '付款成功',
      rawText: '你已成功向滴滴出行付款32.40元',
      capturedAt: today.subtract(const Duration(hours: 2)),
    ),
  ];
}
