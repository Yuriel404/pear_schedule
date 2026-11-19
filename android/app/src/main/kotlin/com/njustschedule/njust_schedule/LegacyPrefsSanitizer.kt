package com.njustschedule.njust_schedule

import android.content.Context
import android.util.Log

/**
 * 清理 1.2.0 / 1.2.1 留在 Flutter prefs 里的"毒数据"。
 *
 * 背景（完整分析见 `docs/SharedPreferences单元素列表故障分析.md`）：
 *
 * 1. `CourseNotificationManager` 曾经把提醒去重集合用 `putStringSet` 写进
 *    `FlutterSharedPreferences` 的 `flutter.course_reminder_fired_keys`；
 * 2. `shared_preferences_android` 读到 `Set` 会做兼容迁移，而
 *    `(value as Set<String>).toList()` 在**单元素**时返回
 *    `java.util.Collections$SingletonList`，于是这个类型被 Java 序列化后写回磁盘；
 * 3. 插件自己的 `StringListObjectInputStream` 白名单不收这个类型，下次读取直接
 *    `throw ClassNotFoundException`，导致 Dart 侧 `SharedPreferences.getInstance()`
 *    整体失败（用户表现为设置全部回到默认）。
 *
 * 关键在于：**中毒用户没法自救**——Dart 连 prefs 实例都拿不到，无法 remove。
 * 所以必须由原生在 Dart 第一次读 prefs 之前清掉，Application.onCreate 是最早的时机。
 *
 * 该键在新版本里已经搬到 `njust.course_reminder_fired_keys`（不带 `flutter.` 前缀，
 * 不再被插件扫到），所以这里无条件删除旧键，不需要保留任何数据。
 */
internal object LegacyPrefsSanitizer {
    private const val TAG = "LegacyPrefsSanitizer"

    /** 与 Flutter 共用的 prefs 文件名。 */
    private const val PREFS_NAME = "FlutterSharedPreferences"

    /** 1.2.0 / 1.2.1 使用的去重键，落在插件的命名空间里。 */
    private const val LEGACY_FIRED_KEYS = "flutter.course_reminder_fired_keys"

    /** 幂等；任何异常都不允许阻断进程启动。 */
    fun sanitize(context: Context) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.contains(LEGACY_FIRED_KEYS)) return
            // 用 commit 而不是 apply：必须保证在 Dart 侧第一次 getAll 之前落盘，
            // 否则这一次启动仍会抛异常。单键删除，同步写代价可忽略。
            val ok = prefs.edit().remove(LEGACY_FIRED_KEYS).commit()
            if (!ok) {
                Log.w(TAG, "移除 $LEGACY_FIRED_KEYS 失败，下次启动会重试")
            }
        } catch (t: Throwable) {
            Log.w(TAG, "清理旧课程提醒去重键时出错", t)
        }
    }
}
