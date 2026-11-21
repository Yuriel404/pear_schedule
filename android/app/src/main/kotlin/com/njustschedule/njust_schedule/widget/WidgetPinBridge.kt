package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.os.Build

/**
 * App 内「添加到桌面」的桥接。
 *
 * Android 8.0 起官方提供 `requestPinAppWidget`：由系统桌面弹确认框，用户点
 * 「添加」才真正落到桌面。这比自己画一个组件面板可靠得多——桌面网格、尺寸
 * 换算、权限都归启动器管。
 *
 * 国内 ROM 的现实差异（不在代码里判断，只体现在返回值上）：
 * - MIUI / HyperOS：多数版本支持，但会先弹一个自家的「添加小部件」确认页；
 *   个别版本 `isRequestPinAppWidgetSupported()` 返回 false，只能手动加。
 * - ColorOS（OPPO / OnePlus / realme）：支持；早期版本把入口叫「卡片」。
 * - OriginOS（vivo / iQOO）：支持；面板里叫「原子组件」。
 * - EMUI / MagicOS（华为 / 荣耀）：支持；面板里叫「服务卡片」。
 *
 * 所以这里只回答三件事：能不能自动加、加了没有、桌面叫什么名字，
 * 具体引导文案由 Dart 侧按厂商拼。
 */
object WidgetPinBridge {
    const val CHANNEL = "njust_schedule/widget_pin"

    /** 键名与 Dart 侧 `WidgetProviderKind` 一一对应，改名要两边一起改。 */
    private val providers = linkedMapOf<String, Class<*>>(
        "today" to TodayScheduleWidgetProvider::class.java,
        "today_list" to TodayListWidgetProvider::class.java,
        "next" to NextCourseWidgetProvider::class.java,
        "week" to WeekOverviewWidgetProvider::class.java,
    )

    fun status(context: Context): Map<String, Any?> {
        val manager = AppWidgetManager.getInstance(context)
        val supported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            manager.isRequestPinAppWidgetSupported
        val installed = providers.filterValues { provider ->
            manager
                .getAppWidgetIds(ComponentName(context, provider))
                .isNotEmpty()
        }.keys.toList()
        return mapOf(
            "supported" to supported,
            "manufacturer" to (Build.MANUFACTURER ?: "").lowercase(),
            "installed" to installed,
        )
    }

    /**
     * 发起添加请求。
     *
     * 返回 `requested` 只代表系统接收了请求，用户还要在桌面弹窗里点确认；
     * 这里不等待确认结果，避免界面卡在一个可能永远不回来的回调上。
     */
    fun requestPin(context: Context, key: String): String {
        val provider = providers[key] ?: return "unknown_provider"
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "unsupported"
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return "unsupported"
        return try {
            val requested = manager.requestPinAppWidget(
                ComponentName(context, provider),
                null,
                null,
            )
            if (requested) "requested" else "unsupported"
        } catch (_: Exception) {
            // 个别 ROM 在这里抛 SecurityException（桌面快捷方式权限被关）。
            "failed"
        }
    }
}
