package com.njustschedule.njust_schedule

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/**
 * 「今日课程 / 下一节课」桌面小组件。
 *
 * Dart 侧把未来几周的课程展开成「日期 → 当天课程」写进 FlutterSharedPreferences，
 * 这里只做三件事：读今天的条目、按当前时刻算正在上 / 下一节、在这些时刻到来时
 * 重新渲染。
 *
 * 刷新不靠 updatePeriodMillis（系统最小 30 分钟，课程切换会明显滞后），而是
 * 用 AlarmManager 精确预约到下一个「上课 / 下课」时刻；跨天再加一次 00:05 的
 * 刷新。Android 12+ 未授予精确闹钟权限时退化为 setAndAllowWhileIdle，最多
 * 延迟十几分钟，但不至于完全不刷新。
 */
class TodayScheduleWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
        scheduleNext(context)
    }

    override fun onEnabled(context: Context) {
        updateAll(context)
    }

    override fun onDisabled(context: Context) {
        cancelAlarm(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TICK) {
            updateAll(context)
        }
    }

    companion object {
        private const val ACTION_TICK = "com.njustschedule.njust_schedule.WIDGET_TICK"
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val PREFS_KEY = "flutter.widget_schedule_v1"
        private const val COLOR_BRAND = 0xFF7C6BD6.toInt()
        private const val COLOR_TITLE = 0xFF1D2330.toInt()
        private const val COLOR_SUB = 0xFF6B7280.toInt()

        private val WEEKDAYS = arrayOf("周日", "周一", "周二", "周三", "周四", "周五", "周六")

        /** Flutter 写入课表后调用，立即刷新所有正在显示的实例。 */
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, TodayScheduleWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return
            for (id in ids) {
                manager.updateAppWidget(id, buildViews(context))
            }
            scheduleNext(context)
        }

        private fun buildViews(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.today_widget)
            val calendar = Calendar.getInstance()
            val today = formatDate(calendar)
            val weekday = WEEKDAYS[calendar.get(Calendar.DAY_OF_WEEK) - 1]
            val nowMinutes = calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE)
            val snapshot = readSnapshot(context, today)
            val courses = snapshot.todayCourses

            views.setTextColor(R.id.widget_header, COLOR_BRAND)
            views.setTextColor(R.id.widget_primary, COLOR_TITLE)
            views.setTextColor(R.id.widget_secondary, COLOR_SUB)
            views.setTextColor(R.id.widget_tertiary, COLOR_BRAND)

            if (courses == null) {
                views.setTextViewText(R.id.widget_header, "梨课程 · $weekday")
                if (!snapshot.hasStartDate) {
                    // 日期算不出来，只能让用户去设置；这不是同步失败。
                    views.setTextViewText(R.id.widget_primary, "先设置开学日期")
                    views.setTextViewText(R.id.widget_secondary, "打开梨课程 → 设置学期开始日期")
                } else {
                    views.setTextViewText(R.id.widget_primary, "课表需要更新")
                    views.setTextViewText(R.id.widget_secondary, "打开梨课程同步一次即可显示")
                }
                views.setViewVisibility(R.id.widget_tertiary, View.GONE)
                return views
            }
            if (courses.isEmpty()) {
                views.setTextViewText(R.id.widget_header, "梨课程 · $weekday")
                views.setTextViewText(R.id.widget_primary, "今天没有课")
                views.setTextViewText(R.id.widget_secondary, "好好休息")
                views.setViewVisibility(R.id.widget_tertiary, View.GONE)
                return views
            }

            // 网课没有具体时刻，不参与「正在上 / 下一节」的计算。
            val timed = courses.filter {
                !it.online && it.startMinutes != null && it.endMinutes != null
            }
            val current = timed.firstOrNull {
                nowMinutes >= it.startMinutes!! && nowMinutes < it.endMinutes!!
            }
            val next = timed.firstOrNull { nowMinutes < it.startMinutes!! }

            when {
                current != null -> {
                    views.setTextViewText(R.id.widget_header, "梨课程 · $weekday · 正在上课")
                    views.setTextViewText(R.id.widget_primary, current.title)
                    views.setTextViewText(
                        R.id.widget_secondary,
                        buildString {
                            append(current.start)
                            append('-')
                            append(current.end)
                            if (current.location.isNotEmpty()) {
                                append(" · ")
                                append(current.location)
                            }
                        },
                    )
                    if (next != null) {
                        views.setTextViewText(R.id.widget_tertiary, "下一节 ${next.start} ${next.title}")
                        views.setViewVisibility(R.id.widget_tertiary, View.VISIBLE)
                    } else {
                        views.setViewVisibility(R.id.widget_tertiary, View.GONE)
                    }
                }

                next != null -> {
                    views.setTextViewText(R.id.widget_header, "梨课程 · $weekday")
                    views.setTextViewText(R.id.widget_primary, "下一节 ${next.start}")
                    views.setTextViewText(
                        R.id.widget_secondary,
                        buildString {
                            append(next.title)
                            if (next.location.isNotEmpty()) {
                                append(" · ")
                                append(next.location)
                            }
                        },
                    )
                    views.setTextViewText(
                        R.id.widget_tertiary,
                        countdownText(next.startMinutes!! - nowMinutes),
                    )
                    views.setViewVisibility(R.id.widget_tertiary, View.VISIBLE)
                }

                else -> {
                    views.setTextViewText(R.id.widget_header, "梨课程 · $weekday")
                    if (timed.isEmpty()) {
                        // 今天只有网课：没有时刻概念，直接列第一门。
                        views.setTextViewText(R.id.widget_primary, courses.first().title)
                        views.setTextViewText(R.id.widget_secondary, "网课")
                        views.setViewVisibility(R.id.widget_tertiary, View.GONE)
                    } else {
                        views.setTextViewText(R.id.widget_primary, "今天的课已结束")
                        views.setTextViewText(R.id.widget_secondary, "最后一节 ${timed.last().end} 结束")
                        views.setViewVisibility(R.id.widget_tertiary, View.GONE)
                    }
                }
            }
            return views
        }

        private fun countdownText(minutes: Int): String {
            if (minutes <= 0) return "马上上课"
            if (minutes < 60) return "距上课 $minutes 分钟"
            val hours = minutes / 60
            val rest = minutes % 60
            return if (rest == 0) "距上课 $hours 小时" else "距上课 $hours 小时 $rest 分"
        }

        /**
         * 读今天的课程。`todayCourses == null` 表示没有可用数据（从未同步、
         * JSON 损坏、或数据已经过期），空列表才是「今天没课」。
         */
        private fun readSnapshot(context: Context, today: String): WidgetSnapshot {
            val raw = context
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getString(PREFS_KEY, null)
                ?: return WidgetSnapshot(hasStartDate = false, todayCourses = null)
            return try {
                val root = JSONObject(raw)
                val hasStartDate = root.optBoolean("hasStartDate")
                val days = root.optJSONArray("days")
                    ?: return WidgetSnapshot(hasStartDate, todayCourses = null)
                var latestDate = ""
                for (i in 0 until days.length()) {
                    val day = days.optJSONObject(i) ?: continue
                    val date = day.optString("date")
                    if (date > latestDate) latestDate = date
                    if (date != today) continue
                    val items = day.optJSONArray("courses") ?: return WidgetSnapshot(
                        hasStartDate,
                        todayCourses = emptyList(),
                    )
                    val result = ArrayList<WidgetCourse>(items.length())
                    for (j in 0 until items.length()) {
                        val item = items.optJSONObject(j) ?: continue
                        result.add(
                            WidgetCourse(
                                title = item.optString("title"),
                                location = item.optString("location"),
                                teacher = item.optString("teacher"),
                                start = item.optString("start"),
                                end = item.optString("end"),
                                online = item.optBoolean("online"),
                                startMinutes = parseMinutes(item.optString("start")),
                                endMinutes = parseMinutes(item.optString("end")),
                            ),
                        )
                    }
                    return WidgetSnapshot(hasStartDate, todayCourses = result)
                }
                // 有数据但最新的日期都早于今天：App 太久没打开，别拿旧课表冒充今天。
                if (latestDate.isNotEmpty() && latestDate < today) {
                    WidgetSnapshot(hasStartDate, todayCourses = null)
                } else {
                    WidgetSnapshot(hasStartDate, todayCourses = emptyList())
                }
            } catch (_: Exception) {
                WidgetSnapshot(hasStartDate = false, todayCourses = null)
            }
        }

        private fun parseMinutes(value: String): Int? {
            val parts = value.split(":")
            if (parts.size != 2) return null
            val hour = parts[0].toIntOrNull() ?: return null
            val minute = parts[1].toIntOrNull() ?: return null
            if (hour !in 0..23 || minute !in 0..59) return null
            return hour * 60 + minute
        }

        private fun scheduleNext(context: Context) {
            val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val calendar = Calendar.getInstance()
            val today = formatDate(calendar)
            val nowMinutes = calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE)
            val courses = readSnapshot(context, today).todayCourses ?: emptyList()
            val nowMillis = calendar.timeInMillis

            var triggerAt: Long? = null
            for (course in courses) {
                if (course.online) continue
                for (minutes in listOf(course.startMinutes, course.endMinutes)) {
                    if (minutes == null || minutes <= nowMinutes) continue
                    val target = Calendar.getInstance().apply {
                        set(Calendar.HOUR_OF_DAY, minutes / 60)
                        set(Calendar.MINUTE, minutes % 60)
                        set(Calendar.SECOND, 0)
                        set(Calendar.MILLISECOND, 0)
                    }.timeInMillis
                    if (target > nowMillis && (triggerAt == null || target < triggerAt)) {
                        triggerAt = target
                    }
                }
            }

            // 跨天也要刷新：即使第二天没课，标题里的「今天 · 周三」也得变。
            val tomorrow = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_YEAR, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 5)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            val whenMillis = minOf(triggerAt ?: Long.MAX_VALUE, tomorrow)

            val pending = PendingIntent.getBroadcast(
                context,
                0,
                Intent(context, TodayScheduleWidgetProvider::class.java).setAction(ACTION_TICK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    !manager.canScheduleExactAlarms()
                ) {
                    manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
                } else {
                    manager.setExact(AlarmManager.RTC_WAKEUP, whenMillis, pending)
                }
            } catch (_: SecurityException) {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
            }
        }

        private fun cancelAlarm(context: Context) {
            val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pending = PendingIntent.getBroadcast(
                context,
                0,
                Intent(context, TodayScheduleWidgetProvider::class.java).setAction(ACTION_TICK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            manager.cancel(pending)
        }

        private fun formatDate(calendar: Calendar): String = String.format(
            Locale.US,
            "%04d-%02d-%02d",
            calendar.get(Calendar.YEAR),
            calendar.get(Calendar.MONTH) + 1,
            calendar.get(Calendar.DAY_OF_MONTH),
        )
    }
}

private data class WidgetCourse(
    val title: String,
    val location: String,
    val teacher: String,
    val start: String,
    val end: String,
    val online: Boolean,
    val startMinutes: Int?,
    val endMinutes: Int?,
)

private data class WidgetSnapshot(
    val hasStartDate: Boolean,
    val todayCourses: List<WidgetCourse>?,
)
