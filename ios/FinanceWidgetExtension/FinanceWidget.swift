import SwiftUI
import WidgetKit

private let appGroupSuiteName = "group.org.freemyfinance.free_my_finance"
private let brandAccent = Color(red: 57 / 255, green: 197 / 255, blue: 187 / 255)

struct FinanceWidgetEntry: TimelineEntry {
    let date: Date
    let balanceText: String
    let monthIncomeText: String
    let monthExpenseText: String
    let todayIncomeText: String
    let todayExpenseText: String
    let todayLabel: String
    let budgetText: String
    let budgetOverrun: Bool
    let budgetProgress: Double
    let monthLabel: String
    let bookkeepingDays: Int
    let updatedAtText: String

    static let placeholder = FinanceWidgetEntry(
        date: Date(),
        balanceText: "¥ 12,345.67",
        monthIncomeText: "+¥8,500.00",
        monthExpenseText: "-¥2,340.50",
        todayIncomeText: "+¥0.00",
        todayExpenseText: "-¥48.50",
        todayLabel: "12月25日",
        budgetText: "预算剩 ¥1,659.50",
        budgetOverrun: false,
        budgetProgress: 0.58,
        monthLabel: "12月",
        bookkeepingDays: 18,
        updatedAtText: "刚刚更新"
    )

    static func loadFromDefaults() -> FinanceWidgetEntry {
        let defaults = UserDefaults(suiteName: appGroupSuiteName) ?? UserDefaults.standard
        let balance = defaults.string(forKey: "fmw_balanceText") ?? "¥ --"
        let income = defaults.string(forKey: "fmw_monthIncomeText") ?? "+¥0.00"
        let expense = defaults.string(forKey: "fmw_monthExpenseText") ?? "-¥0.00"
        let todayIncome = defaults.string(forKey: "fmw_todayIncomeText") ?? "+¥0.00"
        let todayExpense = defaults.string(forKey: "fmw_todayExpenseText") ?? "-¥0.00"
        let todayLabel = defaults.string(forKey: "fmw_todayLabel") ?? "今日"
        let budget = defaults.string(forKey: "fmw_budgetText") ?? "未设月预算"
        let overrun = defaults.bool(forKey: "fmw_budgetOverrun")
        let progress = Double(defaults.integer(forKey: "fmw_budgetProgress")) / 100.0
        let monthLabel = defaults.string(forKey: "fmw_monthLabel") ?? "本月"
        let days = defaults.integer(forKey: "fmw_bookkeepingDays")
        let updatedAt = defaults.string(forKey: "fmw_updatedAtText") ?? ""
        return FinanceWidgetEntry(
            date: Date(),
            balanceText: balance,
            monthIncomeText: income,
            monthExpenseText: expense,
            todayIncomeText: todayIncome,
            todayExpenseText: todayExpense,
            todayLabel: todayLabel,
            budgetText: budget,
            budgetOverrun: overrun,
            budgetProgress: min(max(progress, 0.0), 1.0),
            monthLabel: monthLabel,
            bookkeepingDays: days,
            updatedAtText: updatedAt
        )
    }
}

struct FinanceWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> FinanceWidgetEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (FinanceWidgetEntry) -> Void) {
        completion(context.isPreview ? .placeholder : .loadFromDefaults())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FinanceWidgetEntry>) -> Void) {
        let entry = FinanceWidgetEntry.loadFromDefaults()
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

struct FinanceWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    var entry: FinanceWidgetProvider.Entry

    var body: some View {
        Group {
            if family == .systemSmall {
                smallView
            } else {
                mediumView
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetBackground()
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("FreeMyFinance")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                Text(entry.monthLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(brandAccent)
            }
            Text(entry.balanceText)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.monthIncomeText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.green)
                    .lineLimit(1)
                Text(entry.monthExpenseText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.red)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            HStack(spacing: 6) {
                if let addUrl = URL(string: "freemyfinance://add") {
                    Link(destination: addUrl) {
                        Text("+ 记一笔")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(brandAccent)
                            .cornerRadius(10)
                    }
                }
            }
        }
        .widgetURL(URL(string: "freemyfinance://home"))
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("FreeMyFinance")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.secondary)
                Spacer()
                Text(entry.monthLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(brandAccent.opacity(0.14))
                    .foregroundColor(brandAccent)
                    .cornerRadius(8)
            }
            Text(entry.balanceText)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            HStack(spacing: 6) {
                Text(entry.monthIncomeText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.green)
                Text("·").foregroundColor(.secondary)
                Text(entry.monthExpenseText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.red)
                Spacer()
                Text(entry.budgetText)
                    .font(.system(size: 11))
                    .foregroundColor(entry.budgetOverrun ? .red : .secondary)
                    .lineLimit(1)
            }
            ProgressView(value: min(max(entry.budgetProgress, 0.0), 1.0))
                .tint(entry.budgetOverrun ? .red : brandAccent)
            Spacer(minLength: 2)
            HStack(spacing: 8) {
                Text(entry.bookkeepingDays > 0 ? "已记 \(entry.bookkeepingDays) 天 · \(entry.updatedAtText)" : entry.updatedAtText)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                if let scanUrl = URL(string: "freemyfinance://scan") {
                    Link(destination: scanUrl) {
                        Text("识图")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(brandAccent)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(brandAccent.opacity(0.14))
                            .cornerRadius(10)
                    }
                }
                if let addUrl = URL(string: "freemyfinance://add") {
                    Link(destination: addUrl) {
                        Text("+ 记一笔")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(brandAccent)
                            .cornerRadius(10)
                    }
                }
            }
        }
        .widgetURL(URL(string: "freemyfinance://home"))
    }
}

private extension View {
    @ViewBuilder
    func widgetBackground() -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self.containerBackground(Color(.systemBackground), for: .widget)
        } else {
            self.background(Color(.systemBackground))
        }
    }
}

struct QuickActionsWidgetView: View {
    var entry: FinanceWidgetProvider.Entry

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("快捷记账")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.secondary)
                Spacer()
                Text(entry.monthLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(brandAccent)
            }
            if let addUrl = URL(string: "freemyfinance://add") {
                Link(destination: addUrl) {
                    Text("+ 记一笔")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(brandAccent)
                        .cornerRadius(12)
                }
            }
            if let scanUrl = URL(string: "freemyfinance://scan") {
                Link(destination: scanUrl) {
                    Text("截图识图")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(brandAccent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(brandAccent.opacity(0.14))
                        .cornerRadius(12)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground()
    }
}

struct BudgetMiniWidgetView: View {
    var entry: FinanceWidgetProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(entry.monthLabel)支出")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(.secondary)
            Text(entry.monthExpenseText)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(.red)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("收入 \(entry.monthIncomeText)")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.green)
                .lineLimit(1)
            Spacer(minLength: 2)
            ProgressView(value: min(max(entry.budgetProgress, 0.0), 1.0))
                .tint(entry.budgetOverrun ? .red : brandAccent)
            Text(entry.budgetText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(entry.budgetOverrun ? .red : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(Color.secondary.opacity(0.12))
                .cornerRadius(8)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetBackground()
        .widgetURL(URL(string: "freemyfinance://home"))
    }
}

struct FinanceSummaryWidget: Widget {
    let kind: String = "FinanceSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FinanceWidgetProvider()) { entry in
            FinanceWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("FreeMyFinance 财务概览")
        .description("查看总资产、本月收支、预算与快捷记账入口。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickActionsWidget: Widget {
    let kind: String = "QuickActionsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FinanceWidgetProvider()) { entry in
            QuickActionsWidgetView(entry: entry)
        }
        .configurationDisplayName("FreeMyFinance 快捷记账")
        .description("桌面一键记一笔或截图识图记账。")
        .supportedFamilies([.systemSmall])
    }
}

struct BudgetMiniWidget: Widget {
    let kind: String = "BudgetMiniWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FinanceWidgetProvider()) { entry in
            BudgetMiniWidgetView(entry: entry)
        }
        .configurationDisplayName("FreeMyFinance 本月预算")
        .description("紧凑展示本月支出、收入与预算剩余。")
        .supportedFamilies([.systemSmall])
    }
}

struct TodaySummaryWidgetView: View {
    var entry: FinanceWidgetProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(entry.todayLabel) 收支")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text("当日支出")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            Text(entry.todayExpenseText)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundColor(.red)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("当日收入")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            Text(entry.todayIncomeText)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(.green)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetBackground()
        .widgetURL(URL(string: "freemyfinance://home"))
    }
}

struct TodaySummaryWidget: Widget {
    let kind: String = "TodaySummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FinanceWidgetProvider()) { entry in
            TodaySummaryWidgetView(entry: entry)
        }
        .configurationDisplayName("FreeMyFinance 当日收支")
        .description("实时展示当日支出与当日收入汇总。")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct FreeMyFinanceWidgetBundle: WidgetBundle {
    var body: some Widget {
        FinanceSummaryWidget()
        QuickActionsWidget()
        BudgetMiniWidget()
        TodaySummaryWidget()
    }
}
