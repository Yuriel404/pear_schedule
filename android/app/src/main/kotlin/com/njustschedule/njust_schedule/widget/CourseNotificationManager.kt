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

/**
 * 课程提醒只覆盖两个有决策价值的窗口：
 * 1. 课前提醒，默认提前 25 分钟；
 * 2. 下课前提醒，仅下一节紧邻或用户开启时显示。
 *
 * 课程进行中的其余时间不发布通知。
 */
object CourseNotificationManager {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val ENABLED_KEY = "flutter.course_live_notification_enabled"

    /**
     * 提醒去重键集（已发出的 dedupKey）。
     *
     * **前缀必须不是 `flutter.`**：`shared_preferences_android` 只处理 `flutter.` 前缀的键，
     * 一旦发现值是 `Set` 就会做"Set → List"的兼容迁移，并把它 Java 序列化后写回。
     * 1.2.0/1.2.1 用 `flutter.` 前缀写过这个键，在集合只有 1 个元素时被迁移成
     * `java.util.Collections$SingletonList`，插件自己的白名单又拒收该类型，
     * 导致 `SharedPreferences.getInstance()` 整体抛异常（见
     * docs/SharedPreferences单元素列表故障分析.md）。搬到自己的命名空间后，
     * 插件永远不会碰它，`putStringSet` 完全安全。旧键由 [LegacyPrefsSanitizer] 清理。
     */
    private const val FIRED_KEYS_KEY = "njust.course_reminder_fired_keys"
    private const val CHANNEL_ID = "course_reminders_v2"
    private const val PRE_CLASS_ID = 7301
    private const val NEAR_END_ID = 7302
    private const val EXTRA_DEDUP_KEY = "course_reminder_dedup_key"

    fun isEnabled(context: Context): Boolean = prefs(context).getBoolean(ENABLED_KEY, false)

    fun refresh(context: Context) {
        if (!isEnabled(context) || !canPost(context)) {
            cancel(context)
            prefs(context).edit().remove(FIRED_KEYS_KEY).apply()
            return
        }
        val data = WidgetStore.load(context)
        if (data == null || !data.hasStartDate) {
            cancel(context)
            return
        }
        val desired = resolve(
            data = data,
            now = System.currentTimeMillis(),
            config = WidgetConfigStore.load(context),
        )
        if (desired == null) {
            cancel(context)
            return
        }

        if (desired.type == CourseReminderKind.PRE_CLASS) {
            cancelId(context, NEAR_END_ID)
        } else {
            cancelId(context, PRE_CLASS_ID)
        }
        val fired = firedKeys(context)
        // 每节课只提醒一次：fired 命中就跳过。原条件还要求通知仍在，结果重启后
        // 或用户清掉通知后，同一节课在课前窗口里会再响一次，与去重键集的意图矛盾。
        if (desired.dedupKey in fired) return

        post(
            context = context,
            notificationId = desired.notificationId,
            state = desired,
        )
        val updated = fired.toMutableSet()
        updated.add(desired.dedupKey)
        desired.suppressPreClassKey?.let(updated::add)
        val bounded = if (updated.size > 120) {
            // Set 无序，直接 takeLast 会随机丢键；按 key 排序后可复现，
            // dedupKey 自带时间与课程标识，字典序靠后的就是最近的一批。
            updated.sorted().takeLast(80).toSet()
        } else {
            updated
        }
        // 广播结束后进程随时可能被回收，关键去重记录同步落盘，避免重复提醒。
        prefs(context).edit().putStringSet(FIRED_KEYS_KEY, bounded).commit()
    }

    /**
     * 调试包专用：不依赖真实课表，发布一条课前 Live Update 样例。
     * 发布包始终返回 false。
     */
    fun showDeveloperPreview(context: Context): Boolean {
        if (!isDeveloperBuild(context) || !canPost(context)) return false
        post(
            context = context,
            notificationId = PRE_CLASS_ID,
            state = NotificationState(
                type = CourseReminderKind.PRE_CLASS,
                notificationId = PRE_CLASS_ID,
                dedupKey = "debug|preclass",
                courseId = "debug",
                startAt = 0L,
                title = "大学物理 即将上课",
                summary = "08:00-09:40  第四教学楼 402\n第1-2节",
                subText = "08:00 上课",
                detail = "08:00-09:40  第四教学楼 402\n第1-2节\n教师：测试教师",
                progressPercent = null,
                shortCriticalText = "即将开始",
                suppressPreClassKey = null,
            ),
        )
        return true
    }

    fun status(context: Context): Map<String, Any?> {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notification = previewNotification(context)
        val posted = manager.activeNotifications.firstOrNull {
            it.id == PRE_CLASS_ID || it.id == NEAR_END_ID
        }?.notification
        val promotableNotification = posted ?: notification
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
                promotableNotification?.hasPromotableCharacteristics() == true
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

    fun cancel(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(PRE_CLASS_ID)
        manager.cancel(NEAR_END_ID)
    }

    private fun resolve(
        data: WidgetData,
        now: Long,
        config: WidgetConfig,
    ): NotificationState? {
        val decision = computeCourseReminder(now, data.allCourses(), config) ?: return null
        when (decision.kind) {
            CourseReminderKind.NEAR_END -> {
                val active = decision.course
                val next = decision.nextCourse
                val remaining = active.endAt - now
                val nextLine = next?.let {
                    "下一节 ${it.start} ${it.title}  ${locationOf(it)}"
                }
                val detail = buildList {
                    add("还有${(remaining + 59_999L) / 60_000L}分钟下课")
                    add("${locationOf(active)}  ${active.sectionRangeText}")
                    if (nextLine != null) add(nextLine)
                }.joinToString("\n")
                val elapsed = (now - active.startAt).coerceAtLeast(0L)
                val duration = (active.endAt - active.startAt).coerceAtLeast(1L)
                return NotificationState(
                    type = CourseReminderKind.NEAR_END,
                    notificationId = NEAR_END_ID,
                    dedupKey = decision.dedupKey,
                    courseId = active.stableId,
                    startAt = active.startAt,
                    title = "${active.title} 即将下课",
                    summary = detail,
                    subText = "${active.end} 下课",
                    detail = detail,
                    progressPercent = ((elapsed * 100) / duration).toInt().coerceIn(0, 100),
                    shortCriticalText = "即将下课",
                    suppressPreClassKey = decision.suppressPreClassKey,
                )
            }

            CourseReminderKind.PRE_CLASS -> {
                val next = decision.course
                val countdown = WidgetCountdown.toStart(next.startAt, now)
                return NotificationState(
                    type = CourseReminderKind.PRE_CLASS,
                    notificationId = PRE_CLASS_ID,
                    dedupKey = decision.dedupKey,
                    courseId = next.stableId,
                    startAt = next.startAt,
                    // 课程名放前面：熄屏 / AOD / 锁屏上标题很窄，前面若先占掉
                    // 「即将上课」，截断后就只剩状态、看不到上的是什么课。
                    title = "${next.title} 即将上课",
                    summary = "${next.timeRangeText}  ${locationOf(next)}\n${next.sectionRangeText}",
                    subText = "${next.start} 上课",
                    detail = "${next.timeRangeText}  ${locationOf(next)}\n" +
                        "${next.sectionRangeText}\n$countdown",
                    progressPercent = null,
                    shortCriticalText = "即将开始",
                    suppressPreClassKey = null,
                )
            }
        }
    }

    private fun post(
        context: Context,
        notificationId: Int,
        state: NotificationState,
    ) {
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
            notificationId,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle(state.title)
            .setContentText(state.summary.lineSequence().firstOrNull().orEmpty())
            .setSubText(state.subText)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_EVENT)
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
        builder.getExtras().putString(EXTRA_DEDUP_KEY, state.dedupKey)

        val notification = builder.build()
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0 &&
            Build.VERSION.SDK_INT >= 36
        ) {
            val promotedKeys = notification.extras.keySet()
                .filter { it.contains("promot", ignoreCase = true) }
            Log.i(
                "CourseLiveUpdate",
                "type=${state.type} " +
                    "promotable=${notification.hasPromotableCharacteristics()} " +
                    "canPost=${manager.canPostPromotedNotifications()} " +
                    "flags=${notification.flags} extras=$promotedKeys",
            )
        }
        manager.notify(notificationId, notification)
    }

    private fun cancelId(context: Context, notificationId: Int) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(notificationId)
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
            "课程提醒",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "课前提醒与有条件下的下课前提醒"
            setShowBadge(false)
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
            .setCategory(Notification.CATEGORY_EVENT)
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

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun firedKeys(context: Context): Set<String> {
        val prefs = prefs(context)
        return try {
            prefs.getStringSet(FIRED_KEYS_KEY, emptySet()).orEmpty()
        } catch (e: Exception) {
            // 防御：如果这个键被写成了非 Set 类型（例如第三方或历史版本写成字符串），
            // getStringSet 会抛 ClassCastException，进而让整条提醒链路在广播里崩掉。
            // 丢弃去重记录，代价最多是重复提醒一次，但不能崩。
            prefs.edit().remove(FIRED_KEYS_KEY).apply()
            emptySet()
        }
    }

    private fun locationOf(course: WidgetCourse): String = when {
        course.location.isNotBlank() -> course.location
        course.online -> "线上"
        else -> "地点待定"
    }

    private data class NotificationState(
        val type: CourseReminderKind,
        val notificationId: Int,
        val dedupKey: String,
        val courseId: String,
        val startAt: Long,
        val title: String,
        val summary: String,
        val subText: String,
        val detail: String,
        val progressPercent: Int?,
        val shortCriticalText: String,
        val suppressPreClassKey: String?,
    )
}
