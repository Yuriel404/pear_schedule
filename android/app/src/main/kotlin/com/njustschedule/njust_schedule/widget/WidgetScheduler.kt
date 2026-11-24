package com.njustschedule.njust_schedule.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import com.njustschedule.njust_schedule.MainActivity
import java.util.Calendar

/** 统一直新四个小组件，并重新预约下一个时刻。 */
object WidgetUpdater {
    fun updateAll(context: Context) {
        TodayScheduleWidgetProvider.renderAll(context)
        TodayListWidgetProvider.renderAll(context)
        NextCourseWidgetProvider.renderAll(context)
        WeekOverviewWidgetProvider.renderAll(context)
        CourseNotificationManager.refresh(context)
        // 考试提醒有自己的闹钟（用户不加小组件也要能收到），这里只是在数据
        // 刚更新的时机顺带判定一次：正好落在提醒窗口内就立刻发，不用等下一次
        // 闹钟。重复调用安全，去重键会挡住重复通知。
        ExamNotificationManager.refresh(context)
        ExamNotificationManager.schedule(context)
        WidgetScheduler.schedule(context)
    }
}

/** 三个组件共用的点击入口：点任意位置回到课表主页。 */
object WidgetLaunch {
    fun apply(context: Context, views: android.widget.RemoteViews) {
        views.setOnClickPendingIntent(
            com.njustschedule.njust_schedule.R.id.widget_root,
            pendingIntent(context),
        )
    }

    fun pendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}

/**
 * 刷新调度：只消费纯状态机输出的边界时间，不做轮询。
 *
 * 系统默认的 updatePeriodMillis 最小 30 分钟，课程切换会明显滞后，所以关掉
 * 它、改用 AlarmManager 精确预约；Android 12+ 没有精确闹钟权限时退化为
 * setAndAllowWhileIdle，最多延迟十几分钟。
 */
object WidgetScheduler {
    const val ACTION_TICK = "com.njustschedule.njust_schedule.WIDGET_TICK"

    fun schedule(context: Context) {
        val nowMillis = System.currentTimeMillis()
        val data = WidgetStore.load(context)
        val state = WidgetStateResolver.resolve(
            data = data,
            config = WidgetConfigStore.load(context),
            now = nowMillis,
        )
        val whenMillis = state.nextRefreshAt.firstOrNull { it > nowMillis }
            ?: WidgetDates.tomorrowBoundary(nowMillis)

        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pending = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, TodayScheduleWidgetProvider::class.java).setAction(ACTION_TICK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                !manager.canScheduleExactAlarms()
            ) {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
            } else {
                manager.setExact(AlarmManager.RTC_WAKEUP, whenMillis, pending)
            }
        } catch (_: SecurityException) {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
        }
    }
}
