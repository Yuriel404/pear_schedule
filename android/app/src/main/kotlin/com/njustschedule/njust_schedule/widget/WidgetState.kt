package com.njustschedule.njust_schedule.widget

import android.content.Context
import java.util.Calendar

enum class WidgetMode {
    FOCUS_NEXT,
    FOCUS_NEAR_END,
    FREE,
}

data class WidgetConfig(
    val preClassThresholdMin: Int = 25,
    val nearEndThresholdMin: Int = 10,
    val nearEndNotifyEnabled: Boolean = false,
    val nearEndGapThresholdMin: Int = 15,
)

data class WidgetPrimary(
    val label: String,
    val title: String,
    val subtitle: String = "",
    val countdownText: String = "",
    val timeRangeText: String = "",
    val sectionRangeText: String = "",
)

data class WidgetSecondary(
    val title: String,
    val startTimeText: String,
    val location: String = "",
)

data class WidgetState(
    val mode: WidgetMode,
    val primary: WidgetPrimary,
    val secondary: List<WidgetSecondary> = emptyList(),
    val secondaryLabel: String = "随后",
    val nextRefreshAt: List<Long> = emptyList(),
    val focusCourseId: String? = null,
)

enum class CourseReminderKind {
    PRE_CLASS,
    NEAR_END,
}

data class CourseReminderDecision(
    val kind: CourseReminderKind,
    val course: WidgetCourse,
    val nextCourse: WidgetCourse?,
    val dedupKey: String,
    val suppressPreClassKey: String? = null,
)

/**
 * 合并同一天、同课程、同教室的连续节次。
 *
 * [maxBreakMinutes] 是学校两小节之间允许的课间间隔。已有的整块课程会原样保留；
 * 如果上游错误地把跨节课程拆成多条，这里会在进入渲染层前重新合并。
 */
fun mergeContinuousSessions(
    rawSessions: List<WidgetCourse>,
    maxBreakMinutes: Int = 10,
): List<WidgetCourse> {
    if (rawSessions.isEmpty()) return emptyList()
    val maxBreakMillis = maxBreakMinutes.coerceAtLeast(0) * 60_000L
    return rawSessions
        .groupBy { listOf(it.date, it.title.trim(), it.location.trim()) }
        .values
        .flatMap { group ->
            val sorted = group.sortedWith(
                compareBy<WidgetCourse>(
                    { it.startSection },
                    { it.startAt },
                    { it.endSection },
                ),
            )
            val merged = mutableListOf<WidgetCourse>()
            for (course in sorted) {
                val previous = merged.lastOrNull()
                if (previous != null && canMerge(previous, course, maxBreakMillis)) {
                    merged[merged.lastIndex] = previous.mergedWith(course)
                } else {
                    merged.add(course)
                }
            }
            merged
        }
        .sortedWith(compareBy<WidgetCourse>({ it.date }, { it.startAt }, { it.startSection }))
}

private fun canMerge(
    current: WidgetCourse,
    next: WidgetCourse,
    maxBreakMillis: Long,
): Boolean {
    if (current.date != next.date) return false
    if (current.title.trim() != next.title.trim()) return false
    if (current.location.trim() != next.location.trim()) return false
    if (next.startSection != current.endSection + 1) return false
    if (current.endAt <= 0L || next.startAt <= 0L) return true
    val gap = next.startAt - current.endAt
    return gap in 0L..maxBreakMillis
}

/**
 * 小组件纯状态机。布局层不得再自行判断“现在该显示什么”。
 */
fun computeWidgetState(
    now: Long,
    courses: List<WidgetCourse>,
    config: WidgetConfig,
    todayDate: String = WidgetDates.dateOf(now),
): WidgetState {
    val refreshPoints = refreshPoints(now, courses, config, todayDate)
    val todayTimed = courses
        .filter {
            it.date == todayDate &&
                !it.online &&
                it.startAt > 0L &&
                it.endAt > it.startAt
        }
        .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
    val current = todayTimed.filter { now >= it.startAt && now < it.endAt }
    val upcoming = todayTimed.filter { now < it.startAt }
    val next = upcoming.firstOrNull()

    if (current.size > 1) {
        return WidgetState(
            mode = WidgetMode.FREE,
            primary = WidgetPrimary(
                label = "课程安排",
                title = "课程时间冲突",
                subtitle = current.joinToString(" / ") { it.title },
                countdownText = "请在梨课程中确认",
                timeRangeText = "${current.first().timeRangeText}  ${locationOf(current.first())}",
            ),
            secondary = upcoming.take(2).map(::secondaryOf),
            nextRefreshAt = refreshPoints,
        )
    }

    val active = current.firstOrNull()
    if (active != null) {
        val remainingMillis = active.endAt - now
        val nextGapMillis = next?.let { it.startAt - active.endAt }
        val nearEndGapSatisfied =
            nextGapMillis != null && nextGapMillis <= config.nearEndGapThresholdMin * 60_000L
        val nearEndTriggered =
            remainingMillis <= config.nearEndThresholdMin * 60_000L &&
                (config.nearEndNotifyEnabled || nearEndGapSatisfied)
        if (nearEndTriggered) {
            return WidgetState(
                mode = WidgetMode.FOCUS_NEAR_END,
                primary = WidgetPrimary(
                    label = "即将下课",
                    title = active.title,
                    subtitle = locationOf(active),
                    countdownText = WidgetCountdown.toEnd(active.endAt, now),
                    timeRangeText = active.timeRangeText,
                    sectionRangeText = active.sectionRangeText,
                ),
                secondary = upcoming.take(2).map(::secondaryOf),
                nextRefreshAt = refreshPoints,
                focusCourseId = active.stableId,
            )
        }
    }

    if (next != null) {
        return WidgetState(
            mode = WidgetMode.FOCUS_NEXT,
            primary = WidgetPrimary(
                label = "下一节",
                title = next.title,
                subtitle = locationOf(next),
                countdownText = WidgetCountdown.toStart(next.startAt, now),
                timeRangeText = next.timeRangeText,
                sectionRangeText = next.sectionRangeText,
            ),
            secondary = upcoming
                .dropWhile { it.stableId == next.stableId }
                .take(2)
                .map(::secondaryOf),
            nextRefreshAt = refreshPoints,
            focusCourseId = next.stableId,
        )
    }

    val hadTodayCourse = courses.any { it.date == todayDate }
    val tomorrowDate = WidgetDates.addDays(todayDate, 1)
    val tomorrowCourses = courses
        .filter { it.date == tomorrowDate }
        .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
    val tomorrowFirst = tomorrowCourses.firstOrNull()
    val freeTitle = if (hadTodayCourse || active != null) "今日课程已结束" else "今日无课"
    val tomorrowStart = tomorrowFirst?.start?.ifBlank { "线上" }.orEmpty()
    val freeCountdown = if (tomorrowFirst == null) {
        "明天暂无课程"
    } else {
        "明天 $tomorrowStart"
    }
    val freeSubtitle = if (tomorrowFirst == null) {
        "可以安心安排其他任务"
    } else {
        "${tomorrowFirst.title}  ${locationOf(tomorrowFirst)}"
    }
    return WidgetState(
        mode = WidgetMode.FREE,
        primary = WidgetPrimary(
            label = "今天",
            title = freeTitle,
            subtitle = freeSubtitle,
            countdownText = freeCountdown,
            timeRangeText = tomorrowFirst?.timeRangeText.orEmpty(),
            sectionRangeText = tomorrowFirst?.sectionRangeText.orEmpty(),
        ),
        secondary = tomorrowCourses
            .take(2)
            .map(::secondaryOf)
            .ifEmpty {
                listOf(
                    WidgetSecondary(
                        title = "明日暂无课程",
                        startTimeText = "",
                    ),
                )
            },
        secondaryLabel = "明天",
        nextRefreshAt = refreshPoints,
    )
}

/**
 * 通知纯判定。课程进行中的普通时段返回 null。
 */
fun computeCourseReminder(
    now: Long,
    courses: List<WidgetCourse>,
    config: WidgetConfig,
    todayDate: String = WidgetDates.dateOf(now),
): CourseReminderDecision? {
    val today = courses
        .filter {
            it.date == todayDate &&
                !it.online &&
                it.startAt > 0L &&
                it.endAt > it.startAt
        }
        .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
    val current = today.filter { now >= it.startAt && now < it.endAt }
    val next = today.firstOrNull { now < it.startAt }
    if (current.size == 1) {
        val active = current.first()
        val remaining = active.endAt - now
        val nextGap = next?.let { it.startAt - active.endAt }
        val nearEndGapSatisfied =
            nextGap != null && nextGap <= config.nearEndGapThresholdMin * 60_000L
        if (remaining <= config.nearEndThresholdMin * 60_000L &&
            (config.nearEndNotifyEnabled || nearEndGapSatisfied)
        ) {
            return CourseReminderDecision(
                kind = CourseReminderKind.NEAR_END,
                course = active,
                nextCourse = next,
                dedupKey = courseReminderDedupKey(active, CourseReminderKind.NEAR_END),
                suppressPreClassKey = next
                    ?.takeIf { nearEndGapSatisfied }
                    ?.let { courseReminderDedupKey(it, CourseReminderKind.PRE_CLASS) },
            )
        }
        return null
    }
    if (current.size > 1 || next == null) return null
    if (next.startAt - now > config.preClassThresholdMin * 60_000L) return null
    return CourseReminderDecision(
        kind = CourseReminderKind.PRE_CLASS,
        course = next,
        nextCourse = null,
        dedupKey = courseReminderDedupKey(next, CourseReminderKind.PRE_CLASS),
    )
}

fun courseReminderDedupKey(course: WidgetCourse, kind: CourseReminderKind): String =
    "${course.stableId}|$kind|${course.startAt}"

object WidgetStateResolver {
    fun resolve(
        data: WidgetData?,
        config: WidgetConfig = WidgetConfig(),
        now: Long = System.currentTimeMillis(),
    ): WidgetState {
        if (data == null) {
            return setupState("尚未导入课程表", "打开梨课程同步课表")
        }
        if (!data.hasStartDate) {
            return setupState("先设置开学日期", "打开梨课程完成学期设置")
        }
        return computeWidgetState(now, data.allCourses(), config)
    }

    fun resolve(
        context: Context,
        calendar: Calendar = Calendar.getInstance(),
    ): WidgetState = resolve(
        data = WidgetStore.load(context),
        config = WidgetConfigStore.load(context),
        now = calendar.timeInMillis,
    )

    private fun setupState(title: String, subtitle: String) = WidgetState(
        mode = WidgetMode.FREE,
        primary = WidgetPrimary(
            label = "等待数据",
            title = title,
            subtitle = subtitle,
        ),
        secondaryLabel = "提示",
        nextRefreshAt = listOf(WidgetDates.tomorrowBoundary(System.currentTimeMillis())),
    )
}

object WidgetConfigStore {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val LEAD_KEY = "flutter.course_reminder_lead_minutes"
    private const val NEAR_END_KEY = "flutter.course_near_end_notification_enabled"

    fun load(context: Context): WidgetConfig {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return WidgetConfig(
            preClassThresholdMin = prefs.getString(LEAD_KEY, null)
                ?.toIntOrNull()
                ?.coerceIn(10, 60)
                ?: 25,
            nearEndNotifyEnabled = prefs.getBoolean(NEAR_END_KEY, false),
        )
    }
}

object WidgetCountdown {
    fun toStart(target: Long, now: Long): String {
        val minutes = ceilMinutes(target - now)
        return when {
            minutes <= 1 -> "即将开始"
            minutes < 60 -> "${minutes}分钟后"
            else -> {
                val hours = minutes / 60
                val rest = minutes % 60
                if (rest == 0) "${hours}小时后" else "${hours}小时${rest}分钟后"
            }
        }
    }

    fun toEnd(target: Long, now: Long): String {
        val minutes = ceilMinutes(target - now)
        return if (minutes <= 1) "即将下课" else "还有${minutes}分钟下课"
    }

    private fun ceilMinutes(durationMillis: Long): Int {
        if (durationMillis <= 0L) return 0
        return ((durationMillis + 59_999L) / 60_000L).toInt()
    }
}

private fun secondaryOf(course: WidgetCourse) = WidgetSecondary(
    title = course.title,
    startTimeText = course.start.ifBlank { "线上" },
    location = locationOf(course),
)

private fun locationOf(course: WidgetCourse): String = when {
    course.location.isNotBlank() -> course.location
    course.online -> "线上"
    else -> "地点待定"
}

private fun refreshPoints(
    now: Long,
    courses: List<WidgetCourse>,
    config: WidgetConfig,
    todayDate: String,
): List<Long> {
    val tomorrowDate = WidgetDates.addDays(todayDate, 1)
    val nearEndMillis = config.nearEndThresholdMin.coerceAtLeast(1) * 60_000L
    val nearEndGapMillis = config.nearEndGapThresholdMin.coerceAtLeast(0) * 60_000L
    val preClassMillis = config.preClassThresholdMin.coerceIn(10, 60) * 60_000L
    val points = linkedSetOf<Long>()
    val relevant = courses
        .filter { it.date == todayDate || it.date == tomorrowDate }
        .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
    for ((index, course) in relevant.withIndex()) {
        if (course.startAt <= 0L || course.endAt <= course.startAt) continue
        points.add(course.startAt - preClassMillis)
        points.add(course.startAt)
        points.add(course.endAt)
        val next = relevant.drop(index + 1).firstOrNull { it.date == course.date }
        val hasImmediateNext =
            next != null && next.startAt - course.endAt <= nearEndGapMillis
        if (config.nearEndNotifyEnabled || hasImmediateNext) {
            points.add(course.endAt - nearEndMillis)
        }
    }
    points.add(WidgetDates.tomorrowBoundary(now))
    return points
        .filter { it > now }
        .sorted()
        .take(24)
}
