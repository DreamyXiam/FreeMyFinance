package org.freemyfinance.free_my_finance

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

class BudgetMiniWidgetProvider : AppWidgetProvider() {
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
        fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(
                FinanceSummaryWidgetProvider.PREFS_NAME,
                Context.MODE_PRIVATE
            )
            val monthLabel = prefs.getString("monthLabel", "本月") ?: "本月"
            val incomeText = prefs.getString("monthIncomeText", "+¥0.00") ?: "+¥0.00"
            val expenseText = prefs.getString("monthExpenseText", "-¥0.00") ?: "-¥0.00"
            val budgetText = prefs.getString("budgetText", "未设月预算") ?: "未设月预算"
            val budgetOverrun = prefs.getBoolean("budgetOverrun", false)
            val budgetProgress = prefs.getInt("budgetProgress", 0).coerceIn(0, 100)

            val views = RemoteViews(context.packageName, R.layout.budget_mini_widget)
            views.setTextViewText(R.id.budget_widget_month, "${monthLabel}支出")
            views.setTextViewText(R.id.budget_widget_expense, expenseText)
            views.setTextViewText(R.id.budget_widget_income, "收入 $incomeText")
            views.setTextViewText(R.id.budget_widget_budget, budgetText)
            views.setProgressBar(R.id.budget_widget_progress, 100, budgetProgress, false)
            views.setTextColor(
                R.id.budget_widget_budget,
                context.getColor(if (budgetOverrun) R.color.widget_expense else R.color.widget_muted)
            )
            views.setOnClickPendingIntent(
                R.id.budget_widget_root,
                FinanceSummaryWidgetProvider.actionPendingIntent(context, "home", 9601 + appWidgetId)
            )
            manager.updateAppWidget(appWidgetId, views)
        }
    }
}
