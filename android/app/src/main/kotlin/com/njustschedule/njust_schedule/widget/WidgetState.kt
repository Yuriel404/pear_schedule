package com.njustschedule.njust_schedule.widget

import android.content.Context
import java.util.Calendar

enum class WidgetMode {
    FOCUS_NEXT,

    /// 今天最后一节课正在上：没有"下一节"可显示，也不能说"今日课程已结束"。
    FOCUS_CURRENT,
    FOCUS_NEAR_END,
    FREE,
}

/** 桌面小组件倒计时的呈现方式，与 Flutter 侧 `WidgetCountdownStyle` 一一对应。 */
enum class WidgetCountdownStyle {
    /** 只由状态标签表达临近，不显示任何时间数字（默认）。 */
    OFF,

    /** 桌面进程自走的秒级数字，格式交给 `Chronometer` 默认的 `MM:SS`。 */
    CLOCK,

    /** 桌面进程自走的秒级数字，外面套一层用户自定义格式串。 */
    CUSTOM;

    companion object {
        fun fromStorage(raw: String?): WidgetCountdownStyle = when (raw) {
            "clock" -> CLOCK
            "custom" -> CUSTOM
            else -> OFF
        }
    }
}

data class WidgetConfig(
    val preClassThresholdMin: Int = 25,
    val nearEndThresholdMin: Int = 10,
    val nearEndNotifyEnabled: Boolean = false,
    val nearEndGapThresholdMin: Int = 15,
    val countdownStyle: WidgetCountdownStyle = WidgetCountdownStyle.OFF,
    val countdownFormat: String = "",
)

data class WidgetPrimary(
    val label: String,
    val title: String,
    val subtitle: String = "",
    /** 焦点课程的存档色；为 0 时由绑定层退回品牌色。 */
    val color: Int = 0,
    /** 刷新时刻的固定文案；只在没有可用计时目标时显示的兜底。 */
    val countdownText: String = "",
    val timeRangeText: String = "",
    val sectionRangeText: String = "",
    /**
     * 计时目标时刻（毫秒时间戳）。非 0 时绑定层可交给 `Chronometer` 自己走秒，
     * 不依赖后台刷新；为 0 表示没有可倒计时的目标。
     */
    val countdownTargetAt: Long = 0L,
)

data class WidgetSecondary(
    val title: String,
    val startTimeText: String,
    /** 下课时间；为空的课程（线上/无固定时段）不显示。 */
    val endTimeText: String = "",
    val location: String = "",
    /** 课程存档色，明日列表的色条用它；为 0 时用默认色。 */
    val color: Int = 0,
)

/// 今日课程列表里的一行（时间轴形式）。
data class WidgetTodayRow(
    /// 开始时刻，如 `08:00`。
    val startText: String,
    /// 结束时刻，如 `09:40`。
    val endText: String,
    val title: String,
    val location: String = "",
    /// 这一节正在上：渲染时高亮。
    val isNow: Boolean = false,
    /// 已经上完：渲染时淡化，但仍然列出来（用户要「今日全部课程」）。
    val isPast: Boolean = false,
    /// 课程存档色，时间轴上的色条用它。
    val color: Int = 0,
)

data class WidgetState(
    val mode: WidgetMode,
    val primary: WidgetPrimary,
    val secondary: List<WidgetSecondary> = emptyList(),
    val secondaryLabel: String = "随后",
    val nextRefreshAt: List<Long> = emptyList(),
    val focusCourseId: String? = null,
    val countdownStyle: WidgetCountdownStyle = WidgetCountdownStyle.OFF,
    val countdownFormat: String = "",
    /// 头部日期，形如 `11/17 周二`。
    val dateLabel: String = "",
    /// 教学周，形如 `第12周`；学期未开始时为空。
    val weekLabel: String = "",
    /// 今日全部课程，按开始时间排序；「今日」小组件按它画时间轴。
    val todayRows: List<WidgetTodayRow> = emptyList(),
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
    val focus = computeFocusState(now, courses, config, todayDate)
    // 头部日期与全天时间轴和「焦点是哪一节」无关：无论当前显示下一节、正在上
    // 还是今日已结束，列表都要完整。所以统一在这一层补齐，避免 6 个 return
    // 分支各写一遍、漏掉一个就出现空列表。
    return focus.copy(
        dateLabel = "${monthDayOf(todayDate)} ${WidgetDates.weekdayOf(todayDate)}".trim(),
        todayRows = todayRowsOf(now, courses, todayDate),
    )
}

/// 今天要显示的课程行，按开始时间排序。
///
/// 已上完的课程保留（[WidgetTodayRow.isPast]），用户要的是「今日全部课程」，
/// 而不是「剩余课程」——少了一行会让人以为课表被动过。
private fun todayRowsOf(
    now: Long,
    courses: List<WidgetCourse>,
    todayDate: String,
): List<WidgetTodayRow> = courses
    .filter {
        it.date == todayDate &&
            !it.online &&
            it.startAt > 0L &&
            it.endAt > it.startAt
    }
    .sortedWith(compareBy<WidgetCourse>({ it.startAt }, { it.startSection }))
    .map { course ->
        WidgetTodayRow(
            startText = clockOf(course.startAt),
            endText = clockOf(course.endAt),
            title = course.title,
            location = locationOf(course),
            isNow = now >= course.startAt && now < course.endAt,
            isPast = now >= course.endAt,
            color = course.color,
        )
    }

private fun clockOf(millis: Long): String {
    val calendar = Calendar.getInstance().apply { timeInMillis = millis }
    return String.format(
        java.util.Locale.US,
        "%02d:%02d",
        calendar.get(Calendar.HOUR_OF_DAY),
        calendar.get(Calendar.MINUTE),
    )
}

/// `2026-11-17` → `11/17`；格式不认识时原样返回，宁可显示长日期也不留空。
private fun monthDayOf(date: String): String {
    val parts = date.split("-")
    return if (parts.size >= 3) "${parts[1]}/${parts[2]}" else date
}

/// 焦点计算本体：决定显示下一节 / 正在上 / 即将下课 / 今日已结束。
private fun computeFocusState(
    now: Long,
    courses: List<WidgetCourse>,
    config: WidgetConfig,
    todayDate: String,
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
                    color = active.color,
                    // 分钟数会被系统刷新延迟拉长成假消息，交给 Chronometer 自己走秒。
                    countdownText = "",
                    countdownTargetAt = active.endAt,
                    timeRangeText = active.timeRangeText,
                    sectionRangeText = active.sectionRangeText,
                ),
                secondary = upcoming.take(2).map(::secondaryOf),
                nextRefreshAt = refreshPoints,
                focusCourseId = active.stableId,
            )
        }

        // 今天最后一节正在上：既没到下课前窗口，也没有"下一节"可换。
        // 这里必须显式返回，否则会掉到最底下的 FREE 分支，文案变成
        // 「今日课程已结束」——课明明还在上。
        if (next == null) {
            // 最后一节没有"下一节"可衔接，所以 nearEndTriggered 默认不会成立；
            // 但临近下课时标签仍该是「即将下课」，比「上课中」有信息量。
            // 只改 widget 文案，不影响下课提醒通知的开关语义。
            val nearingEnd = remainingMillis <= config.nearEndThresholdMin * 60_000L
            return WidgetState(
                mode = WidgetMode.FOCUS_CURRENT,
                primary = WidgetPrimary(
                    label = if (nearingEnd) "即将下课" else "上课中",
                    title = active.title,
                    subtitle = locationOf(active),
                    color = active.color,
                    countdownText = "",
                    countdownTargetAt = active.endAt,
                    timeRangeText = active.timeRangeText,
                    sectionRangeText = active.sectionRangeText,
                ),
                nextRefreshAt = refreshPoints,
                focusCourseId = active.stableId,
            )
        }
    }

    if (next != null) {
        // 窗口起点与 refreshPoints 里的 `startAt - preClass` 完全重合，所以标签一
        // 换就换对，不存在"显示即将上课但其实还早"的空窗。
        val inPreClassWindow =
            next.startAt - now <= config.preClassThresholdMin.coerceIn(10, 60) * 60_000L
        return WidgetState(
            mode = WidgetMode.FOCUS_NEXT,
            primary = WidgetPrimary(
                label = if (inPreClassWindow) "即将上课" else "下一节",
                title = next.title,
                subtitle = locationOf(next),
                color = next.color,
                countdownText = "",
                countdownTargetAt = next.startAt,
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
            color = tomorrowFirst?.color ?: 0,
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
        val base = when {
            data == null -> setupState("尚未导入课程表", "打开梨课程同步课表")
            !data.hasStartDate -> setupState("先设置开学日期", "打开梨课程完成学期设置")
            else -> computeWidgetState(now, data.allCourses(), config)
        }
        // 样式只决定"怎么显示"，不参与状态判定，统一在出口注入一次。
        return base.copy(
            countdownStyle = config.countdownStyle,
            countdownFormat = config.countdownFormat,
            weekLabel = weekLabelOf(data, now),
        )
    }

    /** 教学周。学期未开始或没设开学日期时留空，不猜一个数字。 */
    private fun weekLabelOf(data: WidgetData?, now: Long): String {
        if (data == null || !data.hasStartDate) return ""
        val monday = WidgetDates.mondayOf(WidgetDates.dateOf(now))
        val week = teachingWeekNumber(data.startDate, monday) ?: return ""
        return "第${week}周"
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
    private const val COUNTDOWN_STYLE_KEY = "flutter.widget_countdown_style"
    private const val COUNTDOWN_FORMAT_KEY = "flutter.widget_countdown_format"

    fun load(context: Context): WidgetConfig {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return WidgetConfig(
            preClassThresholdMin = prefs.getString(LEAD_KEY, null)
                ?.toIntOrNull()
                ?.coerceIn(10, 60)
                ?: 25,
            nearEndNotifyEnabled = prefs.getBoolean(NEAR_END_KEY, false),
            countdownStyle = WidgetCountdownStyle.fromStorage(
                prefs.getString(COUNTDOWN_STYLE_KEY, null),
            ),
            countdownFormat = prefs.getString(COUNTDOWN_FORMAT_KEY, null).orEmpty(),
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
    endTimeText = course.end,
    location = locationOf(course),
    color = course.color,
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
