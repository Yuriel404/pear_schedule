package com.njustschedule.njust_schedule.widget

import android.content.Context
import android.view.View
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/**
 * 「今日列表」样式绑定：整宽时间轴，一行一节，右侧带教室。
 *
 * 与「今日焦点」共用同一份 [WidgetState] 和 [WidgetTodayBinder.planTodayList]：
 * 两种 4×2 样式只是把同一份数据摆得不一样，排布规则必须完全一致，否则同一张
 * 课表在两种组件上会给出不同的「今天」。
 */
object TodayListBinder {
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

    private val locationIds = intArrayOf(
        R.id.widget_row_1_location,
        R.id.widget_row_2_location,
        R.id.widget_row_3_location,
        R.id.widget_row_4_location,
        R.id.widget_row_5_location,
        R.id.widget_row_6_location,
        R.id.widget_row_7_location,
        R.id.widget_row_8_location,
    )

    fun bind(
        context: Context,
        views: RemoteViews,
        state: WidgetState,
        widgetHeightDp: Int,
    ) {
        val plan = WidgetTodayBinder.planTodayList(
            state.todayRows,
            WidgetTodayBinder.visibleRowCount(widgetHeightDp),
        )
        val showTomorrow = plan.rows.isEmpty()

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

        if (showTomorrow) {
            bindTomorrow(context, views, state)
        } else {
            bindRows(context, views, plan)
        }
        WidgetLaunch.apply(context, views)
    }

    private fun bindRows(context: Context, views: RemoteViews, plan: TodayListPlan) {
        showFold(views, plan.foldedTitle)

        val secondary = context.getColor(R.color.widget_secondary)
        val primary = context.getColor(R.color.widget_primary)
        val brand = context.getColor(R.color.widget_brand)
        for (index in rowIds.indices) {
            val row = plan.rows.getOrNull(index)
            if (row == null) {
                views.setViewVisibility(rowIds[index], View.GONE)
                continue
            }
            views.setViewVisibility(rowIds[index], View.VISIBLE)
            views.setTextViewText(startIds[index], row.startText)
            views.setTextViewText(endIds[index], row.endText)
            views.setTextViewText(titleIds[index], row.title)
            views.setTextViewText(locationIds[index], row.location)
            views.setViewVisibility(
                locationIds[index],
                if (row.location.isBlank()) View.GONE else View.VISIBLE,
            )
            views.setInt(
                barIds[index],
                "setBackgroundColor",
                when {
                    // 考试不是课程：色条固定用品牌色，一眼能看出这行不是课。
                    row.isExam -> brand
                    row.isPast -> context.getColor(R.color.widget_timeline)
                    else -> widgetCourseColor(context, row.color, R.color.widget_brand)
                },
            )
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
        showFold(views, state.secondaryLabel.ifBlank { "明天" })

        val primary = context.getColor(R.color.widget_primary)
        val secondary = context.getColor(R.color.widget_secondary)
        val brand = context.getColor(R.color.widget_brand)
        for (index in rowIds.indices) {
            val item = state.secondary.getOrNull(index)
            if (item == null) {
                views.setViewVisibility(rowIds[index], View.GONE)
                continue
            }
            views.setViewVisibility(rowIds[index], View.VISIBLE)
            views.setTextViewText(startIds[index], item.startTimeText)
            views.setTextViewText(endIds[index], item.endTimeText)
            views.setTextViewText(titleIds[index], item.title)
            views.setTextViewText(locationIds[index], item.location)
            views.setViewVisibility(
                locationIds[index],
                if (item.location.isBlank()) View.GONE else View.VISIBLE,
            )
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
            views.setTextColor(locationIds[index], secondary)
            views.setTextColor(endIds[index], secondary)
        }
    }

    private fun showFold(views: RemoteViews, text: String) {
        views.setViewVisibility(
            R.id.widget_today_fold,
            if (text.isBlank()) View.GONE else View.VISIBLE,
        )
        if (text.isNotBlank()) views.setTextViewText(R.id.widget_today_fold, text)
    }
}
