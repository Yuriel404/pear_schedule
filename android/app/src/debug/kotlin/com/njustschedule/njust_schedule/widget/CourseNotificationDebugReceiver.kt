package com.njustschedule.njust_schedule.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** 仅 debug 包注册：用 adb 触发一次通知刷新，验证原生 Live Update 展示。 */
class CourseNotificationDebugReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_SHOW_LIVE_UPDATE) {
            CourseNotificationManager.showDeveloperPreview(context)
        } else {
            CourseNotificationManager.refresh(context)
        }
        WidgetScheduler.schedule(context)
    }

    companion object {
        const val ACTION_SHOW_LIVE_UPDATE =
            "com.njustschedule.njust_schedule.DEBUG_SHOW_LIVE_UPDATE"
    }
}
