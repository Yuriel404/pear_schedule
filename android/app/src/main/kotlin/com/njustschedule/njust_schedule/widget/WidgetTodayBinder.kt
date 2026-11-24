package com.njustschedule.njust_schedule.widget

import android.content.Context
import android.content.res.Configuration
import android.view.View
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/**
 * 「今日」小组件绑定：左侧焦点，右侧今日时间轴。
 *
 * 左侧只回答「马上上什么、还有多久、在哪」，右侧回答「今天还剩什么」。两者
 * 共用同一份 [WidgetState]，布局层不再自己判断时间。
 *
 * 行数由组件实际高度决定（4×2 放 2 行，4×4 放 7 行）。放不下时**不静默截断**：
 * 已上完的课压成一行摘要（[planTodayList]），仍未显示的未上课程在头部提示
 * 「还有 N 门」——用户要的是「今日全部课程」，少了必须有交代。
 */
object WidgetTodayBinder {
    private const val MaxRows = 8

    /** 单行高度，与 widget_today.xml 里每行的 layout_height 保持一致。 */
    private const val RowHeightDp = 28

    /** 头部「11/17 周二 / 第12周」那一行。 */
    private const val HeaderHeightDp = 18

    /** 根布局上下各 12dp。 */
    private const val VerticalPaddingDp = 24

    /** 头部与左右分栏之间。 */
    private const val HeaderGapDp = 4

    /** 低于这个高度按 4×2 装：课程名只放一行，教室并进时间行。 */
    private const val CompactHeightDp = 150

    private val rowIds = intArrayOf(
        R.id.widget_row_1,
        R.id.widget_row_2,
        R.id.widget_row_3,
        R.id.widget_row_4,
        R.id.widget_row_5,
        R.id.widget_row_6,
        R.id.widget_row_7,
        R.id.widget_row_8,
    )

    private val barIds = intArrayOf(
        R.id.widget_row_1_bar,
        R.id.widget_row_2_bar,
        R.id.widget_row_3_bar,
        R.id.widget_row_4_bar,
        R.id.widget_row_5_bar,
        R.id.widget_row_6_bar,
        R.id.widget_row_7_bar,
        R.id.widget_row_8_bar,
    )

    private val startIds = intArrayOf(
        R.id.widget_row_1_start,
        R.id.widget_row_2_start,
        R.id.widget_row_3_start,
        R.id.widget_row_4_start,
        R.id.widget_row_5_start,
        R.id.widget_row_6_start,
        R.id.widget_row_7_start,
        R.id.widget_row_8_start,
    )

    private val endIds = intArrayOf(
        R.id.widget_row_1_end,
        R.id.widget_row_2_end,
        R.id.widget_row_3_end,
        R.id.widget_row_4_end,
        R.id.widget_row_5_end,
        R.id.widget_row_6_end,
        R.id.widget_row_7_end,
        R.id.widget_row_8_end,
    )

    private val titleIds = intArrayOf(
        R.id.widget_row_1_title,
        R.id.widget_row_2_title,
        R.id.widget_row_3_title,
        R.id.widget_row_4_title,
        R.id.widget_row_5_title,
        R.id.widget_row_6_title,
        R.id.widget_row_7_title,
        R.id.widget_row_8_title,
    )

    fun bind(
        context: Context,
        views: RemoteViews,
        state: WidgetState,
        widgetHeightDp: Int,
    ) {
        val compact = widgetHeightDp < CompactHeightDp
        val plan = planTodayList(state.todayRows, visibleRowCount(widgetHeightDp))
        // 今天已经没有要上的课：右栏改为明天的课程，左栏仍由状态机说明「无课/已结束」。
        val showTomorrow = plan.rows.isEmpty()

        bindHeader(views, state, plan, showTomorrow)
        bindFocus(context, views, state, compact, freeDay = showTomorrow)
        if (showTomorrow) {
            bindTomorrow(context, views, state)
        } else {
            bindRows(context, views, plan)
        }
        WidgetLaunch.apply(context, views)
    }

    private fun bindHeader(
        views: RemoteViews,
        state: WidgetState,
        plan: TodayListPlan,
        showTomorrow: Boolean,
    ) {
        views.setTextViewText(R.id.widget_today_date, state.dateLabel)

        val week = state.weekLabel
        views.setViewVisibility(
            R.id.widget_today_week,
            if (week.isBlank()) View.GONE else View.VISIBLE,
        )
        if (week.isNotBlank()) views.setTextViewText(R.id.widget_today_week, week)

        val hidden = if (showTomorrow) 0 else plan.hiddenCount
        views.setViewVisibility(
            R.id.widget_today_more,
            if (hidden > 0) View.VISIBLE else View.GONE,
        )
        if (hidden > 0) views.setTextViewText(R.id.widget_today_more, "还有 $hidden 门")
    }

    private fun bindFocus(
        context: Context,
        views: RemoteViews,
        state: WidgetState,
        compact: Boolean,
        freeDay: Boolean,
    ) {
        val primary = state.primary
        views.setTextViewText(R.id.widget_focus_label, primary.label)
        views.setTextViewText(R.id.widget_focus_title, primary.title)
        // 4×2 只够一行：两行课程名会把时间与教室挤出去。
        views.setInt(
            R.id.widget_focus_title,
            "setMaxLines",
            if (compact) 1 else 2,
        )
        views.setInt(
            R.id.widget_focus_bar,
            "setBackgroundColor",
            widgetCourseColor(context, primary.color, R.color.widget_brand),
        )

        val time = primary.timeRangeText.trim()
        val location = primary.subtitle.trim()
        // 今天已经没有课：右栏整列都是明天的课程，左栏再写一遍时间和教室就成了
        // 不带日期的重复信息，容易被当成今天的课。此时只留状态与一句轻提示。
        val showTimeAndPlace = !freeDay
        // 时间与教室分两行，**不再合并成一行**：合并后左栏只有 46% 宽，
        // 稍长一点的教室名就会被省略号吃掉，而这两项恰好是最该看全的。
        // 两者都排在倒计时前面，空间不够时由倒计时/计时器让位（见布局顺序）。
        views.setTextViewText(R.id.widget_focus_time, time)
        views.setViewVisibility(
            R.id.widget_focus_time,
            if (showTimeAndPlace && time.isNotBlank()) View.VISIBLE else View.GONE,
        )
        views.setTextViewText(R.id.widget_focus_location, location)
        views.setViewVisibility(
            R.id.widget_focus_location,
            if (showTimeAndPlace && location.isNotBlank()) View.VISIBLE else View.GONE,
        )

        WidgetFocusBinder.bindCountdown(views, state)
    }

    private fun bindRows(context: Context, views: RemoteViews, plan: TodayListPlan) {
        val folded = plan.foldedTitle
        views.setViewVisibility(
            R.id.widget_today_fold,
            if (folded.isBlank()) View.GONE else View.VISIBLE,
        )
        if (folded.isNotBlank()) views.setTextViewText(R.id.widget_today_fold, folded)

        val secondary = context.getColor(R.color.widget_secondary)
        val primary = context.getColor(R.color.widget_primary)
        val brand = context.getColor(R.color.widget_brand)
        for (index in 0 until MaxRows) {
            val row = plan.rows.getOrNull(index)
            if (row == null) {
                views.setViewVisibility(rowIds[index], View.GONE)
                continue
            }
            views.setViewVisibility(rowIds[index], View.VISIBLE)
            views.setTextViewText(startIds[index], row.startText)
            views.setTextViewText(endIds[index], row.endText)
            views.setTextViewText(titleIds[index], row.title)
            views.setInt(
                barIds[index],
                "setBackgroundColor",
                when {
                    // 考试不是课程：色条固定用品牌色，与课程行区分开。
                    row.isExam -> brand
                    row.isPast -> context.getColor(R.color.widget_timeline)
                    else -> widgetCourseColor(context, row.color, R.color.widget_brand)
                },
            )
            // 已上完的整行淡化；正在上的用品牌色时间 + 主色标题，一眼落在它上面。
            views.setTextColor(
                startIds[index],
                when {
                    row.isPast -> secondary
                    row.isNow -> brand
                    else -> primary
                },
            )
            views.setTextColor(titleIds[index], if (row.isPast) secondary else primary)
            // 下课时间永远是次级信息：正在上的课也不必抢标题的视觉权重。
            views.setTextColor(endIds[index], secondary)
        }
    }

    private fun bindTomorrow(context: Context, views: RemoteViews, state: WidgetState) {
        views.setViewVisibility(R.id.widget_today_fold, View.VISIBLE)
        views.setTextViewText(
            R.id.widget_today_fold,
            state.secondaryLabel.ifBlank { "明天" },
        )

        val primary = context.getColor(R.color.widget_primary)
        val brand = context.getColor(R.color.widget_brand)
        for (index in 0 until MaxRows) {
            val item = state.secondary.getOrNull(index)
            if (item == null) {
                views.setViewVisibility(rowIds[index], View.GONE)
                continue
            }
            views.setViewVisibility(rowIds[index], View.VISIBLE)
            views.setTextViewText(startIds[index], item.startTimeText)
            views.setTextViewText(endIds[index], item.endTimeText)
            views.setTextViewText(titleIds[index], item.title)
            views.setInt(
                barIds[index],
                "setBackgroundColor",
                // 「随后」里也可能排着考试：与今日行同一套规则，考试走品牌色。
                if (item.isExam) {
                    brand
                } else {
                    widgetCourseColor(context, item.color, R.color.widget_timeline)
                },
            )
            views.setTextColor(startIds[index], primary)
            views.setTextColor(titleIds[index], primary)
            views.setTextColor(endIds[index], context.getColor(R.color.widget_secondary))
        }
    }

    /**
     * 按可用高度算右栏能放几行。
     *
     * 高度取不到时按 4×2 的 110dp 兜底，此时刚好 2 行。
     */
    internal fun visibleRowCount(widgetHeightDp: Int): Int {
        val usable = widgetHeightDp - VerticalPaddingDp - HeaderHeightDp - HeaderGapDp
        return (usable / RowHeightDp).coerceIn(1, MaxRows)
    }

    /**
     * 今日时间轴的行计划。
     *
     * 规则（按优先级）：
     * 1. 全部上完 → 空列表，交给「今日课程已结束 / 明天」文案；
     * 2. 未上完的课够占满 → 只显示它们，已上完的整段收起，不占行；
     * 3. 未上完的课装得下且有余量 → 余量够就逐条列出已上完的课（淡化），
     *    不够就压成一行摘要「已上完 N 节 课名…」；
     * 4. 一行余量都没有 → 只显示未上完的课。
     *
     * 永远不按「从最早一节 take(N)」截断：那会让下午课多时 4×2 上全是灰字，
     * 最需要看的下一节反而被藏起来。
     */
    internal fun planTodayList(
        rows: List<WidgetTodayRow>,
        capacity: Int,
    ): TodayListPlan {
        if (capacity <= 0) return TodayListPlan(emptyList())
        val upcoming = rows.filter { !it.isPast }
        if (upcoming.isEmpty()) return TodayListPlan(emptyList())

        val focusIndex = rows.indexOfFirst { it.isNow }.takeIf { it >= 0 }
            ?: rows.indexOfFirst { !it.isPast }
        val past = rows.take(focusIndex).filter { it.isPast }
        val future = rows.drop(focusIndex).filter { !it.isPast }

        if (future.size >= capacity) {
            return TodayListPlan(
                rows = future.take(capacity),
                hiddenCount = (future.size - capacity).coerceAtLeast(0),
            )
        }

        val remaining = capacity - future.size
        return when {
            past.isEmpty() -> TodayListPlan(future)
            remaining >= past.size -> TodayListPlan(past + future)
            remaining >= 1 -> TodayListPlan(future, foldedTitle = foldedPastText(past))
            else -> TodayListPlan(future)
        }
    }

    /**
     * 折叠摘要：只列课名，不带时间。
     *
     * 课名最多取两个，其余用「等」收尾——一行放不下三个课名，宁可少写一个
     * 也不要让整行被省略号吃掉。同一天同名的连续课在数据层已合并，所以
     * 这里的数量是「上完的块数」。
     */
    internal fun foldedPastText(past: List<WidgetTodayRow>): String {
        if (past.isEmpty()) return ""
        val names = past.map { it.title.trim() }.filter { it.isNotEmpty() }.distinct()
        if (names.isEmpty()) return "已上完 ${past.size} 节"
        val shown = names.take(2).joinToString(" ")
        val suffix = if (names.size > 2) " 等" else ""
        // 考试不计「节」：整段只有考试时按「场」说，混排时以课程节数为准。
        val courseCount = past.count { !it.isExam }
        val lead = if (courseCount > 0) "已上完 $courseCount 节" else "已结束 ${past.size} 场"
        return "$lead $shown$suffix"
    }

}

/**
 * 课程存档色落到桌面上的样子。
 *
 * 存档色是给课表页的浅/深底设计的，直接搬到桌面会有两个极端：深色底上
 * 太暗看不见，浅色底上太亮糊成一片。只在这两头做最小修正，中间不动，
 * 免得同一个颜色在两边不是一个颜色。
 */
internal fun widgetCourseColor(context: Context, color: Int, fallbackRes: Int): Int {
    if (color == 0) return context.getColor(fallbackRes)
    val dark = (context.resources.configuration.uiMode and
        Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    val red = (color shr 16) and 0xFF
    val green = (color shr 8) and 0xFF
    val blue = color and 0xFF
    val luma = (red * 299 + green * 587 + blue * 114) / 1000
    return when {
        dark && luma < 55 -> blendColor(color, 0xFFFFFF, 0.5f)
        !dark && luma > 228 -> blendColor(color, 0x000000, 0.35f)
        else -> color
    }
}

private fun blendColor(color: Int, target: Int, ratio: Float): Int {
    fun channel(shift: Int): Int {
        val from = (color shr shift) and 0xFF
        val to = (target shr shift) and 0xFF
        return (from * (1 - ratio) + to * ratio).toInt().coerceIn(0, 255)
    }
    return (0xFF shl 24) or (channel(16) shl 16) or (channel(8) shl 8) or channel(0)
}

/** [WidgetTodayBinder.planTodayList] 的结果。 */
internal data class TodayListPlan(
    val rows: List<WidgetTodayRow>,
    /** 非空时在列表顶部显示一行折叠摘要。 */
    val foldedTitle: String = "",
    /** 连一行都没排上的未上课程数，用于头部「还有 N 门」。 */
    val hiddenCount: Int = 0,
)
