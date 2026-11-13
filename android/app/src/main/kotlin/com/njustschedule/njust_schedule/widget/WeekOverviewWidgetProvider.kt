package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R
import java.util.Calendar

/**
 * 4x4 周课表：周一到周日 × 5 个大节。
 *
 * 旧版把 13 个小节全部画成 13 行，默认尺寸下每行只有十几 dp，文字实际不可读。
 * 现在按大节聚合：1-2、3-4、5-6、7-8、9 节以后各占一行，既保留课程位置，
 * 又能在格子里放下课程名与教室。同格多门课时显示首门课和「+N」。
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
        private const val ROW_COUNT = 5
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
            val brand = context.getColor(R.color.widget_brand)
            val secondary = context.getColor(R.color.widget_secondary)
            val empty = context.getColor(R.color.widget_empty_cell)
            val monday = WidgetDates.mondayOf(today)
            val weekCourses = mutableListOf<WidgetCourse>()
            views.setTextViewText(
                R.id.week_header,
                when {
                    data == null -> "尚未导入课程表"
                    !data.hasStartDate -> "先设置开学日期"
                    else -> "本周课表"
                },
            )

            for (col in 0..6) {
                val date = WidgetDates.addDays(monday, col)
                views.setTextViewText(
                    headIds[col],
                    WidgetDates.weekdayOf(date).removePrefix("周"),
                )
                views.setTextColor(
                    headIds[col],
                    if (date == today) brand else secondary,
                )

                val byRow = arrayOfNulls<MutableList<WidgetCourse>>(ROW_COUNT)
                for (course in data?.coursesOn(date).orEmpty()) {
                    weekCourses.add(course)
                    val startRow = bigSectionRow(course.startSection)
                    val endSection =
                        course.startSection + course.sectionCount.coerceAtLeast(1) - 1
                    val endRow = bigSectionRow(endSection)
                    for (row in startRow..endRow) {
                        byRow[row] = (byRow[row] ?: mutableListOf()).also {
                            it.add(course)
                        }
                    }
                }

                for (row in 0 until ROW_COUNT) {
                    val cell = context.resources.getIdentifier(
                        "week_cell_${row}_$col",
                        "id",
                        context.packageName,
                    )
                    if (cell == 0) continue
                    val list = byRow[row]
                    if (list.isNullOrEmpty()) {
                        views.setTextViewText(cell, "")
                        views.setInt(cell, "setBackgroundColor", empty)
                        continue
                    }
                    val first = list.first()
                    val text = if (row == bigSectionRow(first.startSection)) {
                        buildString {
                            append(first.title.take(7))
                            if (list.size > 1) append(" +${list.size - 1}")
                            if (first.location.isNotEmpty()) {
                                append('\n')
                                append(first.location.take(7))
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

            val uniqueCourses = weekCourses.map { it.title }.distinct().size
            views.setTextViewText(
                R.id.week_summary,
                if (data == null || !data.hasStartDate) "" else "共 $uniqueCourses 门",
            )
            WidgetLaunch.apply(context, views)
            return views
        }

        /** 1-2、3-4、5-6、7-8、9 节以后分别映射到五行。 */
        private fun bigSectionRow(section: Int): Int = when (section.coerceAtLeast(0)) {
            0, 1 -> 0
            2, 3 -> 1
            4, 5 -> 2
            6, 7 -> 3
            else -> 4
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
