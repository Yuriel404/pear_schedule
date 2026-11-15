package com.njustschedule.njust_schedule.widget

import android.content.Context
import android.view.View
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/** 4×2 与 2×2 共用的焦点区绑定，尺寸只决定显示多少，不改变业务文案。 */
object WidgetFocusBinder {
    fun bind(
        context: Context,
        views: RemoteViews,
        state: WidgetState,
        includeFollowUps: Boolean,
    ) {
        views.setTextViewText(R.id.widget_focus_label, state.primary.label)
        views.setTextViewText(R.id.widget_focus_title, state.primary.title)
        views.setTextViewText(R.id.widget_focus_countdown, state.primary.countdownText)

        val timeAndSection = listOf(
            state.primary.timeRangeText,
            state.primary.sectionRangeText,
        ).filter { it.isNotBlank() }.joinToString("  ")
        views.setTextViewText(R.id.widget_focus_time, timeAndSection)
        views.setTextViewText(R.id.widget_focus_location, state.primary.subtitle)
        views.setViewVisibility(
            R.id.widget_focus_countdown,
            if (state.primary.countdownText.isBlank()) View.GONE else View.VISIBLE,
        )
        views.setViewVisibility(
            R.id.widget_focus_time,
            if (timeAndSection.isBlank()) View.GONE else View.VISIBLE,
        )
        views.setViewVisibility(
            R.id.widget_focus_location,
            if (state.primary.subtitle.isBlank()) View.GONE else View.VISIBLE,
        )

        if (includeFollowUps) {
            views.setTextViewText(R.id.widget_follow_label, state.secondaryLabel)
            bindFollowUp(
                views = views,
                containerId = R.id.widget_follow_1,
                titleId = R.id.widget_follow_title_1,
                timeId = R.id.widget_follow_time_1,
                item = state.secondary.getOrNull(0),
            )
            bindFollowUp(
                views = views,
                containerId = R.id.widget_follow_2,
                titleId = R.id.widget_follow_title_2,
                timeId = R.id.widget_follow_time_2,
                item = state.secondary.getOrNull(1),
            )
        }
        WidgetLaunch.apply(context, views)
    }

    private fun bindFollowUp(
        views: RemoteViews,
        containerId: Int,
        titleId: Int,
        timeId: Int,
        item: WidgetSecondary?,
    ) {
        views.setViewVisibility(
            containerId,
            if (item == null) View.GONE else View.VISIBLE,
        )
        if (item != null) {
            views.setTextViewText(titleId, item.title)
            views.setTextViewText(timeId, item.startTimeText)
        }
    }
}
