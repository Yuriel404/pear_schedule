package com.njustschedule.njust_schedule.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 今日时间轴的排布规则。
 *
 * 4×2 只有 2 行，若固定从当天最早一节截断，下午课多时屏幕上全是已上完的
 * 灰字，正在上/下一节反而被藏进「还有 N 门」。这里钉住三件事：
 * 焦点优先、已上完的课不静默消失、放不下时压成一行摘要。
 */
class WidgetTodayRowSelectionTest {
    /** [pastCount] 节已上完、[nowIndex] 节正在上（-1 表示没有）、其余未开始。 */
    private fun rows(
        count: Int,
        nowIndex: Int = -1,
        pastCount: Int = 0,
    ): List<WidgetTodayRow> = (1..count).map { index ->
        val position = index - 1
        WidgetTodayRow(
            startText = "%02d:00".format(index),
            endText = "%02d:45".format(index),
            title = "第 $index 节",
            isNow = position == nowIndex,
            isPast = when {
                nowIndex >= 0 -> position < nowIndex
                else -> position < pastCount
            },
        )
    }

    @Test
    fun `shows current class first instead of earliest past classes`() {
        val plan = WidgetTodayBinder.planTodayList(rows(6, nowIndex = 3), 2)

        assertEquals(listOf("第 4 节", "第 5 节"), plan.rows.map { it.title })
        assertEquals(1, plan.hiddenCount)
        assertTrue(plan.foldedTitle.isEmpty())
    }

    @Test
    fun `falls back to next upcoming class when none is in progress`() {
        val plan = WidgetTodayBinder.planTodayList(rows(6, pastCount = 2), 3)

        assertEquals(listOf("第 3 节", "第 4 节", "第 5 节"), plan.rows.map { it.title })
    }

    @Test
    fun `fills from recent past classes when focus is near the end`() {
        val plan = WidgetTodayBinder.planTodayList(rows(6, pastCount = 4), 2)

        assertEquals(listOf("第 5 节", "第 6 节"), plan.rows.map { it.title })
        assertEquals(0, plan.hiddenCount)
    }

    @Test
    fun `finished day shows no rows so status text takes over`() {
        val plan = WidgetTodayBinder.planTodayList(rows(4, pastCount = 4), 2)

        assertEquals(emptyList<WidgetTodayRow>(), plan.rows)
        assertTrue(plan.foldedTitle.isEmpty())
    }

    @Test
    fun `past classes collapse into one line when space is tight`() {
        // 3 行容量、2 门未上、3 门已上：余量只够 1 行，压成摘要。
        val plan = WidgetTodayBinder.planTodayList(rows(5, pastCount = 3), 3)

        assertEquals(listOf("第 4 节", "第 5 节"), plan.rows.map { it.title })
        assertEquals("已上完 3 节 第 1 节 第 2 节 等", plan.foldedTitle)
    }

    @Test
    fun `past classes stay expanded when there is room for all of them`() {
        val plan = WidgetTodayBinder.planTodayList(rows(4, pastCount = 2), 6)

        assertEquals(4, plan.rows.size)
        assertEquals("第 1 节", plan.rows.first().title)
        assertTrue(plan.rows.take(2).all { it.isPast })
        assertTrue(plan.foldedTitle.isEmpty())
    }

    @Test
    fun `collapsed line keeps at most two course names`() {
        val text = WidgetTodayBinder.foldedPastText(
            listOf(
                row("08:00", "高等数学"),
                row("10:00", "线性代数"),
                row("14:00", "大学物理"),
            ),
        )

        assertEquals("已上完 3 节 高等数学 线性代数 等", text)
    }

    @Test
    fun `collapsed line has no time and repeats no course name`() {
        val text = WidgetTodayBinder.foldedPastText(
            listOf(row("08:00", "大学物理"), row("09:00", "大学物理")),
        )

        assertEquals("已上完 2 节 大学物理", text)
    }

    @Test
    fun `row capacity follows widget height`() {
        assertEquals(2, WidgetTodayBinder.visibleRowCount(110))
        assertEquals(7, WidgetTodayBinder.visibleRowCount(250))
        assertEquals(1, WidgetTodayBinder.visibleRowCount(40))
    }

    private fun row(start: String, title: String) = WidgetTodayRow(
        startText = start,
        endText = "",
        title = title,
        isPast = true,
    )
}
