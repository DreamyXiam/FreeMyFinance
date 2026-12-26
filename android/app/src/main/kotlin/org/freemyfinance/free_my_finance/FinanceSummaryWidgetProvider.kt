package org.freemyfinance.free_my_finance

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class FinanceSummaryWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        const val PREFS_NAME = "freemyfinance_home_widget"
        const val EXTRA_WIDGET_ACTION = "widget_action"

        fun saveAndUpdate(context: Context, data: Map<String, Any?>) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putString("balanceText", data["balanceText"] as? String ?: "¥ --")
                .putString("monthIncomeText", data["monthIncomeText"] as? String ?: "+¥0.00")
                .putString("monthExpenseText", data["monthExpenseText"] as? String ?: "-¥0.00")
                .putString("todayIncomeText", data["todayIncomeText"] as? String ?: "+¥0.00")
                .putString("todayExpenseText", data["todayExpenseText"] as? String ?: "-¥0.00")
                .putString("todayLabel", data["todayLabel"] as? String ?: "今日")
                .putString("budgetText", data["budgetText"] as? String ?: "未设月预算")
                .putBoolean("budgetOverrun", data["budgetOverrun"] as? Boolean ?: false)
                .putInt("budgetProgress", (data["budgetProgress"] as? Number)?.toInt() ?: 0)
                .putString("monthLabel", data["monthLabel"] as? String ?: "本月")
                .putInt("bookkeepingDays", (data["bookkeepingDays"] as? Number)?.toInt() ?: 0)
                .putInt("entryCount", (data["entryCount"] as? Number)?.toInt() ?: 0)
                .putString("updatedAtText", data["updatedAtText"] as? String ?: "")
                .apply()

            val manager = AppWidgetManager.getInstance(context)
            val summaryComponent = ComponentName(context, FinanceSummaryWidgetProvider::class.java)
            for (id in manager.getAppWidgetIds(summaryComponent)) {
                updateWidget(context, manager, id)
            }
            val quickComponent = ComponentName(context, QuickActionsWidgetProvider::class.java)
            for (id in manager.getAppWidgetIds(quickComponent)) {
                QuickActionsWidgetProvider.updateWidget(context, manager, id)
            }
            val budgetComponent = ComponentName(context, BudgetMiniWidgetProvider::class.java)
            for (id in manager.getAppWidgetIds(budgetComponent)) {
                BudgetMiniWidgetProvider.updateWidget(context, manager, id)
            }
            val todayComponent = ComponentName(context, TodaySummaryWidgetProvider::class.java)
            for (id in manager.getAppWidgetIds(todayComponent)) {
                TodaySummaryWidgetProvider.updateWidget(context, manager, id)
            }
        }

        private fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val balanceText = prefs.getString("balanceText", "¥ --") ?: "¥ --"
            val incomeText = prefs.getString("monthIncomeText", "+¥0.00") ?: "+¥0.00"
            val expenseText = prefs.getString("monthExpenseText", "-¥0.00") ?: "-¥0.00"
            val budgetText = prefs.getString("budgetText", "未设月预算") ?: "未设月预算"
            val budgetOverrun = prefs.getBoolean("budgetOverrun", false)
            val budgetProgress = prefs.getInt("budgetProgress", 0).coerceIn(0, 100)
            val monthLabel = prefs.getString("monthLabel", "本月") ?: "本月"
            val days = prefs.getInt("bookkeepingDays", 0)
            val updatedAt = prefs.getString("updatedAtText", "") ?: ""

            val views = RemoteViews(context.packageName, R.layout.finance_summary_widget)
            views.setTextViewText(R.id.widget_month_badge, monthLabel)
            views.setTextViewText(R.id.widget_balance, balanceText)
            views.setTextViewText(R.id.widget_income, incomeText)
            views.setTextViewText(R.id.widget_expense, expenseText)
            views.setTextViewText(R.id.widget_budget, budgetText)
            views.setProgressBar(R.id.widget_budget_progress, 100, budgetProgress, false)
            views.setTextColor(
                R.id.widget_budget,
                context.getColor(if (budgetOverrun) R.color.widget_expense else R.color.widget_muted)
            )
            val metaText = when {
                days > 0 && updatedAt.isNotEmpty() -> "已记 $days 天 · $updatedAt"
                updatedAt.isNotEmpty() -> updatedAt
                else -> "点击卡片打开应用"
            }
            views.setTextViewText(R.id.widget_meta, metaText)

            views.setOnClickPendingIntent(
                R.id.widget_root,
                actionPendingIntent(context, "home", 9001 + appWidgetId)
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_scan,
                actionPendingIntent(context, "scan", 9101 + appWidgetId)
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_add,
                actionPendingIntent(context, "add", 9201 + appWidgetId)
            )

            manager.updateAppWidget(appWidgetId, views)
        }

        internal fun actionPendingIntent(
            context: Context,
            action: String,
            requestCode: Int
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(EXTRA_WIDGET_ACTION, action)
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }
}
