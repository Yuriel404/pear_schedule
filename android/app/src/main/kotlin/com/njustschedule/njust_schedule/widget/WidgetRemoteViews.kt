package com.njustschedule.njust_schedule.widget

import android.content.Context
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.njustschedule.njust_schedule.R

/** 2×2 焦点卡绑定：只显示「哪一节、几点、在哪」。 */
object WidgetFocusBinder {
    fun bind(
        context: Context,
        views: RemoteViews,
        state: WidgetState,
    ) {
        views.setTextViewText(R.id.widget_focus_label, state.primary.label)
        views.setTextViewText(R.id.widget_focus_title, state.primary.title)
        bindCountdown(views, state)

        // 只显示时间，不带「第 1-2 节」：节次信息量低又占宽度，用户更需要
        // 时间与教室完整可见。
        val time = state.primary.timeRangeText.trim()
        views.setTextViewText(R.id.widget_focus_time, time)
        views.setTextViewText(R.id.widget_focus_location, state.primary.subtitle)
        views.setViewVisibility(
            R.id.widget_focus_time,
            if (time.isBlank()) View.GONE else View.VISIBLE,
        )
        views.setViewVisibility(
            R.id.widget_focus_location,
            if (state.primary.subtitle.isBlank()) View.GONE else View.VISIBLE,
        )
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
    internal fun bindCountdown(views: RemoteViews, state: WidgetState) {        val target = state.primary.countdownTargetAt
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
            // setChronometerCountDown 是 API 24 才有的 RemoteViews 方法；低版本上
            // 直接调用会在 launcher inflate 时抛 NoSuchMethodError，整只组件加载失败。
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                views.setChronometerCountDown(R.id.widget_focus_chronometer, true)
            }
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

}
