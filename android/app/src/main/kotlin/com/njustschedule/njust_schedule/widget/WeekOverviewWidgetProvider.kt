package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R
import java.util.Calendar

/**
 * 4x4 周课表：周一到周日 × 5 个大节（每 2 小节算一格）。
 *
 * RemoteViews 不能动态建网格，所以布局里写死 35 个格子，这里只负责填文字、
 * 背景色与今天的表头高亮。课程名在格子里放不下，截前 6 个字；同一格多门课
 * 显示「课程名+N」。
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
        private const val COLOR_EMPTY = 0xFFF5F5FA.toInt()
        private const val COLOR_TEXT = 0xFF6B7280.toInt()
        private const val COLOR_BRAND = 0xFF7C6BD6.toInt()

        private val headIds = intArrayOf(
            R.id.week_head_0,
            R.id.week_head_1,
            R.id.week_head_2,
            R.id.week_head_3,
            R.id.week_head_4,
            R.id.week_head_5,
            R.id.week_head_6,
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
                    else -> "本周课表"
                },
            )

            val monday = WidgetDates.mondayOf(today)
            for (col in 0..6) {
                val date = WidgetDates.addDays(monday, col)
                val isToday = date == today
                views.setTextViewText(
                    headIds[col],
                    WidgetDates.weekdayOf(date).removePrefix("周"),
                )
                views.setTextColor(
                    headIds[col],
                    if (isToday) COLOR_BRAND else COLOR_TEXT,
                )

                val byRow = arrayOfNulls<MutableList<WidgetCourse>>(13)
                for (course in data?.coursesOn(date).orEmpty()) {
                    // 每行就是一小节，跨几节就占几行。
                    val startRow = course.startSection.coerceIn(0, 12)
                    val endSection =
                        course.startSection + course.sectionCount.coerceAtLeast(1) - 1
                    val endRow = endSection.coerceIn(0, 12)
                    for (row in startRow..endRow) {
                        byRow[row] = (byRow[row] ?: mutableListOf()).also {
                            it.add(course)
                        }
                    }
                }

                for (row in 0..12) {
                    val cell = context.resources.getIdentifier(
                        "week_cell_${row}_$col",
                        "id",
                        context.packageName,
                    )
                    if (cell == 0) continue
                    val list = byRow[row]
                    if (list.isNullOrEmpty()) {
                        views.setTextViewText(cell, "")
                        views.setInt(cell, "setBackgroundColor", COLOR_EMPTY)
                        continue
                    }
                    val first = list.first()
                    // 只在这门课的第一小节写文字，跨节的其他行保留纯色块。
                    val text = if (row == first.startSection) {
                        buildString {
                            append(if (first.online) "网课" else first.start)
                            if (first.location.isNotEmpty()) {
                                append('\n')
                                append(first.location.take(6))
                            }
                        }
                    } else {
                        ""
                    }
                    views.setTextViewText(cell, text)
                    views.setInt(cell, "setBackgroundColor", backgroundOf(first.color))
                    views.setTextColor(cell, textColorOf(first.color))
                }
            }
            return views
        }

        /** 背景压暗 12%，避免浅色课程在卡片上发白。 */
        private fun backgroundOf(color: Int): Int {
            val red = ((color shr 16) and 0xFF) * 88 / 100
            val green = ((color shr 8) and 0xFF) * 88 / 100
            val blue = (color and 0xFF) * 88 / 100
            return (0xFF shl 24) or (red shl 16) or (green shl 8) or blue
        }

        /** 按背景亮度选黑/白字，浅黄、浅绿也能看清。 */
        private fun textColorOf(color: Int): Int {
            val red = (color shr 16) and 0xFF
            val green = (color shr 8) and 0xFF
            val blue = color and 0xFF
            val luminance = (0.299 * red + 0.587 * green + 0.114 * blue) / 255.0
            return if (luminance > 0.62) 0xFF1D2330.toInt() else 0xFFFFFFFF.toInt()
        }
    }
}
