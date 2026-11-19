package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/**
 * 4×2 今日课程（列表样式）：整宽时间轴。
 *
 * 与 [TodayScheduleWidgetProvider] 是同一尺寸的两种摆法，用户按喜好挑一个加到
 * 桌面即可。两者共用状态机与排布规则，不维护第二套「今天是什么」。
 */
class TodayListWidgetProvider : AppWidgetProvider() {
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
                ComponentName(context, TodayListWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            for (id in ids) {
                manager.updateAppWidget(id, buildViews(context, WidgetSizing.heightDp(manager, id)))
            }
        }

        fun buildViews(context: Context, widgetHeightDp: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_today_list)
            TodayListBinder.bind(
                context = context,
                views = views,
                state = WidgetStateResolver.resolve(context),
                widgetHeightDp = widgetHeightDp,
            )
            return views
        }
    }
}
