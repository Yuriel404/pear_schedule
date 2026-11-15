package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/**
 * 4x4 本周课程列表。
 *
 * AppWidget 的固定高度无法保证所有课程同时铺开，因此这里使用可滚动的
 * RemoteViews 列表：每一天有几门课就生成几行，跨节课程仍只占一行。
 */
class WeekOverviewWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context, id))
        }
        appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetIds, R.id.week_list)
        WidgetScheduler.schedule(context)
    }

    override fun onEnabled(context: Context) {
        WidgetUpdater.updateAll(context)
    }

    companion object {
        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, WeekOverviewWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            for (id in ids) manager.updateAppWidget(id, buildViews(context, id))
            manager.notifyAppWidgetViewDataChanged(ids, R.id.week_list)
        }

        fun buildViews(context: Context, appWidgetId: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_week)
            val data = WidgetStore.load(context)
            val today = WidgetDates.dateOf(System.currentTimeMillis())
            val items = weekWidgetItems(data, today)

            views.setTextViewText(
                R.id.week_header,
                when {
                    data == null -> "尚未导入课程表"
                    !data.hasStartDate -> "先设置开学日期"
                    else -> "本周课程"
                },
            )
            views.setTextViewText(
                R.id.week_summary,
                if (data == null || !data.hasStartDate) "" else "${items.size} 门课",
            )

            views.setRemoteAdapter(
                R.id.week_list,
                weekWidgetAdapterIntent(context, appWidgetId),
            )
            views.setEmptyView(R.id.week_list, R.id.week_empty)
            views.setPendingIntentTemplate(
                R.id.week_list,
                WidgetLaunch.pendingIntent(context),
            )
            WidgetLaunch.apply(context, views)
            return views
        }
    }
}
