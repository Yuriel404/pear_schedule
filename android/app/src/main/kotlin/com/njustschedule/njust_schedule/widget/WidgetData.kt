package com.njustschedule.njust_schedule.widget

import android.content.Context
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * 一门已经归一化的小组件课程。
 *
 * [sectionStart] 与 [sectionEnd] 都是 0 基且首尾包含。跨节课程始终作为一个实体
 * 传入渲染层，周视图不再按小节复制它。
 */
data class WidgetCourse(
    val id: String = "",
    val title: String,
    val location: String,
    val teacher: String,
    val date: String = "",
    val start: String,
    val end: String,
    val online: Boolean,
    val startMinutes: Int?,
    val endMinutes: Int?,
    val startSection: Int = 0,
    val sectionCount: Int = 1,
    val color: Int = 0xFF7C6BD6.toInt(),
    val startAt: Long = 0L,
    val endAt: Long = 0L,
    val sectionEnd: Int = -1,
    val mergedFromIds: List<String> = emptyList(),
) {
    val endSection: Int
        get() = if (sectionEnd >= startSection) {
            sectionEnd
        } else {
            startSection + sectionCount.coerceAtLeast(1) - 1
        }

    val stableId: String
        get() = id.ifBlank { "$date|$startSection|$startAt|$title" }

    val timeRangeText: String
        get() = if (start.isBlank() || end.isBlank()) "" else "$start-$end"

    val sectionRangeText: String
        get() {
            val first = startSection + 1
            val last = endSection + 1
            return if (first == last) "第${first}节" else "第${first}-${last}节"
        }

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

    fun mergedWith(next: WidgetCourse): WidgetCourse {
        val ids = buildList {
            addAll(mergedFromIds.ifEmpty { listOf(stableId) })
            addAll(next.mergedFromIds.ifEmpty { listOf(next.stableId) })
        }.distinct()
        return copy(
            id = stableId,
            start = start,
            end = next.end,
            startMinutes = startMinutes ?: next.startMinutes,
            endMinutes = next.endMinutes ?: endMinutes,
            startAt = minOf(startAt, next.startAt),
            endAt = maxOf(endAt, next.endAt),
            sectionEnd = maxOf(endSection, next.endSection),
            sectionCount = maxOf(endSection, next.endSection) - startSection + 1,
            mergedFromIds = ids,
        )
    }
}

/** 某一天的课程。 */
data class WidgetDay(
    val date: String,
    val courses: List<WidgetCourse>,
)

/**
 * 一场已经归一化的考试。
 *
 * 由 Flutter 侧 `TodayWidgetSync` 写入，起止时刻是毫秒时间戳：原生侧要靠它
 * 在后台算「考前 N 天 / 60 / 30 / 15 分钟」的提醒时刻，以及渲染今日考试行。
 * 时间解析不出来的考试在上游就被跳过了，这里不会有 [startAt] 为 0 的条目。
 */
data class WidgetExam(
    val id: String = "",
    val title: String,
    val date: String,
    val start: String,
    val end: String,
    val startAt: Long,
    val endAt: Long,
    val room: String = "",
    val seat: String = "",
    val teacher: String = "",
) {
    val stableId: String
        get() = id.ifBlank { "$date|$startAt|$title" }

    val timeRangeText: String
        get() = if (start.isBlank() || end.isBlank()) "" else "$start-$end"

    /** 考场与座位合成一行；座位号常常不填，单独显示会留下孤零零的数字。 */
    val locationText: String
        get() = when {
            room.isNotBlank() && seat.isNotBlank() -> "$room $seat"
            room.isNotBlank() -> room
            seat.isNotBlank() -> seat
            else -> ""
        }
}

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
    val startDate: String = "",
    val exams: List<WidgetExam> = emptyList(),
) {
    fun coursesOn(date: String): List<WidgetCourse> =
        days.firstOrNull { it.date == date }?.courses.orEmpty()

    fun allCourses(): List<WidgetCourse> = days.flatMap { it.courses }

    /** 某一天的考试，按开考时刻排序。 */
    fun examsOn(date: String): List<WidgetExam> =
        exams.filter { it.date == date && it.startAt > 0L }
            .sortedBy { it.startAt }

    /** 还没开考的考试，按开考时刻排序（用来算下一次提醒与「下一场」）。 */
    fun upcomingExams(now: Long): List<WidgetExam> =
        exams.filter { it.startAt > now }
            .sortedBy { it.startAt }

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
                exams = parseExams(root),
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
                    val title = item.optString("title").ifBlank { "未命名课程" }
                    val start = item.optString("start")
                    val end = item.optString("end")
                    val startMinutes = WidgetDates.parseMinutes(start)
                    val endMinutes = WidgetDates.parseMinutes(end)
                    val startSection = item.optInt("startSection")
                    val sectionCount = item.optInt("sectionCount", 1).coerceAtLeast(1)
                    val startAt = startMinutes?.let { WidgetDates.atMinutes(date, it) } ?: 0L
                    val endAt = endMinutes?.let { WidgetDates.atMinutes(date, it) } ?: 0L
                    courses.add(
                        WidgetCourse(
                            id = item.optString("id").ifBlank {
                                "$date|$startSection|$title"
                            },
                            title = title,
                            location = item.optString("location"),
                            teacher = item.optString("teacher"),
                            date = date,
                            start = start,
                            end = end,
                            online = item.optBoolean("online"),
                            startMinutes = startMinutes,
                            endMinutes = endMinutes,
                            startSection = startSection,
                            sectionCount = sectionCount,
                            color = item.optInt("color", 0xFF7C6BD6.toInt()),
                            startAt = startAt,
                            endAt = endAt,
                            sectionEnd = startSection + sectionCount - 1,
                        ),
                    )
                }
                days.add(WidgetDay(date, mergeContinuousSessions(courses)))
            }
            WidgetData(
                hasStartDate = root.optBoolean("hasStartDate"),
                term = root.optString("term"),
                days = days,
                startDate = root.optString("startDate"),
                exams = parseExams(root),
            )
        } catch (_: Exception) {
            null
        }
    }

    /**
     * 考试数组解析。旧存档没有这个字段时返回空列表，所有消费者都按「没有考试」
     * 处理，不影响课程相关的任何行为。
     */
    private fun parseExams(root: JSONObject): List<WidgetExam> {
        val array = root.optJSONArray("exams") ?: return emptyList()
        val result = ArrayList<WidgetExam>(array.length())
        for (index in 0 until array.length()) {
            val item = array.optJSONObject(index) ?: continue
            val startAt = item.optLong("startAt", 0L)
            val endAt = item.optLong("endAt", 0L)
            val date = item.optString("date")
            if (date.isEmpty() || startAt <= 0L || endAt <= startAt) continue
            result.add(
                WidgetExam(
                    id = item.optString("id"),
                    title = item.optString("title").ifBlank { "考试" },
                    date = date,
                    start = item.optString("start"),
                    end = item.optString("end"),
                    startAt = startAt,
                    endAt = endAt,
                    room = item.optString("room"),
                    seat = item.optString("seat"),
                    teacher = item.optString("teacher"),
                ),
            )
        }
        return result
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

    fun dateOf(nowMillis: Long): String = format(
        Calendar.getInstance().apply { timeInMillis = nowMillis },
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

    fun atMinutes(date: String, minutes: Int): Long {
        val calendar = parse(date) ?: return 0L
        calendar.set(Calendar.HOUR_OF_DAY, minutes / 60)
        calendar.set(Calendar.MINUTE, minutes % 60)
        calendar.set(Calendar.SECOND, 0)
        calendar.set(Calendar.MILLISECOND, 0)
        return calendar.timeInMillis
    }

    fun tomorrowBoundary(nowMillis: Long): Long {
        val calendar = Calendar.getInstance().apply {
            timeInMillis = nowMillis
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 5)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        return calendar.timeInMillis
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
            Calendar.getInstance().apply {
                time = parsed
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
        } catch (_: Exception) {
            null
        }
    }
}
