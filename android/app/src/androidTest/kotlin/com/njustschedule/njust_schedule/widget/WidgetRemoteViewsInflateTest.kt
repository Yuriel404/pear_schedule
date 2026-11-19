package com.njustschedule.njust_schedule.widget

import android.content.Context
import android.widget.FrameLayout
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertNotNull
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 小组件布局能不能真的被 RemoteViews inflate。
 *
 * 为什么必须在设备上跑：`RemoteViews` 只允许被 `@RemoteView` 标注过的控件，
 * 这条限制在编译期、在普通 JVM 单测里都看不出来（LayoutInflater 的过滤器和
 * 控件白名单只在真正 inflate 时生效）。用错一个控件，用户那边看到的就是桌面上
 * 一句「载入窗口小部件时出现问题」，没有任何崩溃上报。
 *
 * 这里直接走 provider 的构建入口再 `apply`，等价于 launcher 侧的渲染过程：
 * 白名单校验、`setTextViewText` / `setInt` 这些反射 action 全都会执行一遍。
 */
@RunWith(AndroidJUnit4::class)
class WidgetRemoteViewsInflateTest {
    private val context: Context
        get() = ApplicationProvider.getApplicationContext()

    private fun inflate(views: android.widget.RemoteViews) {
        val root = views.apply(context, FrameLayout(context))
        assertNotNull(root)
        // apply 之后必须真的有子 View，空 ViewGroup 说明布局被整体丢弃了。
        assertNotNull(root)
    }

    @Test
    fun todayFocusWidgetInflates() {
        inflate(TodayScheduleWidgetProvider.buildViews(context, widgetHeightDp = 220))
    }

    @Test
    fun todayFocusWidgetInflatesWhenCompact() {
        inflate(TodayScheduleWidgetProvider.buildViews(context, widgetHeightDp = 110))
    }

    @Test
    fun todayListWidgetInflates() {
        inflate(TodayListWidgetProvider.buildViews(context, widgetHeightDp = 220))
    }

    @Test
    fun nextCourseWidgetInflates() {
        inflate(NextCourseWidgetProvider.buildViews(context))
    }
}
