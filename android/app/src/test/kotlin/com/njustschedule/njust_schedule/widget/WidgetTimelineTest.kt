package com.njustschedule.njust_schedule.widget

import java.util.TimeZone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class WidgetTimelineTest {
    private val date = "2026-11-16"

    @Before
    fun setTimezone() {
        TimeZone.setDefault(TimeZone.getTimeZone("Asia/Shanghai"))
    }

    @Test
    fun `continuous sessions merge into one course block`() {
        val merged = mergeContinuousSessions(
            listOf(
                course("a", "大学物理", section = 0, start = "08:00", end = "08:45"),
                course("b", "大学物理", section = 1, start = "08:50", end = "09:35"),
                course("c", "大学物理", section = 2, start = "09:40", end = "10:25"),
            ),
        )

        assertEquals(1, merged.size)
        assertEquals(0, merged.single().startSection)
        assertEquals(2, merged.single().endSection)
        assertEquals("08:00", merged.single().start)
        assertEquals("10:25", merged.single().end)
        assertEquals(3, merged.single().mergedFromIds.size)
    }

    @Test
    fun `different rooms remain separate blocks`() {
        val result = mergeContinuousSessions(
            listOf(
                course("a", "大学物理", section = 0, start = "08:00", end = "08:45"),
                course(
                    "b",
                    "大学物理",
                    section = 1,
                    start = "08:50",
                    end = "09:35",
                    location = "三教 201",
                ),
            ),
        )

        assertEquals(2, result.size)
        assertTrue(result.none { it.endSection > it.startSection })
    }

    @Test
    fun `large break prevents accidental merge`() {
        val result = mergeContinuousSessions(
            listOf(
                course("a", "大学物理", section = 0, start = "08:00", end = "08:45"),
                course("b", "大学物理", section = 1, start = "09:00", end = "09:45"),
            ),
        )

        assertEquals(2, result.size)
    }

    @Test
    fun `pre class focus uses configured lead time`() {
        val target = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val state = computeWidgetState(
            now = at("07:40"),
            courses = listOf(target),
            config = WidgetConfig(preClassThresholdMin = 25),
        )

        assertEquals(WidgetMode.FOCUS_NEXT, state.mode)
        // 07:40 距 08:00 只有 20 分钟，已进入提前量窗口，标签换成「即将上课」。
        assertEquals("即将上课", state.primary.label)
        assertEquals("大学物理", state.primary.title)
        // 不再输出"20分钟后"这类会在两次刷新之间失效的分钟数。
        assertEquals("", state.primary.countdownText)
        assertEquals(at("08:00"), state.primary.countdownTargetAt)
        assertEquals("四教 202", state.primary.subtitle)
    }

    @Test
    fun `focus label stays generic outside the lead window`() {
        val target = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val state = computeWidgetState(
            now = at("06:30"),
            courses = listOf(target),
            config = WidgetConfig(preClassThresholdMin = 25),
        )

        assertEquals(WidgetMode.FOCUS_NEXT, state.mode)
        // 距上课 90 分钟，标签是恒真的「下一节」，不宣称"即将"。
        assertEquals("下一节", state.primary.label)
        assertEquals("", state.primary.countdownText)
    }

    @Test
    fun `in class without near end focuses next course`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 2, start = "10:00", end = "11:40", location = "三教 201")
        val state = computeWidgetState(
            now = at("09:10"),
            courses = listOf(current, next),
            config = WidgetConfig(),
        )

        assertEquals(WidgetMode.FOCUS_NEXT, state.mode)
        assertEquals("高等数学", state.primary.title)
    }

    @Test
    fun `last course in progress shows current instead of day finished`() {
        // 回归：今天只有一节课且正在上，曾经会掉进 FREE 分支说「今日课程已结束」。
        val only = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val state = computeWidgetState(
            now = at("08:30"),
            courses = listOf(only),
            config = WidgetConfig(),
        )

        assertEquals(WidgetMode.FOCUS_CURRENT, state.mode)
        assertEquals("上课中", state.primary.label)
        assertEquals("大学物理", state.primary.title)
        assertEquals(at("09:40"), state.primary.countdownTargetAt)
        assertEquals("", state.primary.countdownText)
    }

    @Test
    fun `last course shows leaving soon when close to the end`() {
        // 最后一节没有"下一节"衔接，nearEndTriggered 默认不成立，但文案仍要贴近事实。
        val only = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val state = computeWidgetState(
            now = at("09:35"),
            courses = listOf(only),
            config = WidgetConfig(),
        )

        assertEquals(WidgetMode.FOCUS_CURRENT, state.mode)
        assertEquals("即将下课", state.primary.label)
        assertEquals("大学物理", state.primary.title)
    }

    @Test
    fun `last course still says near end when notification is forced on`() {
        val only = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val state = computeWidgetState(
            now = at("09:35"),
            courses = listOf(only),
            config = WidgetConfig(nearEndNotifyEnabled = true),
        )

        assertEquals(WidgetMode.FOCUS_NEAR_END, state.mode)
        assertEquals("即将下课", state.primary.label)
    }

    @Test
    fun `near end with adjacent next course enters near end mode`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 2, start = "09:50", end = "11:30", location = "三教 201")
        val state = computeWidgetState(
            now = at("09:32"),
            courses = listOf(current, next),
            config = WidgetConfig(),
        )

        assertEquals(WidgetMode.FOCUS_NEAR_END, state.mode)
        assertEquals("即将下课", state.primary.label)
        assertEquals("", state.primary.countdownText)
        assertEquals(at("09:40"), state.primary.countdownTargetAt)
        assertEquals("高等数学", state.secondary.single().title)
    }

    @Test
    fun `near end with distant next and manual disabled focuses next`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 4, start = "10:40", end = "12:20")
        val state = computeWidgetState(
            now = at("09:32"),
            courses = listOf(current, next),
            config = WidgetConfig(nearEndNotifyEnabled = false),
        )

        assertEquals(WidgetMode.FOCUS_NEXT, state.mode)
        assertEquals("高等数学", state.primary.title)
    }

    @Test
    fun `manual near end applies even when next gap is large`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 4, start = "10:40", end = "12:20")
        val state = computeWidgetState(
            now = at("09:32"),
            courses = listOf(current, next),
            config = WidgetConfig(nearEndNotifyEnabled = true),
        )

        assertEquals(WidgetMode.FOCUS_NEAR_END, state.mode)
        assertEquals("即将下课", state.primary.label)
        assertEquals("", state.primary.countdownText)
    }

    @Test
    fun `empty day and finished day use different free copy`() {
        val empty = computeWidgetState(
            now = at("12:00"),
            courses = emptyList(),
            config = WidgetConfig(),
        )
        assertEquals(WidgetMode.FREE, empty.mode)
        assertEquals("今日无课", empty.primary.title)
        assertEquals("明天暂无课程", empty.primary.countdownText)
        assertEquals("明日暂无课程", empty.secondary.single().title)

        val finished = computeWidgetState(
            now = at("12:00"),
            courses = listOf(
                course("a", "大学物理", section = 0, start = "08:00", end = "09:40"),
            ),
            config = WidgetConfig(),
        )
        assertEquals(WidgetMode.FREE, finished.mode)
        assertEquals("今日课程已结束", finished.primary.title)
    }

    @Test
    fun `finished day shows tomorrow course in focus and follow up area`() {
        val tomorrow = WidgetDates.addDays(date, 1)
        val state = computeWidgetState(
            now = at("18:00"),
            courses = listOf(
                course(
                    "today",
                    "大学物理",
                    section = 0,
                    start = "08:00",
                    end = "09:40",
                ),
                course(
                    "tomorrow",
                    "高等数学",
                    section = 0,
                    start = "08:00",
                    end = "09:40",
                    location = "三教 201",
                    date = tomorrow,
                ),
            ),
            config = WidgetConfig(),
        )

        assertEquals(WidgetMode.FREE, state.mode)
        assertEquals("今日课程已结束", state.primary.title)
        assertEquals("明天 08:00", state.primary.countdownText)
        assertEquals("高等数学  三教 201", state.primary.subtitle)
        assertEquals("明天", state.secondaryLabel)
        assertEquals("高等数学", state.secondary.single().title)
    }

    @Test
    fun `week overview keeps every course in one day line`() {
        val text = weekCoursesText(
            listOf(
                course("a", "高等数学", 0, "08:00", "09:40"),
                course("b", "大学物理", 2, "10:00", "11:40"),
                course("c", "数据结构", 4, "14:00", "16:30"),
            ),
        )

        assertTrue(text.contains("高等数学"))
        assertTrue(text.contains("大学物理"))
        assertTrue(text.contains("数据结构"))
        assertFalse(text.contains("第1-"))
    }

    @Test
    fun `past day summary and week navigation use readable labels`() {
        assertEquals("周一至周三已折叠，5 门课", foldedDaysText(listOf("一", "二", "三"), 5))
        assertEquals("周四已折叠", foldedDaysText(listOf("四"), 0))
        assertEquals("本周", weekOffsetTitle(0))
        assertEquals("上周", weekOffsetTitle(-1))
        assertEquals("2周后", weekOffsetTitle(2))
        assertEquals("11/09-11/15", weekRange("2026-11-09", "2026-11-15"))
        assertEquals(11, teachingWeekNumber("2026-08-31", "2026-11-09"))
    }

    @Test
    fun `past days fold only while enough days remain visible`() {
        assertEquals(true, shouldFoldPastDays(weekOffset = 0, todayIndex = 4))
        assertEquals(false, shouldFoldPastDays(weekOffset = 0, todayIndex = 5))
        assertEquals(false, shouldFoldPastDays(weekOffset = 0, todayIndex = 6))
        assertEquals(false, shouldFoldPastDays(weekOffset = -1, todayIndex = 3))
    }

    @Test
    fun `refresh points include pre class start near end and course end`() {
        val course = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 2, start = "09:50", end = "11:30")
        val state = computeWidgetState(
            now = at("07:00"),
            courses = listOf(course, next),
            config = WidgetConfig(preClassThresholdMin = 25, nearEndThresholdMin = 10),
        )

        assertTrue(state.nextRefreshAt.contains(at("07:35")))
        assertTrue(state.nextRefreshAt.contains(at("08:00")))
        assertTrue(state.nextRefreshAt.contains(at("09:30")))
        assertTrue(state.nextRefreshAt.contains(at("09:40")))
    }

    @Test
    fun `notification is silent during ordinary class time`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 4, start = "10:40", end = "12:20")

        val decision = computeCourseReminder(
            now = at("09:10"),
            courses = listOf(current, next),
            config = WidgetConfig(),
        )

        assertEquals(null, decision)
    }

    @Test
    fun `pre class notification begins at configured lead time`() {
        val next = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")

        val before = computeCourseReminder(
            now = at("07:34"),
            courses = listOf(next),
            config = WidgetConfig(preClassThresholdMin = 25),
        )
        val inside = computeCourseReminder(
            now = at("07:35"),
            courses = listOf(next),
            config = WidgetConfig(preClassThresholdMin = 25),
        )

        assertEquals(null, before)
        assertEquals(CourseReminderKind.PRE_CLASS, inside?.kind)
        assertTrue(inside?.dedupKey?.contains("PRE_CLASS") == true)
    }

    @Test
    fun `near end notification follows adjacent gap rule and manual switch`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val adjacent = course("b", "高等数学", section = 2, start = "09:50", end = "11:30")
        val distant = course("c", "线性代数", section = 4, start = "10:40", end = "12:20")

        val automatic = computeCourseReminder(
            now = at("09:32"),
            courses = listOf(current, adjacent),
            config = WidgetConfig(nearEndNotifyEnabled = false),
        )
        val distantDefault = computeCourseReminder(
            now = at("09:32"),
            courses = listOf(current, distant),
            config = WidgetConfig(nearEndNotifyEnabled = false),
        )
        val distantManual = computeCourseReminder(
            now = at("09:32"),
            courses = listOf(current, distant),
            config = WidgetConfig(nearEndNotifyEnabled = true),
        )

        assertEquals(CourseReminderKind.NEAR_END, automatic?.kind)
        assertEquals(null, distantDefault)
        assertEquals(CourseReminderKind.NEAR_END, distantManual?.kind)
    }

    @Test
    fun `dedup key is stable per course type and start time`() {
        val course = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")

        val first = courseReminderDedupKey(course, CourseReminderKind.PRE_CLASS)
        val second = courseReminderDedupKey(course, CourseReminderKind.PRE_CLASS)
        val nearEnd = courseReminderDedupKey(course, CourseReminderKind.NEAR_END)

        assertEquals(first, second)
        assertTrue(first != nearEnd)
        assertTrue(first.contains(course.startAt.toString()))
    }

    @Test
    fun `today rows list every course with now and past flags`() {
        // 故意逆序传入：时间轴必须按开始时间排好。
        val first = course("a", "高等数学", section = 0, start = "08:00", end = "09:40")
        val second = course("b", "大学物理", section = 2, start = "10:00", end = "11:40")
        val state = computeWidgetState(
            now = at("10:30"),
            courses = listOf(second, first),
            config = WidgetConfig(),
        )

        assertEquals(listOf("高等数学", "大学物理"), state.todayRows.map { it.title })
        assertEquals("08:00", state.todayRows[0].startText)
        assertEquals("09:40", state.todayRows[0].endText)
        // 上午那节已上完：仍然列出来（今日全部课程），但标记为过去。
        assertTrue(state.todayRows[0].isPast)
        assertFalse(state.todayRows[0].isNow)
        assertTrue(state.todayRows[1].isNow)
        assertFalse(state.todayRows[1].isPast)
    }

    @Test
    fun `today rows keep finished courses even after the last class`() {
        val only = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val state = computeWidgetState(
            now = at("12:00"),
            courses = listOf(only),
            config = WidgetConfig(),
        )

        // 全部上完后列表仍有内容，只是每行都是 isPast——
        // 渲染层据此切成「今日课程已结束 + 明日」。
        assertEquals(1, state.todayRows.size)
        assertTrue(state.todayRows.single().isPast)
        assertEquals("今日课程已结束", state.primary.title)
    }

    @Test
    fun `date label is month day plus weekday`() {
        val state = computeWidgetState(
            now = at("08:30"),
            courses = listOf(course("a", "高等数学", section = 0, start = "08:00", end = "09:40")),
            config = WidgetConfig(),
        )

        assertEquals("11/16 周一", state.dateLabel)
    }

    @Test
    fun `row count follows widget height`() {
        // 4×2 = 110dp：(110 - 24 - 18 - 4) / 26 = 2 行
        assertEquals(2, WidgetTodayBinder.visibleRowCount(110))
        // 4×4 ≈ 250dp：(250 - 24 - 18 - 4) / 26 = 7 行
        assertEquals(7, WidgetTodayBinder.visibleRowCount(250))
        // 无论多矮都至少给一行
        assertEquals(1, WidgetTodayBinder.visibleRowCount(60))
    }

    private fun course(
        id: String,
        title: String,
        section: Int,
        start: String,
        end: String,
        location: String = "四教 202",
        date: String = this.date,
    ): WidgetCourse {
        val startMinutes = WidgetDates.parseMinutes(start)!!
        val endMinutes = WidgetDates.parseMinutes(end)!!
        return WidgetCourse(
            id = id,
            title = title,
            location = location,
            teacher = "测试教师",
            date = date,
            start = start,
            end = end,
            online = false,
            startMinutes = startMinutes,
            endMinutes = endMinutes,
            startSection = section,
            sectionCount = 1,
            startAt = WidgetDates.atMinutes(date, startMinutes),
            endAt = WidgetDates.atMinutes(date, endMinutes),
            sectionEnd = section,
        )
    }

    private fun at(time: String): Long =
        WidgetDates.atMinutes(date, WidgetDates.parseMinutes(time)!!)
}
