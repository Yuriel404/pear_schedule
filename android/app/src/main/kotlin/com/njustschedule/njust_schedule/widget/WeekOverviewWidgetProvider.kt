package com.njustschedule.njust_schedule.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/**
 * 4x4 周课程概览。
 *
 * 默认只展开今天与未来日期，过去日期折成一行摘要。使用纯静态 RemoteViews，
 * 避免部分第三方桌面无法添加集合型 AppWidget。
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
        WidgetScheduler.schedule(context)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) WeekWidgetStateStore.remove(context, id)
    }

    override fun onEnabled(context: Context) {
        WidgetUpdater.updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != null && supportedActions.contains(action)) {
            val appWidgetId = intent.getIntExtra(
                EXTRA_APPWIDGET_ID,
                AppWidgetManager.INVALID_APPWIDGET_ID,
            )
            if (appWidgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                val offset = when (action) {
                    ACTION_PREV_WEEK -> WeekWidgetStateStore.load(context, appWidgetId) - 1
                    ACTION_NEXT_WEEK -> WeekWidgetStateStore.load(context, appWidgetId) + 1
                    ACTION_CURRENT_WEEK -> 0
                    else -> WeekWidgetStateStore.load(context, appWidgetId)
                }.coerceIn(MIN_WEEK_OFFSET, MAX_WEEK_OFFSET)
                WeekWidgetStateStore.save(context, appWidgetId, offset)
                AppWidgetManager.getInstance(context).updateAppWidget(
                    appWidgetId,
                    buildViews(context, appWidgetId),
                )
                WidgetScheduler.schedule(context)
            }
            return
        }
        super.onReceive(context, intent)
    }

    companion object {
        const val EXTRA_APPWIDGET_ID =
            "com.njustschedule.njust_schedule.WEEK_EXTRA_APPWIDGET_ID"
        const val ACTION_PREV_WEEK =
            "com.njustschedule.njust_schedule.WEEK_ACTION_PREV"
        const val ACTION_NEXT_WEEK =
            "com.njustschedule.njust_schedule.WEEK_ACTION_NEXT"
        const val ACTION_CURRENT_WEEK =
            "com.njustschedule.njust_schedule.WEEK_ACTION_CURRENT"
        const val MIN_WEEK_OFFSET = -8
        const val MAX_WEEK_OFFSET = 8

        private val supportedActions = setOf(
            ACTION_PREV_WEEK,
            ACTION_NEXT_WEEK,
            ACTION_CURRENT_WEEK,
        )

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
        private val dayRowIds = intArrayOf(
            R.id.week_row_0,
            R.id.week_row_1,
            R.id.week_row_2,
            R.id.week_row_3,
            R.id.week_row_4,
            R.id.week_row_5,
            R.id.week_row_6,
        )

        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, WeekOverviewWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            for (id in ids) manager.updateAppWidget(id, buildViews(context, id))
        }

        fun buildViews(context: Context, appWidgetId: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_week)
            val data = WidgetStore.load(context)
            val today = WidgetDates.dateOf(System.currentTimeMillis())
            val currentMonday = WidgetDates.mondayOf(today)
            val offset = WeekWidgetStateStore.load(context, appWidgetId)
            val monday = WidgetDates.addDays(currentMonday, offset * 7)
            val sunday = WidgetDates.addDays(monday, 6)
            val brand = context.getColor(R.color.widget_brand)
            val secondary = context.getColor(R.color.widget_secondary)
            val todayIndex = WidgetDates.daysBetween(monday, today).coerceIn(0, 6)
            val visibleDayCount = if (offset == 0) {
                (7 - todayIndex).coerceAtLeast(1)
            } else {
                7
            }
            val courseTextSize = weekTextSizeSp(visibleDayCount)
            var courseCount = 0
            var foldedCount = 0
            val foldedLabels = mutableListOf<String>()

            views.setTextViewText(
                R.id.week_header,
                when {
                    data == null -> "尚未导入课程表"
                    !data.hasStartDate -> "先设置开学日期"
                    else -> {
                        val weekNumber = teachingWeekNumber(data.startDate, monday)
                        if (weekNumber == null) {
                            weekRange(monday, sunday)
                        } else {
                            "第${weekNumber}周  ${weekRange(monday, sunday)}"
                        }
                    }
                },
            )

            for (dayOffset in 0..6) {
                val date = WidgetDates.addDays(monday, dayOffset)
                val courses = data?.coursesOn(date).orEmpty()
                    .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
                courseCount += courses.size
                val foldPastDay = offset == 0 && dayOffset < todayIndex
                if (foldPastDay) {
                    foldedCount += courses.size
                    foldedLabels.add(WidgetDates.weekdayOf(date).removePrefix("周"))
                }
                views.setViewVisibility(
                    dayRowIds[dayOffset],
                    if (foldPastDay) View.GONE else View.VISIBLE,
                )
                views.setTextViewText(
                    dayLabelIds[dayOffset],
                    WidgetDates.weekdayOf(date).removePrefix("周"),
                )
                views.setTextColor(
                    dayLabelIds[dayOffset],
                    if (date == today) brand else secondary,
                )
                views.setTextViewText(dayTextIds[dayOffset], weekCoursesText(courses))
                views.setTextViewTextSize(
                    dayTextIds[dayOffset],
                    TypedValue.COMPLEX_UNIT_SP,
                    courseTextSize,
                )
            }

            val pastSummaryVisible =
                data != null &&
                    data.hasStartDate &&
                    offset == 0 &&
                    foldedLabels.isNotEmpty()
            views.setViewVisibility(
                R.id.week_past_summary,
                if (pastSummaryVisible) View.VISIBLE else View.GONE,
            )
            if (pastSummaryVisible) {
                views.setTextViewText(
                    R.id.week_past_summary,
                    foldedDaysText(foldedLabels, foldedCount),
                )
            }
            views.setTextViewText(
                R.id.week_summary,
                if (data == null || !data.hasStartDate) "" else "$courseCount 门课",
            )
            views.setViewVisibility(
                R.id.week_prev,
                if (offset > MIN_WEEK_OFFSET) View.VISIBLE else View.INVISIBLE,
            )
            views.setViewVisibility(
                R.id.week_next,
                if (offset < MAX_WEEK_OFFSET) View.VISIBLE else View.INVISIBLE,
            )
            views.setOnClickPendingIntent(
                R.id.week_prev,
                weekActionPendingIntent(context, appWidgetId, ACTION_PREV_WEEK, 1),
            )
            views.setOnClickPendingIntent(
                R.id.week_next,
                weekActionPendingIntent(context, appWidgetId, ACTION_NEXT_WEEK, 2),
            )
            views.setOnClickPendingIntent(
                R.id.week_header,
                weekActionPendingIntent(context, appWidgetId, ACTION_CURRENT_WEEK, 3),
            )
            views.setContentDescription(R.id.week_prev, "上一周")
            views.setContentDescription(R.id.week_next, "下一周")
            views.setContentDescription(
                R.id.week_header,
                "${weekOffsetTitle(offset)}，点击回到本周",
            )
            WidgetLaunch.apply(context, views)
            return views
        }

        private fun weekActionPendingIntent(
            context: Context,
            appWidgetId: Int,
            action: String,
            actionCode: Int,
        ): PendingIntent {
            val intent = Intent(context, WeekOverviewWidgetProvider::class.java).apply {
                this.action = action
                putExtra(EXTRA_APPWIDGET_ID, appWidgetId)
            }
            return PendingIntent.getBroadcast(
                context,
                appWidgetId * 10 + actionCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}

fun weekCoursesText(courses: List<WidgetCourse>): String =
    courses.joinToString("  /  ") { course ->
        listOf(
            course.timeRangeText.ifBlank {
                course.start.ifBlank { if (course.online) "线上" else "" }
            },
            course.title,
            if (course.location.isBlank() && course.online) "线上" else course.location,
        ).filter { it.isNotBlank() }.joinToString(" ")
    }

fun foldedDaysText(labels: List<String>, courseCount: Int): String {
    if (labels.isEmpty()) return ""
    val dayRange = if (labels.size == 1) {
        "周${labels.first()}"
    } else {
        "周${labels.first()}至周${labels.last()}"
    }
    return if (courseCount == 0) {
        "${dayRange}已折叠"
    } else {
        "${dayRange}已折叠，$courseCount 门课"
    }
}

fun weekOffsetTitle(offset: Int): String = when (offset) {
    0 -> "本周"
    -1 -> "上周"
    1 -> "下周"
    in Int.MIN_VALUE..-2 -> "${-offset}周前"
    else -> "${offset}周后"
}

fun weekRange(monday: String, sunday: String): String =
    "${monday.takeLast(5).replace('-', '/')}-${sunday.takeLast(5).replace('-', '/')}"

fun teachingWeekNumber(startDate: String, monday: String): Int? {
    if (startDate.isBlank() || monday.isBlank()) return null
    val days = WidgetDates.daysBetween(startDate, monday)
    if (days < 0) return null
    return days / 7 + 1
}

/**
 * 折叠的天数越多，展开行越高，字号才允许同步放大。
 *
 * 这是按展开天数取固定档位，不是 AutoSize：满周始终 9sp，周日单独展开时才
 * 使用大字号，避免为了塞下文字把内容缩到不可读。
 */
fun weekTextSizeSp(visibleDayCount: Int): Float = when (visibleDayCount.coerceIn(1, 7)) {
    1 -> 20f
    2 -> 18f
    3 -> 16f
    4 -> 14f
    5 -> 12f
    6 -> 10.5f
    else -> 9f
}

private object WeekWidgetStateStore {
    private const val PREFS_NAME = "widget_week_state"

    fun load(context: Context, appWidgetId: Int): Int {
        val value = context
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getInt(key(appWidgetId), 0)
        return value.coerceIn(
            WeekOverviewWidgetProvider.MIN_WEEK_OFFSET,
            WeekOverviewWidgetProvider.MAX_WEEK_OFFSET,
        )
    }

    fun save(context: Context, appWidgetId: Int, offset: Int) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putInt(key(appWidgetId), offset)
            .apply()
    }

    fun remove(context: Context, appWidgetId: Int) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .remove(key(appWidgetId))
            .apply()
    }

    private fun key(appWidgetId: Int): String = "week_offset_$appWidgetId"
}
