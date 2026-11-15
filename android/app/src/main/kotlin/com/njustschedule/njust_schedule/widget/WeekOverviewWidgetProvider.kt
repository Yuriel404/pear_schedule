package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R
import java.util.Calendar

/**
 * 4×4 周课程列表。
 *
 * 不再按小节铺格子：每个跨节课程只输出一行，节次范围与时间范围同时显示，
 * 因此不会出现“第一小节有字、后续小节只剩色块”的断裂。
 */
class WeekOverviewWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val views = buildViews(context)
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
        WidgetScheduler.schedule(context)
    }

    override fun onEnabled(context: Context) {
        WidgetUpdater.updateAll(context)
    }

    companion object {
        private val dayLabelIds = intArrayOf(
            R.id.week_day_0,
            R.id.week_day_1,
            R.id.week_day_2,
            R.id.week_day_3,
            R.id.week_day_4,
            R.id.week_day_5,
            R.id.week_day_6,
        )
        private val dayTextIds = intArrayOf(
            R.id.week_text_0,
            R.id.week_text_1,
            R.id.week_text_2,
            R.id.week_text_3,
            R.id.week_text_4,
            R.id.week_text_5,
            R.id.week_text_6,
        )

        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, WeekOverviewWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            val views = buildViews(context)
            for (id in ids) manager.updateAppWidget(id, views)
        }

        fun buildViews(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_week)
            val data = WidgetStore.load(context)
            val today = WidgetDates.dateOf(System.currentTimeMillis())
            val monday = WidgetDates.mondayOf(today)
            val brand = context.getColor(R.color.widget_brand)
            val secondary = context.getColor(R.color.widget_secondary)
            var courseCount = 0

            views.setTextViewText(
                R.id.week_header,
                when {
                    data == null -> "尚未导入课程表"
                    !data.hasStartDate -> "先设置开学日期"
                    else -> "本周课程"
                },
            )

            for (dayOffset in 0..6) {
                val date = WidgetDates.addDays(monday, dayOffset)
                val courses = data?.coursesOn(date).orEmpty()
                    .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
                courseCount += courses.size
                views.setTextViewText(
                    dayLabelIds[dayOffset],
                    WidgetDates.weekdayOf(date).removePrefix("周"),
                )
                views.setTextColor(
                    dayLabelIds[dayOffset],
                    if (date == today) brand else secondary,
                )
                val visible = courses.take(2).map(::courseLine)
                val text = buildList {
                    addAll(visible)
                    if (courses.size > visible.size) add("另${courses.size - visible.size}门")
                }.joinToString("\n")
                views.setTextViewText(dayTextIds[dayOffset], text)
            }
            views.setTextViewText(
                R.id.week_summary,
                if (data == null || !data.hasStartDate) "" else "$courseCount 门课",
            )
            WidgetLaunch.apply(context, views)
            return views
        }

        private fun courseLine(course: WidgetCourse): String {
            val time = course.timeRangeText.ifBlank {
                if (course.online) "线上" else ""
            }
            return listOf(
                time,
                course.sectionRangeText,
                course.title,
                course.location.ifBlank { if (course.online) "线上" else "" },
            ).filter { it.isNotBlank() }.joinToString("  ")
        }
    }
}
