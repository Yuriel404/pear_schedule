package com.njustschedule.njust_schedule

import android.app.Application

/**
 * 自定义 Application，只为一件事：在**任何进程启动的最早时刻**清理 prefs 毒数据。
 *
 * 为什么必须放在这里，而不是 MainActivity：
 * - Dart 的第一次 `SharedPreferences.getInstance()` 可能发生在没有界面的场景
 *   （后台同步 WorkManager 的 headless isolate 也会走到 `PreferencesService.open()`），
 *   那时不会创建 MainActivity；
 * - 而一旦读到毒数据，`getAll()` 直接抛异常，Dart 侧无法自愈。
 *
 * `Application.onCreate` 是进程启动后的第一个回调，早于任何 Dart 代码执行。
 */
class NjustScheduleApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        LegacyPrefsSanitizer.sanitize(this)
    }
}
