package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/** 4×2 今日课程时间轴：头部日期 + 全天课程列表。 */
class TodayScheduleWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(
                id,
                buildViews(context, WidgetSizing.heightDp(appWidgetManager, id)),
            )
        }
        WidgetScheduler.schedule(context)
    }

    override fun onEnabled(context: Context) {
        WidgetUpdater.updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            WidgetScheduler.ACTION_TICK,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> WidgetUpdater.updateAll(context)
        }
    }

    companion object {
        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, TodayScheduleWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            for (id in ids) {
                manager.updateAppWidget(id, buildViews(context, WidgetSizing.heightDp(manager, id)))
            }
        }

        fun buildViews(context: Context, widgetHeightDp: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_today)
            WidgetTodayBinder.bind(
                context = context,
                views = views,
                state = WidgetStateResolver.resolve(context),
                widgetHeightDp = widgetHeightDp,
            )
            return views
        }
    }
}
