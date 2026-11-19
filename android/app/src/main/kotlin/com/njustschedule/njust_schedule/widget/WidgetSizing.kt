package com.njustschedule.njust_schedule.widget

import android.appwidget.AppWidgetManager

/** 组件实例的当前高度（dp），决定右栏能放几行。 */
internal object WidgetSizing {
    /** 取不到时按 4×2 的 110dp 兜底，宁可少显示一行也不要把文字压扁。 */
    const val DefaultHeightDp = 110

    fun heightDp(manager: AppWidgetManager, appWidgetId: Int): Int =
        manager
            .getAppWidgetOptions(appWidgetId)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, DefaultHeightDp)
}
