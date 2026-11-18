package com.njustschedule.njust_schedule.widget

import android.content.Context
import android.os.SystemClock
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
        bindCountdown(views, state)

        val timeAndSection = listOf(
            state.primary.timeRangeText,
            state.primary.sectionRangeText,
        ).filter { it.isNotBlank() }.joinToString("  ")
        views.setTextViewText(R.id.widget_focus_time, timeAndSection)
        views.setTextViewText(R.id.widget_focus_location, state.primary.subtitle)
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

    /**
     * 倒计时有两种载体，互斥显示：
     *
     * - `Chronometer`：由桌面进程自己按 `SystemClock` 走秒，App 不需要唤醒，
     *   休眠、Doze、进程被杀都保持准确。用它就需要一个未来的目标时刻。
     * - 固定文本：只有状态机输出的兜底文案，没有实时量。
     *
     * 样式为 OFF 或目标已过期时一律走固定文本，避免 Chronometer 走出负数。
     */
    private fun bindCountdown(views: RemoteViews, state: WidgetState) {
        val target = state.primary.countdownTargetAt
        val now = System.currentTimeMillis()
        val useClock = state.countdownStyle != WidgetCountdownStyle.OFF && target > now
        if (useClock) {
            // Chronometer 的基准是开机后的 elapsedRealtime，必须把墙上时间差换算过去；
            // 之后不再需要任何刷新，深睡经过的时间也算在内。
            val base = SystemClock.elapsedRealtime() + (target - now)
            val format = if (state.countdownStyle == WidgetCountdownStyle.CUSTOM) {
                state.countdownFormat.takeIf { it.isNotBlank() }
            } else {
                null
            }
            views.setChronometer(R.id.widget_focus_chronometer, base, format, true)
            views.setChronometerCountDown(R.id.widget_focus_chronometer, true)
            views.setViewVisibility(R.id.widget_focus_chronometer, View.VISIBLE)
            views.setViewVisibility(R.id.widget_focus_countdown, View.GONE)
            return
        }
        views.setChronometer(R.id.widget_focus_chronometer, 0L, null, false)
        views.setViewVisibility(R.id.widget_focus_chronometer, View.GONE)
        views.setTextViewText(R.id.widget_focus_countdown, state.primary.countdownText)
        views.setViewVisibility(
            R.id.widget_focus_countdown,
            if (state.primary.countdownText.isBlank()) View.GONE else View.VISIBLE,
        )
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
