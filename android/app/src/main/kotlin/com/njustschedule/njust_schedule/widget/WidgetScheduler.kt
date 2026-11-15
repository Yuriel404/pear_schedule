package com.njustschedule.njust_schedule.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import com.njustschedule.njust_schedule.MainActivity
import java.util.Calendar

/** 统一直新三个小组件，并重新预约下一个时刻。 */
object WidgetUpdater {
    fun updateAll(context: Context) {
        TodayScheduleWidgetProvider.renderAll(context)
        NextCourseWidgetProvider.renderAll(context)
        WeekOverviewWidgetProvider.renderAll(context)
        CourseNotificationManager.refresh(context)
        WidgetScheduler.schedule(context)
    }
}

/** 三个组件共用的点击入口：点任意位置回到课表主页。 */
object WidgetLaunch {
    fun apply(context: Context, views: android.widget.RemoteViews) {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(com.njustschedule.njust_schedule.R.id.widget_root, pending)
    }
}

/**
 * 刷新调度：只在「上课 / 下课」时刻与跨天零点各醒一次，不做常驻。
 *
 * 系统默认的 updatePeriodMillis 最小 30 分钟，课程切换会明显滞后，所以关掉
 * 它、改用 AlarmManager 精确预约；Android 12+ 没有精确闹钟权限时退化为
 * setAndAllowWhileIdle，最多延迟十几分钟。
 */
object WidgetScheduler {
    const val ACTION_TICK = "com.njustschedule.njust_schedule.WIDGET_TICK"

    fun schedule(context: Context) {
        val data = WidgetStore.load(context) ?: return
        val calendar = Calendar.getInstance()
        val today = WidgetDates.format(calendar)
        val nowMinutes = calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE)
        val nowMillis = calendar.timeInMillis
        val courses = data.coursesOn(today).filter {
            !it.online && it.startMinutes != null && it.endMinutes != null
        }

        var triggerAt: Long? = null
        val notificationEnabled = CourseNotificationManager.isEnabled(context)
        for (course in courses) {
            val boundaries = mutableListOf(course.startMinutes, course.endMinutes)
            if (notificationEnabled) {
                course.startMinutes?.let { boundaries.add(it - 30) }
                course.endMinutes?.let { boundaries.add(it - 10) }
            }
            for (minutes in boundaries) {
                if (minutes == null || minutes <= nowMinutes) continue
                val target = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, minutes / 60)
                    set(Calendar.MINUTE, minutes % 60)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }.timeInMillis
                if (target > nowMillis && (triggerAt == null || target < triggerAt)) {
                    triggerAt = target
                }
            }
        }

        // 跨天也要刷新：即使第二天没课，日期与状态文案也得变。
        val tomorrow = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 5)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val whenMillis = minOf(triggerAt ?: Long.MAX_VALUE, tomorrow)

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
