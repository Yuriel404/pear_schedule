package com.njustschedule.njust_schedule.widget

import java.util.Calendar

/** 4x2 卡片四行文本。 */
data class WidgetRender(
    val header: String,
    val primary: String,
    val secondary: String,
    val tertiary: String,
)

/**
 * 小组件的状态机：只依赖本地课表与当前时刻，不联网、不查校历。
 *
 * 状态优先级：冲突 > 正在上 > 课间/清晨 > 今日结束/无课 > 未配置。
 * 文案里刻意不用括号与中点，维度之间统一用空格、短横线和斜杠分隔。
 */
object WidgetStateResolver {

    fun resolve(
        data: WidgetData?,
        calendar: Calendar = Calendar.getInstance(),
    ): WidgetRender {
        val now = calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE)
        val today = WidgetDates.format(calendar)
        val weekday = WidgetDates.weekdayOf(today)

        if (data == null) {
            return WidgetRender(
                header = "欢迎使用",
                primary = "尚未导入课程表",
                secondary = "点击同步教务系统数据",
                tertiary = "导入后自动生成日程",
            )
        }
        if (!data.hasStartDate) {
            return WidgetRender(
                header = "待设置",
                primary = "先设置开学日期",
                secondary = "打开梨课程 设置学期开始日期",
                tertiary = "设置后自动生成日程",
            )
        }

        val todayCourses = data.coursesOn(today)
        val timed = todayCourses
            .filter { !it.online && it.startMinutes != null && it.endMinutes != null }
            .sortedBy { it.startMinutes!! }
        val current = timed.filter { now >= it.startMinutes!! && now < it.endMinutes!! }
        val next = timed.firstOrNull { now < it.startMinutes!! }
        val finished = timed.filter { it.endMinutes!! <= now }
        val previous = finished.lastOrNull()

        // 同一时段多门课：先让用户回应用确认教室，别替他挑一门。
        if (current.size > 1) {
            val first = current[0]
            val second = current[1]
            return WidgetRender(
                header = "$weekday 课程冲突",
                primary = "${first.title} / ${second.title}",
                secondary = "${first.start} - ${first.end} / 教室重叠",
                tertiary = "点击进入应用确认教室",
            )
        }

        val currentCourse = current.firstOrNull()
        if (currentCourse != null) {
            val remaining = currentCourse.endMinutes!! - now
            val upcoming = timed.firstOrNull {
                it.startMinutes!! >= currentCourse.endMinutes!!
            }
            if (remaining <= 10) {
                return WidgetRender(
                    header = "$weekday 即将下课",
                    primary = currentCourse.title,
                    secondary = "${currentCourse.end} 下课 / ${currentCourse.location}",
                    tertiary = if (upcoming != null) {
                        "准备前往 ${upcoming.location}"
                    } else {
                        "准备下课"
                    },
                )
            }
            if (upcoming != null) {
                return WidgetRender(
                    header = "$weekday 上课中",
                    primary = currentCourse.title,
                    secondary = "${currentCourse.start} - ${currentCourse.end} / ${currentCourse.location}",
                    tertiary = "下一节 ${upcoming.start} ${upcoming.title}",
                )
            }
            return WidgetRender(
                header = "$weekday 最后一节",
                primary = currentCourse.title,
                secondary = "${currentCourse.start} - ${currentCourse.end} / ${currentCourse.location}",
                tertiary = "下课后今日日程已清空",
            )
        }

        if (next != null) {
            val gap = next.startMinutes!! - now
            val crossBuilding = previous != null &&
                previous.building.isNotEmpty() &&
                next.building.isNotEmpty() &&
                previous.building != next.building

            // 30 分钟内：同楼是“即将上课”，跨楼是“赶课”。
            if (gap <= 30 && crossBuilding) {
                return WidgetRender(
                    header = "$weekday 课间赶课",
                    primary = next.title,
                    secondary = "${next.start} 开始 / ${next.location}",
                    tertiary = "跨楼换教室 剩余 $gap 分钟",
                )
            }
            if (gap <= 30) {
                return WidgetRender(
                    header = "$weekday 即将上课",
                    primary = next.title,
                    secondary = "${next.start} 开始 / ${next.location}",
                    tertiary = "剩余 $gap 分钟 请尽快前往",
                )
            }
            if (gap >= 60) {
                // 今天还没上过课是“清晨”，上过一段则是“午休/大课间”。
                val period = WidgetDates.periodOf(next.startMinutes!!)
                return WidgetRender(
                    header = if (previous == null) {
                        "$weekday 今日共 ${timed.size} 节"
                    } else {
                        "$weekday 午休中"
                    },
                    primary = "$period 首节 ${next.title}",
                    secondary = "${next.start} - ${next.end} / ${next.location}",
                    tertiary = "距上课 ${duration(gap)}",
                )
            }
            if (crossBuilding) {
                return WidgetRender(
                    header = "$weekday 课间赶课",
                    primary = next.title,
                    secondary = "${next.start} 开始 / ${next.location}",
                    tertiary = "跨楼换教室 剩余 $gap 分钟",
                )
            }
            return WidgetRender(
                header = "$weekday 课间",
                primary = next.title,
                secondary = "${next.start} 开始 / ${next.location}",
                tertiary = "距上课 ${duration(gap)}",
            )
        }

        // 今天只有网课：没有时刻，单独处理。
        if (todayCourses.isNotEmpty() && timed.isEmpty()) {
            val first = todayCourses.first()
            return WidgetRender(
                header = "$weekday 网课",
                primary = first.title,
                secondary = "网课",
                tertiary = "今天共 ${todayCourses.size} 门",
            )
        }

        val tomorrowDate = WidgetDates.addDays(today, 1)
        val tomorrow = data.coursesOn(tomorrowDate)

        if (todayCourses.isEmpty()) {
            if (WidgetDates.isWeekend(today)) {
                val nextDay = data.nextSchoolDay(today)
                return WidgetRender(
                    header = "$weekday 周末无课",
                    primary = "本周课程已全部结束",
                    secondary = if (nextDay != null) {
                        "${WidgetDates.weekdayOf(nextDay.date)} ${nextDay.courses.first().start} 开始上课"
                    } else {
                        "最近 7 天没有课"
                    },
                    tertiary = "享受周末假期",
                )
            }
            if (tomorrow.isNotEmpty()) {
                val first = tomorrow.first()
                return WidgetRender(
                    header = "$weekday 今日无课",
                    primary = "享受无课时光",
                    secondary = "明天 ${first.start} ${first.title}",
                    tertiary = "明天共 ${tomorrow.size} 门课程",
                )
            }
            val nextDay = data.nextSchoolDay(today)
            if (nextDay != null) {
                val first = nextDay.courses.first()
                return WidgetRender(
                    header = "$weekday 无课日",
                    primary = "暂无课程安排",
                    secondary = "最近一节 ${WidgetDates.weekdayOf(nextDay.date)} ${first.start}",
                    tertiary = "距离下节课还有 ${WidgetDates.daysBetween(today, nextDay.date)} 天",
                )
            }
            return WidgetRender(
                header = "$weekday 无课日",
                primary = "暂无课程安排",
                secondary = "最近 7 天没有课",
                tertiary = "好好休息",
            )
        }

        // 今天有课，但都已经结束。
        if (tomorrow.isNotEmpty()) {
            val first = tomorrow.first()
            val second = tomorrow.getOrNull(1)
            val tail = when {
                second != null && tomorrow.size == 2 -> "　　${courseLine(second)}"
                tomorrow.size > 2 -> "　　还有 ${tomorrow.size - 1} 门课"
                else -> "　　明天共 ${tomorrow.size} 门课"
            }
            return WidgetRender(
                header = "$weekday 今天已结束",
                primary = "早点休息吧",
                secondary = "明日 ${courseLine(first)}",
                tertiary = tail,
            )
        }
        val nextDay = data.nextSchoolDay(today)
        if (nextDay != null) {
            val first = nextDay.courses.first()
            return WidgetRender(
                header = "$weekday 今天已结束",
                primary = "明天全天无课",
                secondary = "尽情享受休息日",
                tertiary = "最近一节 ${WidgetDates.weekdayOf(nextDay.date)} ${first.start}",
            )
        }
        return WidgetRender(
            header = "$weekday 今天已结束",
            primary = "明天全天无课",
            secondary = "尽情享受休息日",
            tertiary = "最近 7 天没有课",
        )
    }

    /** 一行课程：`14:00-15:35 电力系统继电保护 IV-101`，网课没有时刻。 */
    private fun courseLine(course: WidgetCourse): String {
        val parts = mutableListOf<String>()
        if (course.online) {
            parts.add("网课")
        } else if (course.start.isNotEmpty() && course.end.isNotEmpty()) {
            parts.add("${course.start}-${course.end}")
        }
        if (course.title.isNotEmpty()) parts.add(course.title)
        if (course.location.isNotEmpty()) parts.add(course.location)
        return parts.joinToString(" ")
    }

    fun duration(minutes: Int): String {
        if (minutes <= 0) return "马上"
        if (minutes < 60) return "$minutes 分钟"
        val hours = minutes / 60
        val rest = minutes % 60
        return if (rest == 0) "$hours 小时" else "$hours 小时 $rest 分钟"
    }
}
