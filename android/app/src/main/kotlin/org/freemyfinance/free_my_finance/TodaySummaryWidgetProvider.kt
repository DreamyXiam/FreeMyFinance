package org.freemyfinance.free_my_finance

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

class TodaySummaryWidgetProvider : AppWidgetProvider() {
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
            val todayLabel = prefs.getString("todayLabel", "今日") ?: "今日"
            val todayIncome = prefs.getString("todayIncomeText", "+¥0.00") ?: "+¥0.00"
            val todayExpense = prefs.getString("todayExpenseText", "-¥0.00") ?: "-¥0.00"

            val views = RemoteViews(context.packageName, R.layout.today_summary_widget)
            views.setTextViewText(R.id.today_widget_label, "$todayLabel 收支")
            views.setTextViewText(R.id.today_widget_expense, todayExpense)
            views.setTextViewText(R.id.today_widget_income, todayIncome)
            views.setOnClickPendingIntent(
                R.id.today_widget_root,
                FinanceSummaryWidgetProvider.actionPendingIntent(context, "home", 9701 + appWidgetId)
            )
            manager.updateAppWidget(appWidgetId, views)
        }
    }
}
