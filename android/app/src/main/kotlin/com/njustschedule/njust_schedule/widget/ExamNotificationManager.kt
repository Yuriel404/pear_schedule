package com.njustschedule.njust_schedule.widget

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.njustschedule.njust_schedule.MainActivity
import com.njustschedule.njust_schedule.R
import java.util.Calendar

/**
 * 考前提醒：开考前 N 天一条，开考前 60 / 30 / 15 分钟各一条。
 *
 * 与课程提醒（[CourseNotificationManager]）是两套独立机制：
 * - 课程提醒只在有小组件时才有调度（刷新点由小组件状态机算出）；
 * - 考试提醒必须有独立的闹钟，用户没添加小组件也要能收到，所以这里自己
 *   预约 [AlarmManager]，由 [ExamReminderReceiver] 到点唤醒。
 *
 * 数据源仍是小组件那份 JSON（[WidgetStore]）：考试由 Flutter 侧统一归一化，
 * 原生只负责「什么时候响、响什么」。
 *
 * 三档分钟数不提供单独开关，只有一个总开关：用户要的是「开考前一定会提醒」，
 * 能一档一档关掉就失去意义了。
 */
object ExamNotificationManager {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val ENABLED_KEY = "flutter.exam_reminder_enabled"
    private const val DAYS_BEFORE_KEY = "flutter.exam_reminder_days_before"

    /**
     * 已发出的去重键。
     *
     * 前缀刻意不是 `flutter.`：shared_preferences_android 会把带该前缀的 Set
     * 做兼容迁移，单元素时可能写成插件读不了的类型（详见
     * docs/SharedPreferences单元素列表故障分析.md）。放到自己的命名空间后
     * 插件永远不会碰它。
     */
    private const val FIRED_KEYS_KEY = "njust.exam_reminder_fired_keys"

    private const val CHANNEL_ID = "exam_reminders_v1"
    private const val DAY_BEFORE_NOTIFICATION_ID = 7401

    /** 60/30/15 共用一条通知：后一档覆盖前一档，通知栏只留最新的那条。 */
    private const val APPROACHING_NOTIFICATION_ID = 7402

    private const val REQUEST_CODE = 7981
    const val ACTION_TICK = "com.njustschedule.njust_schedule.EXAM_TICK"

    /** 点通知要落在考试页；MainActivity 把它转给 Flutter。 */
    const val EXTRA_ROUTE = "njust_route"
    const val ROUTE_EXAMS = "exams"

    /** 提前 N 天那条固定在这个整点发。 */
    private const val DAY_BEFORE_HOUR = 9

    /** 三档提醒，升序：越靠前越紧急，补发时优先选最接近的档位。 */
    private val APPROACH_LEADS = intArrayOf(15, 30, 60)

    /** 合法提前天数，与 Dart 侧 `examReminderDayOptions` 一一对应。 */
    private val DAY_OPTIONS = intArrayOf(0, 1, 2, 3, 7)

    fun isEnabled(context: Context): Boolean =
        prefs(context).getBoolean(ENABLED_KEY, true)

    fun daysBefore(context: Context): Int {
        val raw = prefs(context).getString(DAYS_BEFORE_KEY, null)?.toIntOrNull()
        return if (raw != null && raw in DAY_OPTIONS) raw else 1
    }

    /**
     * 到点就发：一次只发一条，剩下的等下一次 tick。
     *
     * 闹钟在 Doze 下可能延迟十几分钟，所以判定用的是「窗口」而不是「等于某个
     * 时刻」：只要还处在某个未发过的档位窗口里就补发；补发取最紧急的档位，
     * 避免一次连响三次。
     */
    fun refresh(context: Context) {
        if (!isEnabled(context) || !canPost(context)) {
            cancel(context)
            prefs(context).edit().remove(FIRED_KEYS_KEY).apply()
            return
        }
        val data = WidgetStore.load(context) ?: run {
            cancel(context)
            return
        }
        val now = System.currentTimeMillis()
        val fired = firedKeys(context)
        val days = daysBefore(context)

        val approaching = resolveApproaching(data.upcomingExams(now), now, fired)
        if (approaching != null) {
            postApproaching(context, approaching.exam, approaching.lead)
            markFired(context, fired + approaching.key, data)
            return
        }

        val dayBefore = resolveDayBefore(data.upcomingExams(now), now, days, fired)
        if (dayBefore != null) {
            postDayBefore(context, dayBefore.exam)
            markFired(context, fired + dayBefore.key, data)
            return
        }

        // 没有要发的也顺手清理一次：考试删掉 / 改期后，旧去重键不该永久留着。
        val alive = aliveKeys(data)
        val cleaned = fired.filter { it in alive }
        if (cleaned.size != fired.size) {
            prefs(context).edit().putStringSet(FIRED_KEYS_KEY, cleaned.toSet()).apply()
        }
    }

    /**
     * 下一次需要唤醒的时刻；没有待处理考试时返回 null。
     *
     * 除了各档提醒时刻，还把开考时刻本身算进去：那一下用来清理过期去重键。
     */
    fun nextTriggerAt(context: Context, now: Long): Long? {
        if (!isEnabled(context)) return null
        val data = WidgetStore.load(context) ?: return null
        val days = daysBefore(context)
        val points = ArrayList<Long>()
        for (exam in data.upcomingExams(now)) {
            for (lead in APPROACH_LEADS) {
                val at = exam.startAt - lead * 60_000L
                if (at > now) points.add(at)
            }
            if (days > 0) {
                val at = dayBeforeAt(exam, days)
                if (at > now) points.add(at)
            }
            points.add(exam.startAt)
        }
        return points.minOrNull()
    }

    /** 预约下一个触发点。没有可触发时刻时撤下闹钟。 */
    fun schedule(context: Context) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val now = System.currentTimeMillis()
        val at = nextTriggerAt(context, now)
        val pending = pendingIntent(context)
        if (at == null) {
            manager.cancel(pending)
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                !manager.canScheduleExactAlarms()
            ) {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
            } else {
                manager.setExact(AlarmManager.RTC_WAKEUP, at, pending)
            }
        } catch (_: SecurityException) {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        }
    }

    fun cancel(context: Context) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        manager.cancel(pendingIntent(context))
        val notificationManager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.cancel(DAY_BEFORE_NOTIFICATION_ID)
        notificationManager.cancel(APPROACHING_NOTIFICATION_ID)
    }

    private fun pendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, ExamReminderReceiver::class.java).setAction(ACTION_TICK),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private data class Decision(val exam: WidgetExam, val lead: Int, val key: String)

    private fun resolveApproaching(
        exams: List<WidgetExam>,
        now: Long,
        fired: Set<String>,
    ): Decision? {
        for (exam in exams) {
            if (now >= exam.startAt) continue
            for (lead in APPROACH_LEADS) {
                if (now < exam.startAt - lead * 60_000L) continue
                val key = approachingKey(exam, lead)
                if (key !in fired) return Decision(exam, lead, key)
            }
        }
        return null
    }

    private fun resolveDayBefore(
        exams: List<WidgetExam>,
        now: Long,
        days: Int,
        fired: Set<String>,
    ): Decision? {
        if (days <= 0) return null
        for (exam in exams) {
            if (now >= exam.startAt) continue
            // 开考前 1 小时内交给 60/30/15 三档，避免同一场考试连着弹两条。
            if (now >= exam.startAt - 60 * 60_000L) continue
            if (now < dayBeforeAt(exam, days)) continue
            val key = dayBeforeKey(exam, days)
            if (key !in fired) return Decision(exam, 0, key)
        }
        return null
    }

    private fun approachingKey(exam: WidgetExam, lead: Int): String =
        "${exam.stableId}|APPROACH|$lead|${exam.startAt}"

    private fun dayBeforeKey(exam: WidgetExam, days: Int): String =
        "${exam.stableId}|DAY_BEFORE|$days|${exam.startAt}"

    /** N 天前的 [DAY_BEFORE_HOUR] 点。用本地时区，跟用户看到的日期一致。 */
    private fun dayBeforeAt(exam: WidgetExam, days: Int): Long {
        val calendar = Calendar.getInstance().apply {
            timeInMillis = exam.startAt
            add(Calendar.DAY_OF_YEAR, -days)
            set(Calendar.HOUR_OF_DAY, DAY_BEFORE_HOUR)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        return calendar.timeInMillis
    }

    private fun dayLabel(exam: WidgetExam): String {
        val calendar = Calendar.getInstance().apply { timeInMillis = exam.startAt }
        return "${calendar.get(Calendar.MONTH) + 1}月${calendar.get(Calendar.DAY_OF_MONTH)}日"
    }

    /**
     * 通知文案刻意不写「还有 X 分钟」这类会随延迟失准的相对量：
     * 闹钟在 Doze 下可能晚到，标题里的数字一旦错了比没有更糟。
     */
    private fun postApproaching(context: Context, exam: WidgetExam, lead: Int) {
        val detail = examDetail(exam)
        post(
            context = context,
            notificationId = APPROACHING_NOTIFICATION_ID,
            title = "梨课程-考试提醒 ${exam.title}",
            body = "${dayLabel(exam)} ${exam.start} 开考",
            detail = detail,
            subText = "距开考不足 ${leadLabel(lead)}",
        )
    }

    /** 60 → 1 小时；30/15 → 30 分钟 / 15 分钟。延迟送达时也还说得出话。 */
    private fun leadLabel(lead: Int): String =
        if (lead >= 60) "1 小时" else "$lead 分钟"

    private fun postDayBefore(context: Context, exam: WidgetExam) {
        val detail = examDetail(exam)
        post(
            context = context,
            notificationId = DAY_BEFORE_NOTIFICATION_ID,
            title = "梨课程-考试提醒 ${exam.title}",
            body = "${dayLabel(exam)} ${exam.start} 开考",
            detail = detail,
            subText = "考试提醒",
        )
    }

    private fun post(
        context: Context,
        notificationId: Int,
        title: String,
        body: String,
        detail: String,
        subText: String,
    ) {
        ensureChannel(context)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_ROUTE, ROUTE_EXAMS)
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            notificationId,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle(title)
            .setContentText(body)
            .setSubText(subText)
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setOnlyAlertOnce(false)
            .setCategory(Notification.CATEGORY_EVENT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setColor(context.getColor(R.color.widget_brand))
            .setStyle(Notification.BigTextStyle().bigText(listOf(body, detail).filter { it.isNotBlank() }.joinToString("\n")))

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(notificationId, builder.build())
    }

    /** 通知展开后的明细：时间与考场一行，任课教师单独一行。 */
    private fun examDetail(exam: WidgetExam): String = buildList {
        add("${exam.timeRangeText}  ${exam.locationText}".trim())
        if (exam.teacher.isNotBlank()) add("任课教师 ${exam.teacher.trim()}")
    }.joinToString("\n")

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "考试提醒",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "开考前按设定时间提醒"
            },
        )
    }

    private fun canPost(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return manager.areNotificationsEnabled()
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun firedKeys(context: Context): Set<String> =
        prefs(context).getStringSet(FIRED_KEYS_KEY, emptySet())?.toSet().orEmpty()

    /** 只保留仍与现存考试相关的键，避免考试删掉后集合只增不减。 */
    private fun aliveKeys(data: WidgetData): Set<String> =
        data.exams.flatMap { exam ->
            buildList {
                for (lead in APPROACH_LEADS) add(approachingKey(exam, lead))
                for (option in DAY_OPTIONS) if (option > 0) add(dayBeforeKey(exam, option))
            }
        }.toSet()

    /**
     * 落盘去重键。
     *
     * 只保留仍与现存考试相关的键（[keys] 里已作废的顺手丢掉），组大小上限沿用
     * 课程提醒的做法：按字典序截断而不是随机丢，保证行为可复现。
     */
    private fun markFired(context: Context, keys: Set<String>, data: WidgetData) {
        val alive = aliveKeys(data)
        val bounded = keys.filter { it in alive }
        val capped = if (bounded.size > 160) {
            bounded.sorted().takeLast(120).toSet()
        } else {
            bounded.toSet()
        }
        prefs(context).edit().putStringSet(FIRED_KEYS_KEY, capped).commit()
    }
}
