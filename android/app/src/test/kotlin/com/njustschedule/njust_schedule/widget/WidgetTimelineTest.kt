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
    fun `in class focuses the current course instead of the next one`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 2, start = "10:00", end = "11:40", location = "三教 201")
        val state = computeWidgetState(
            now = at("09:10"),
            courses = listOf(current, next),
            config = WidgetConfig(),
        )

        // 过了上课时间焦点就必须落在本节上：显示下一节会让用户以为课已经结束。
        assertEquals(WidgetMode.FOCUS_CURRENT, state.mode)
        assertEquals("上课中", state.primary.label)
        assertEquals("大学物理", state.primary.title)
        assertEquals(at("09:40"), state.primary.countdownTargetAt)
        // 下一节没有被吞掉，右栏「随后」照常列出。
        assertEquals("高等数学", state.secondary.single().title)
    }

    @Test
    fun `merged morning block keeps the focus at class start`() {
        // 回归：08:00-10:25 与 10:40-12:15 两段课，08:05 曾经直接显示下一节。
        val first = course("a", "大学物理", section = 0, start = "08:00", end = "10:25")
        val second = course("b", "高等数学", section = 4, start = "10:40", end = "12:15", location = "三教 201")
        val state = computeWidgetState(
            now = at("08:05"),
            courses = listOf(first, second),
            config = WidgetConfig(),
        )

        assertEquals(WidgetMode.FOCUS_CURRENT, state.mode)
        assertEquals("上课中", state.primary.label)
        assertEquals("大学物理", state.primary.title)
        assertEquals("08:00-10:25", state.primary.timeRangeText)
        assertEquals("高等数学", state.secondary.single().title)
    }

    @Test
    fun `merged morning block switches to near end only in the last ten minutes`() {
        val first = course("a", "大学物理", section = 0, start = "08:00", end = "10:25")
        val second = course("b", "高等数学", section = 4, start = "10:40", end = "12:15", location = "三教 201")

        val inClass = computeWidgetState(
            now = at("10:14"),
            courses = listOf(first, second),
            config = WidgetConfig(),
        )
        val nearEnd = computeWidgetState(
            now = at("10:16"),
            courses = listOf(first, second),
            config = WidgetConfig(),
        )

        assertEquals("上课中", inClass.primary.label)
        assertEquals("即将下课", nearEnd.primary.label)
        assertEquals("大学物理", nearEnd.primary.title)
        // 10:15 是「上课中」到「即将下课」的切换点，必须出现在下一次刷新列表里。
        assertTrue(inClass.nextRefreshAt.contains(at("10:15")))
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
        val only = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val state = computeWidgetState(
            now = at("09:35"),
            courses = listOf(only),
            config = WidgetConfig(),
        )

        assertEquals(WidgetMode.FOCUS_NEAR_END, state.mode)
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
    fun `near end keeps the current course even when the next one is far`() {
        val current = course("a", "大学物理", section = 0, start = "08:00", end = "09:40")
        val next = course("b", "高等数学", section = 4, start = "10:40", end = "12:20")
        val state = computeWidgetState(
            now = at("09:32"),
            courses = listOf(current, next),
            config = WidgetConfig(nearEndNotifyEnabled = false),
        )

        // 标签只看本节剩余时间，不受「后面有没有课」影响。
        assertEquals(WidgetMode.FOCUS_NEAR_END, state.mode)
        assertEquals("即将下课", state.primary.label)
        assertEquals("大学物理", state.primary.title)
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

    @Test
    fun `exam appears in today rows alongside courses`() {
        val state = computeWidgetState(
            now = at("08:10"),
            courses = listOf(
                course("a", "大学物理", section = 0, start = "08:00", end = "09:40"),
            ),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        assertEquals(2, state.todayRows.size)
        val examRow = state.todayRows.last()
        assertTrue(examRow.isExam)
        assertEquals("14:00", examRow.startText)
        assertEquals("考试 高数", examRow.title)
        assertEquals("三教 201 12号", examRow.location)
        // 同刻之前课程在前：考试与课程共用时间轴，排序只看开始时刻。
        assertEquals("08:00", state.todayRows.first().startText)
    }

    @Test
    fun `free day puts today exam into focus`() {
        val state = computeWidgetState(
            now = at("10:00"),
            courses = emptyList(),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        // 今天没课，考试就是「最近的下一件事」；距开考还有 4 小时，不算即将开考。
        assertEquals(WidgetMode.FOCUS_NEXT, state.mode)
        assertEquals("下一场考试", state.primary.label)
        assertEquals("考试 高数", state.primary.title)
        assertEquals("14:00-16:00", state.primary.timeRangeText)
        assertEquals("三教 201 12号", state.primary.subtitle)
    }

    @Test
    fun `exam sooner than next course wins the focus`() {
        val state = computeWidgetState(
            now = at("13:00"),
            courses = listOf(course("a", "体育 足球", section = 6, start = "16:00", end = "17:40")),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        assertEquals(WidgetMode.FOCUS_NEXT, state.mode)
        assertEquals("下一场考试", state.primary.label)
        assertEquals("考试 高数", state.primary.title)
        // 右栏「随后」与被压掉的课程按时间接上，而不是跳过它继续列课。
        assertEquals(listOf("体育 足球"), state.secondary.map { it.title })
        assertFalse(state.secondary.single().isExam)
    }

    @Test
    fun `course sooner than exam keeps the course focus`() {
        val state = computeWidgetState(
            now = at("13:00"),
            courses = listOf(course("a", "体育 足球", section = 6, start = "13:30", end = "15:00")),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        assertEquals(WidgetMode.FOCUS_NEXT, state.mode)
        assertEquals("体育 足球", state.primary.title)
        // 考试排在右栏，不再丢失。
        assertEquals(listOf("考试 高数"), state.secondary.map { it.title })
        assertTrue(state.secondary.single().isExam)
    }

    @Test
    fun `exam inside half an hour is labelled starting soon`() {
        val state = computeWidgetState(
            now = at("13:40"),
            courses = listOf(course("a", "体育 足球", section = 6, start = "16:00", end = "17:40")),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        assertEquals("即将开考", state.primary.label)
        assertEquals("考试 高数", state.primary.title)
    }

    @Test
    fun `running exam beats a class in progress`() {
        val state = computeWidgetState(
            now = at("14:30"),
            courses = listOf(course("a", "体育 足球", section = 6, start = "14:00", end = "15:40")),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        // 考试不能改期，撞课时必须压过「上课中」。
        assertEquals(WidgetMode.FOCUS_CURRENT, state.mode)
        assertEquals("考试中", state.primary.label)
        assertEquals("考试 高数", state.primary.title)
    }

    @Test
    fun `exam focus schedules a refresh when the soon window opens`() {
        val state = computeWidgetState(
            now = at("13:00"),
            courses = emptyList(),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        // 13:30 是「即将开考」的切换点，错过它标签要到开考才变。
        assertTrue(state.nextRefreshAt.contains(at("13:30")))
    }

    @Test
    fun `running exam is labelled as in progress`() {
        val state = computeWidgetState(
            now = at("14:30"),
            courses = emptyList(),
            config = WidgetConfig(),
            exams = listOf(exam("高数", start = "14:00", end = "16:00")),
        )

        assertEquals("考试中", state.primary.label)
        assertTrue(state.todayRows.single().isNow)
    }

    private fun exam(
        title: String,
        start: String,
        end: String,
        room: String = "三教 201",
        seat: String = "12号",
        date: String = this.date,
    ): WidgetExam {
        val startMinutes = WidgetDates.parseMinutes(start)!!
        val endMinutes = WidgetDates.parseMinutes(end)!!
        return WidgetExam(
            id = "exam-$title",
            title = title,
            date = date,
            start = start,
            end = end,
            startAt = WidgetDates.atMinutes(date, startMinutes),
            endAt = WidgetDates.atMinutes(date, endMinutes),
            room = room,
            seat = seat,
        )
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
