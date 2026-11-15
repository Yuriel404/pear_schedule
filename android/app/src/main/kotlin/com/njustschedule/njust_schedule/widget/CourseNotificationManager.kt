package com.njustschedule.njust_schedule.widget

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import com.njustschedule.njust_schedule.MainActivity
import com.njustschedule.njust_schedule.R
import java.util.Calendar

/**
 * Android 课程实时通知。
 *
 * Android 没有统一的「灵动岛」；这里使用常驻状态通知，在锁屏和通知中心
 * 持续显示当前 / 下一节课程，并在 Android 16+ 请求系统把它提升为 Live Update。
 * 通知内容直接读取桌面小组件共享的本地课表快照，所以 App 被杀掉后，
 * WidgetScheduler 在课程边界触发时仍然可以刷新它。
 */
object CourseNotificationManager {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val PREF_KEY = "flutter.course_live_notification_enabled"
    private const val CHANNEL_ID = "course_live_status"
    private const val NOTIFICATION_ID = 7301

    fun isEnabled(context: Context): Boolean =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(PREF_KEY, false)

    fun refresh(context: Context) {
        if (!isEnabled(context) || !canPost(context)) {
            cancel(context)
            return
        }
        val state = resolve(context) ?: run {
            cancel(context)
            return
        }
        post(context, state)
    }

    /**
     * 调试包专用：不依赖真实课表与时间窗口，强制发布一条可检查的 Live Update。
     * 发布包始终返回 false，避免开发入口泄漏。
     */
    fun showDeveloperPreview(context: Context): Boolean {
        if (!isDeveloperBuild(context) || !canPost(context)) return false
        post(
            context,
            NotificationState(
                title = "上课中 大学物理",
                summary = "10:00-10:45  第四教学楼 402\n测试教师",
                subText = "10:45 下课",
                detail = "10:00-10:45  第四教学楼 402\n" +
                    "教师：测试教师\n" +
                    "这是梨课程开发者模式生成的测试课程。",
                progressPercent = 42,
                shortCriticalText = "上课中",
            ),
        )
        return true
    }

    fun status(context: Context): Map<String, Any?> {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notification = previewNotification(context)
        val posted = manager.activeNotifications
            .firstOrNull { it.id == NOTIFICATION_ID }
            ?.notification
        return mapOf(
            "sdk_int" to Build.VERSION.SDK_INT,
            "developer_build" to isDeveloperBuild(context),
            "notification_permission" to canPost(context),
            "can_post_promoted" to if (Build.VERSION.SDK_INT >= 36) {
                manager.canPostPromotedNotifications()
            } else {
                false
            },
            "promotable" to if (Build.VERSION.SDK_INT >= 36) {
                notification?.hasPromotableCharacteristics() == true
            } else {
                false
            },
            "request_api" to promotedRequestApiAvailable(),
            "promoted" to if (Build.VERSION.SDK_INT >= 36) {
                posted?.flags?.and(Notification.FLAG_PROMOTED_ONGOING) ==
                    Notification.FLAG_PROMOTED_ONGOING
            } else {
                false
            },
        )
    }

    private fun post(context: Context, state: NotificationState) {
        ensureChannel(context)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            NOTIFICATION_ID,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle(state.title)
            .setContentText(state.summary)
            .setSubText(state.subText)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_STATUS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setColor(context.getColor(R.color.widget_brand))

        if (Build.VERSION.SDK_INT >= 36 && state.progressPercent != null) {
            val progressStyle = Notification.ProgressStyle()
                .setStyledByProgress(true)
                .setProgress(state.progressPercent)
                .addProgressSegment(
                    Notification.ProgressStyle.Segment(100)
                        .setColor(context.getColor(R.color.widget_brand)),
                )
            builder.setStyle(progressStyle)
        } else {
            builder.setStyle(Notification.BigTextStyle().bigText(state.detail))
        }
        if (Build.VERSION.SDK_INT >= 36) {
            builder.setShortCriticalText(state.shortCriticalText)
        } else if (state.progressPercent != null) {
            builder.setProgress(100, state.progressPercent, false)
        }
        requestPromotedOngoing(builder)

        val notification = builder.build()
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0 &&
            Build.VERSION.SDK_INT >= 36
        ) {
            val promotedKeys = notification.extras.keySet()
                .filter { it.contains("promot", ignoreCase = true) }
            Log.i(
                "CourseLiveUpdate",
                "promotable=${notification.hasPromotableCharacteristics()} " +
                    "canPost=${manager.canPostPromotedNotifications()} " +
                    "flags=${notification.flags} " +
                    "extras=$promotedKeys",
            )
        }
        manager.notify(NOTIFICATION_ID, notification)
    }

    fun cancel(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(NOTIFICATION_ID)
    }

    private fun canPost(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "课程实时通知",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "在状态栏和锁屏显示当前或下一节课程"
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    private fun previewNotification(context: Context): Notification? {
        if (Build.VERSION.SDK_INT < 36) return null
        ensureChannel(context)
        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle("Live Update 资格检查")
            .setContentText("梨课程开发者模式")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_STATUS)
            .setStyle(
                Notification.ProgressStyle()
                    .setStyledByProgress(true)
                    .setProgress(42)
                    .addProgressSegment(
                        Notification.ProgressStyle.Segment(100)
                            .setColor(context.getColor(R.color.widget_brand)),
                    ),
            )
            .setShortCriticalText("测试")
        requestPromotedOngoing(builder)
        return builder.build()
    }

    private fun isDeveloperBuild(context: Context): Boolean =
        context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0

    /** Android 16 起主动申请系统 Live Update 展示位；旧系统忽略。 */
    private fun requestPromotedOngoing(builder: Notification.Builder) {
        if (Build.VERSION.SDK_INT < 36) return
        try {
            Notification.Builder::class.java
                .getMethod("setRequestPromotedOngoing", Boolean::class.javaPrimitiveType)
                .invoke(builder, true)
        } catch (_: Exception) {
            // 普通 Android 16 或未实现扩展 API 的厂商 ROM 会走到这里。
        }
    }

    private fun promotedRequestApiAvailable(): Boolean {
        if (Build.VERSION.SDK_INT < 36) return false
        return try {
            Notification.Builder::class.java.getMethod(
                "setRequestPromotedOngoing",
                Boolean::class.javaPrimitiveType,
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun resolve(context: Context): NotificationState? {
        val data = WidgetStore.load(context) ?: return null
        if (!data.hasStartDate) return null
        val calendar = Calendar.getInstance()
        val today = WidgetDates.format(calendar)
        val now = calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE)
        val timed = data.coursesOn(today)
            .filter { !it.online && it.startMinutes != null && it.endMinutes != null }
            .sortedBy { it.startMinutes!! }
        val current = timed.filter { now >= it.startMinutes!! && now < it.endMinutes!! }
        val next = timed.firstOrNull { now < it.startMinutes!! }

        if (current.size > 1) {
            val first = current[0]
            val second = current[1]
            return NotificationState(
                title = "课程冲突",
                summary = "${first.title} / ${second.title}\n" +
                    "${first.start}-${first.end}\n" +
                    "${locationOf(first)} / ${locationOf(second)}",
                subText = "点击确认教室",
                detail = "${first.title}：${courseDetails(first)}\n" +
                    "${second.title}：${courseDetails(second)}\n" +
                    "同一时段有两门课，请打开梨课程确认以哪一门为准。",
                progressPercent = null,
                shortCriticalText = "冲突",
            )
        }
        val active = current.firstOrNull()
        if (active != null) {
            val start = active.startMinutes ?: return null
            val end = active.endMinutes ?: return null
            val duration = (end - start).coerceAtLeast(1)
            val elapsed = (now - start).coerceIn(0, duration)
            val progress = elapsed * 100 / duration
            val remaining = (end - now).coerceAtLeast(0)
            val nextLine = next?.let {
                "下一节 ${it.start}-${it.end}\n${it.title} ${locationOf(it)}"
            } ?: "今天后续没有课程"
            return NotificationState(
                title = "${if (remaining <= 10) "即将下课" else "上课中"} ${active.title}",
                summary = "${active.start}-${active.end}  ${locationOf(active)}\n" +
                    teacherOf(active),
                subText = "${active.end} 下课",
                detail = "${courseDetails(active)}\n$nextLine",
                progressPercent = progress,
                shortCriticalText = if (remaining <= 10) "即将下课" else "上课中",
            )
        }

        if (next == null || next.startMinutes!! - now > 30) return null
        return NotificationState(
            title = "即将上课 ${next.title}",
            summary = "${next.start}-${next.end}  ${locationOf(next)}\n" +
                teacherOf(next),
            subText = "${next.start} 上课",
            detail = "${courseDetails(next)}\n今天共 ${timed.size} 节课",
            progressPercent = null,
            shortCriticalText = "待上课",
        )
    }

    private fun courseDetails(course: WidgetCourse): String {
        return "${course.start}-${course.end}  ${locationOf(course)}\n" +
            "教师：${teacherOf(course)}"
    }

    private fun locationOf(course: WidgetCourse): String =
        course.location.ifBlank { "地点待定" }

    private fun teacherOf(course: WidgetCourse): String =
        course.teacher.ifBlank { "教师待定" }

    private data class NotificationState(
        val title: String,
        val summary: String,
        val subText: String,
        val detail: String,
        val progressPercent: Int?,
        val shortCriticalText: String,
    )
}
