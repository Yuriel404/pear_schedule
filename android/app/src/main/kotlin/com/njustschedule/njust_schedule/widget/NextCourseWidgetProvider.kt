package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R
import java.util.Calendar

/**
 * 2x2 单课卡：只回答「现在上什么」或「下一节是什么」。
 *
 * 空间只够四行，所以不展开状态机，直接取当前课 / 下一节 / 明天首节。
 */
class NextCourseWidgetProvider : AppWidgetProvider() {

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

    companion object {
        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, NextCourseWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            val views = buildViews(context)
            for (id in ids) {
                manager.updateAppWidget(id, views)
            }
        }

        fun buildViews(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_next)
            val data = WidgetStore.load(context)
            val calendar = Calendar.getInstance()
            val today = WidgetDates.format(calendar)
            val now = calendar.get(Calendar.HOUR_OF_DAY) * 60 +
                calendar.get(Calendar.MINUTE)

            if (data == null) {
                return fill(context, views, "欢迎使用", "尚未导入课程表", "打开梨课程同步", "")
            }
            if (!data.hasStartDate) {
                return fill(context, views, "待设置", "先设置开学日期", "打开梨课程设置", "")
            }

            val timed = data.coursesOn(today)
                .filter { !it.online && it.startMinutes != null && it.endMinutes != null }
                .sortedBy { it.startMinutes!! }
            val current = timed.firstOrNull {
                now >= it.startMinutes!! && now < it.endMinutes!!
            }
            if (current != null) {
                return fill(
                    context,
                    views,
                    "上课中",
                    current.title,
                    current.location,
                    "${current.end} 下课",
                )
            }
            val next = timed.firstOrNull { now < it.startMinutes!! }
            if (next != null) {
                return fill(
                    context,
                    views,
                    "下节课",
                    next.title,
                    next.location,
                    "${next.start} 开始",
                )
            }

            val tomorrow = data.coursesOn(WidgetDates.addDays(today, 1))
            val first = tomorrow.firstOrNull()
            if (first != null) {
                return fill(
                    context,
                    views,
                    "今天无课",
                    first.title,
                    first.location,
                    "明天 ${first.start}",
                )
            }
            return fill(context, views, "今天无课", "休息一下", "明天也没有课", "")
        }

        private fun fill(
            context: Context,
            views: RemoteViews,
            header: String,
            primary: String,
            secondary: String,
            tertiary: String,
        ): RemoteViews {
            views.setTextViewText(R.id.next_header, header)
            views.setTextViewText(R.id.next_primary, primary)
            views.setTextViewText(R.id.next_secondary, secondary)
            views.setTextViewText(R.id.next_tertiary, tertiary)
            views.setViewVisibility(
                R.id.next_secondary,
                if (secondary.isEmpty()) View.GONE else View.VISIBLE,
            )
            views.setViewVisibility(
                R.id.next_tertiary,
                if (tertiary.isEmpty()) View.GONE else View.VISIBLE,
            )
            WidgetLaunch.apply(context, views)
            return views
        }
    }
}
