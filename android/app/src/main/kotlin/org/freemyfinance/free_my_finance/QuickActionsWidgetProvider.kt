package org.freemyfinance.free_my_finance

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

class QuickActionsWidgetProvider : AppWidgetProvider() {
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
            val views = RemoteViews(context.packageName, R.layout.quick_actions_widget)
            views.setOnClickPendingIntent(
                R.id.quick_widget_logo,
                FinanceSummaryWidgetProvider.actionPendingIntent(context, "home", 9301 + appWidgetId)
            )
            views.setOnClickPendingIntent(
                R.id.quick_widget_btn_add,
                FinanceSummaryWidgetProvider.actionPendingIntent(context, "add", 9401 + appWidgetId)
            )
            views.setOnClickPendingIntent(
                R.id.quick_widget_btn_scan,
                FinanceSummaryWidgetProvider.actionPendingIntent(context, "scan", 9501 + appWidgetId)
            )
            manager.updateAppWidget(appWidgetId, views)
        }
    }
}
