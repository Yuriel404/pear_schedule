package com.njustschedule.njust_schedule.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 考试提醒的闹钟出口。
 *
 * 只做两件事：到点判定该不该提醒（[ExamNotificationManager.refresh]），然后
 * 重新预约下一个时刻。重启 / 改时间 / 换时区后系统会重新广播这些事件，闹钟
 * 本来会丢，必须在这里补排。
 */
class ExamReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            ExamNotificationManager.ACTION_TICK,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> {
                ExamNotificationManager.refresh(context)
                ExamNotificationManager.schedule(context)
            }
        }
    }
}
