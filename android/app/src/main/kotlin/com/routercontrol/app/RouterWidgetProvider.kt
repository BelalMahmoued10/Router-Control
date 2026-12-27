package com.routercontrol.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class RouterWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.router_widget).apply {
                val usage = widgetData.getString("usage_today", "—") ?: "—"
                val devices = widgetData.getString("online_devices", "—") ?: "—"
                val speed = widgetData.getString("line_speed", "—") ?: "—"
                val updated = widgetData.getString("updated_at", "—") ?: "—"

                setTextViewText(R.id.tv_usage_value, usage)
                setTextViewText(R.id.tv_devices_value, devices)
                setTextViewText(R.id.tv_speed_value, speed)
                setTextViewText(R.id.tv_updated_at, updated)

                val openApp = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, openApp)

                val refreshIntent = HomeWidgetBackgroundIntent.getBroadcast(
                    context,
                    Uri.parse("routercontrol://refresh")
                )
                setOnClickPendingIntent(R.id.btn_refresh, refreshIntent)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
