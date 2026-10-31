package com.njustschedule.njust_schedule.widget

import android.content.Context
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/** 一门课在小组件里的最小信息。 */
data class WidgetCourse(
    val title: String,
    val location: String,
    val teacher: String,
    val start: String,
    val end: String,
    val online: Boolean,
    val startMinutes: Int?,
    val endMinutes: Int?,
    val startSection: Int = 0,
    val sectionCount: Int = 1,
    val color: Int = 0xFF7C6BD6.toInt(),
) {
    /**
     * 楼栋前缀，用于判断两节课是否跨楼。
     *
     * 课表地点有 `三教 402`、`教三-201`、`IV-A410` 几种写法，统一取到能比较的
     * 前缀即可；取不到就退回整个地点，宁可误判跨楼也不漏判。
     */
    val building: String
        get() {
            val text = location.trim()
            if (text.isEmpty()) return ""
            val match = Regex("^(一教|二教|三教|四教|五教|实验楼|IV|III|II|I)").find(text)
            return match?.value
                ?: text.substringBefore(' ').substringBefore('-').substringBefore('楼')
        }
}

/** 某一天的课程。 */
data class WidgetDay(
    val date: String,
    val courses: List<WidgetCourse>,
)

/**
 * 小组件数据。
 *
 * [hasStartDate] 为 false 时说明用户还没设置开学日期，日期根本算不出来；
 * 这和「学期已结束」是两回事，文案要分开。
 */
data class WidgetData(
    val hasStartDate: Boolean,
    val term: String,
    val days: List<WidgetDay>,
) {
    fun coursesOn(date: String): List<WidgetCourse> =
        days.firstOrNull { it.date == date }?.courses ?: emptyList()

    /** 从 [after] 的次日开始，找最近一个有课的日期（最多看 7 天）。 */
    fun nextSchoolDay(after: String, limitDays: Int = 7): WidgetDay? {
        for (offset in 1..limitDays) {
            val date = WidgetDates.addDays(after, offset)
            val courses = coursesOn(date)
            if (courses.isNotEmpty()) return WidgetDay(date, courses)
        }
        return null
    }
}

/** 小组件读取入口：数据由 Flutter 写入 FlutterSharedPreferences。 */
object WidgetStore {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val PREFS_KEY = "flutter.widget_schedule_v1"

    fun load(context: Context): WidgetData? {
        val raw = context
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(PREFS_KEY, null)
            ?: return null
        return try {
            val root = JSONObject(raw)
            val daysJson = root.optJSONArray("days") ?: return WidgetData(
                hasStartDate = root.optBoolean("hasStartDate"),
                term = root.optString("term"),
                days = emptyList(),
            )
            val days = ArrayList<WidgetDay>(daysJson.length())
            for (index in 0 until daysJson.length()) {
                val day = daysJson.optJSONObject(index) ?: continue
                val date = day.optString("date")
                if (date.isEmpty()) continue
                val items = day.optJSONArray("courses") ?: continue
                val courses = ArrayList<WidgetCourse>(items.length())
                for (itemIndex in 0 until items.length()) {
                    val item = items.optJSONObject(itemIndex) ?: continue
                    courses.add(
                        WidgetCourse(
                            title = item.optString("title").ifEmpty { "未命名课程" },
                            location = item.optString("location"),
                            teacher = item.optString("teacher"),
                            start = item.optString("start"),
                            end = item.optString("end"),
                            online = item.optBoolean("online"),
                            startMinutes = WidgetDates.parseMinutes(item.optString("start")),
                            endMinutes = WidgetDates.parseMinutes(item.optString("end")),
                            startSection = item.optInt("startSection"),
                            sectionCount = item.optInt("sectionCount", 1),
                            color = item.optInt("color", 0xFF7C6BD6.toInt()),
                        ),
                    )
                }
                courses.sortBy { it.startMinutes ?: Int.MAX_VALUE }
                days.add(WidgetDay(date, courses))
            }
            WidgetData(
                hasStartDate = root.optBoolean("hasStartDate"),
                term = root.optString("term"),
                days = days,
            )
        } catch (_: Exception) {
            null
        }
    }
}

/** 日期与时刻的公共换算。 */
object WidgetDates {
    private val weekdays = arrayOf("周日", "周一", "周二", "周三", "周四", "周五", "周六")

    fun format(calendar: Calendar): String = String.format(
        Locale.US,
        "%04d-%02d-%02d",
        calendar.get(Calendar.YEAR),
        calendar.get(Calendar.MONTH) + 1,
        calendar.get(Calendar.DAY_OF_MONTH),
    )

    fun addDays(date: String, days: Int): String {
        val calendar = parse(date) ?: Calendar.getInstance()
        calendar.add(Calendar.DAY_OF_YEAR, days)
        return format(calendar)
    }

    fun weekdayOf(date: String): String {
        val calendar = parse(date) ?: return ""
        return weekdays[calendar.get(Calendar.DAY_OF_WEEK) - 1]
    }

    fun weekdayIndex(date: String): Int {
        val calendar = parse(date) ?: return 0
        return calendar.get(Calendar.DAY_OF_WEEK) - 1
    }

    fun isWeekend(date: String): Boolean {
        val index = weekdayIndex(date)
        return index == 0 || index == 6
    }

    /** 本周一；周日算上一周的周一，与课表的周次口径一致。 */
    fun mondayOf(date: String): String {
        val index = weekdayIndex(date)
        val offset = (index + 6) % 7
        return addDays(date, -offset)
    }

    fun daysBetween(from: String, to: String): Int {
        val start = parse(from) ?: return 0
        val end = parse(to) ?: return 0
        return ((end.timeInMillis - start.timeInMillis) / 86_400_000L).toInt()
    }

    fun parseMinutes(value: String): Int? {
        val parts = value.split(":")
        if (parts.size != 2) return null
        val hour = parts[0].toIntOrNull() ?: return null
        val minute = parts[1].toIntOrNull() ?: return null
        if (hour !in 0..23 || minute !in 0..59) return null
        return hour * 60 + minute
    }

    fun clock(minutes: Int): String =
        String.format(Locale.US, "%02d:%02d", minutes / 60, minutes % 60)

    /** 12:00 之前算上午，14:00 之前算中午，其余算下午。 */
    fun periodOf(minutes: Int): String = when {
        minutes < 12 * 60 -> "上午"
        minutes < 14 * 60 -> "中午"
        minutes < 18 * 60 -> "下午"
        else -> "晚上"
    }

    private fun parse(date: String): Calendar? {
        return try {
            val format = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val parsed = format.parse(date) ?: return null
            Calendar.getInstance().apply { time = parsed }
        } catch (_: Exception) {
            null
        }
    }
}
