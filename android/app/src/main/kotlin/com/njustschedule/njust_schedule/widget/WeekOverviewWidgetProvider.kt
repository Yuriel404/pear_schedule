package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R
import java.util.Calendar

/**
 * 4x4 本周概览：周一到周日每天几门课，用色条深浅表示密度，今天高亮。
 *
 * 不做 7x12 的热力矩阵：RemoteViews 里没有动态网格，硬塞 84 个格子既难维护
 * 也看不清。七行概览在一屏内能把「哪天重、哪天空」说清楚。
 */
class WeekOverviewWidgetProvider : AppWidgetProvider() {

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
        private const val COLOR_EMPTY = 0xFFEEF0F5.toInt()
        private const val COLOR_LOW = 0xFFD8D2F5.toInt()
        private const val COLOR_MID = 0xFFB7A9EE.toInt()
        private const val COLOR_HIGH = 0xFF7C6BD6.toInt()
        private const val COLOR_TEXT = 0xFF6B7280.toInt()
        private const val COLOR_BRAND = 0xFF7C6BD6.toInt()

        private val dayIds = intArrayOf(
            R.id.week_day_0,
            R.id.week_day_1,
            R.id.week_day_2,
            R.id.week_day_3,
            R.id.week_day_4,
            R.id.week_day_5,
            R.id.week_day_6,
        )
        private val countIds = intArrayOf(
            R.id.week_count_0,
            R.id.week_count_1,
            R.id.week_count_2,
            R.id.week_count_3,
            R.id.week_count_4,
            R.id.week_count_5,
            R.id.week_count_6,
        )
        private val barIds = intArrayOf(
            R.id.week_bar_0,
            R.id.week_bar_1,
            R.id.week_bar_2,
            R.id.week_bar_3,
            R.id.week_bar_4,
            R.id.week_bar_5,
            R.id.week_bar_6,
        )

        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, WeekOverviewWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            val views = buildViews(context)
            for (id in ids) {
                manager.updateAppWidget(id, views)
            }
        }

        fun buildViews(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_week)
            val data = WidgetStore.load(context)
            val today = WidgetDates.format(Calendar.getInstance())
            views.setTextViewText(
                R.id.week_header,
                when {
                    data == null -> "尚未导入课程表"
                    !data.hasStartDate -> "先设置开学日期"
                    else -> "本周概览"
                },
            )
            val monday = WidgetDates.mondayOf(today)
            for (index in 0..6) {
                val date = WidgetDates.addDays(monday, index)
                val count = data?.coursesOn(date)?.size ?: 0
                views.setTextViewText(dayIds[index], WidgetDates.weekdayOf(date))
                views.setTextViewText(
                    countIds[index],
                    if (count == 0) "无课" else "$count 门",
                )
                views.setInt(barIds[index], "setBackgroundColor", colorFor(count))
                val isToday = date == today
                views.setTextColor(
                    dayIds[index],
                    if (isToday) COLOR_BRAND else COLOR_TEXT,
                )
                views.setTextColor(
                    countIds[index],
                    if (isToday) COLOR_BRAND else COLOR_TEXT,
                )
            }
            return views
        }

        private fun colorFor(count: Int): Int = when {
            count <= 0 -> COLOR_EMPTY
            count <= 2 -> COLOR_LOW
            count <= 4 -> COLOR_MID
            else -> COLOR_HIGH
        }
    }
}
