package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/**
 * 4x2 状态卡：一行状态 + 课程 + 时间地点 + 下一步。
 *
 * 状态机全部在 [WidgetStateResolver] 里，这里只负责把四行文本塞进 RemoteViews。
 */
class TodayScheduleWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val views = buildViews(context)
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, views)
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
            "android.intent.action.TIMEZONE_CHANGED" -> WidgetUpdater.updateAll(context)
        }
    }

    companion object {
        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, TodayScheduleWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            val views = buildViews(context)
            for (id in ids) {
                manager.updateAppWidget(id, views)
            }
        }

        fun buildViews(context: Context): RemoteViews {
            val render = WidgetStateResolver.resolve(WidgetStore.load(context))
            val views = RemoteViews(context.packageName, R.layout.widget_today)
            views.setTextViewText(R.id.widget_header, render.header)
            views.setTextViewText(R.id.widget_primary, render.primary)
            views.setTextViewText(R.id.widget_secondary, render.secondary)
            views.setTextViewText(R.id.widget_tertiary, render.tertiary)
            views.setTextViewText(
                R.id.widget_badge,
                when {
                    render.header.contains("上课中") -> "LIVE"
                    render.header.contains("即将") ||
                        render.header.contains("赶课") -> "NEXT"
                    render.header.contains("无课") ||
                        render.header.contains("待设置") ||
                        render.header.contains("欢迎") -> "TODAY"
                    else -> "TODAY"
                },
            )
            views.setViewVisibility(
                R.id.widget_tertiary,
                if (render.tertiary.isEmpty()) View.GONE else View.VISIBLE,
            )
            WidgetLaunch.apply(context, views)
            return views
        }
    }
}
