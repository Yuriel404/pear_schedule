package com.njustschedule.njust_schedule.widget

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 小组件布局只能用 RemoteViews 白名单里的 View。
 *
 * 踩过的坑（两次）：
 * 1. 今日时间轴用 `<View>` 画竖线 → launcher 显示「载入窗口小部件时出现问题」；
 * 2. 同一个布局又用 `<Space>` 做占位 → 同样整只组件加载失败。
 *
 * 两条都不是编译错误，只在桌面炸，所以用测试钉住。白名单**只收**
 * `@RemoteView` 标注过的类：`android.view.View` 和 `android.widget.Space`
 * 都不在其中（实测会抛 `InflateException: Error inflating class ...`），
 * 占位请用空 `TextView` + `layout_weight`。
 */
class WidgetLayoutSafetyTest {
    /** `@RemoteView` 标注过的类，也就是 RemoteViews 能 inflate 的集合。 */
    private val allowedViews = setOf(
        "LinearLayout",
        "RelativeLayout",
        "FrameLayout",
        "GridLayout",
        "TextView",
        "ImageView",
        "ImageButton",
        "Button",
        "Chronometer",
        "TextClock",
        "AnalogClock",
        "ProgressBar",
        "ListView",
        "GridView",
        "StackView",
        "ViewFlipper",
        "AdapterViewFlipper",
        "ViewStub",
    )

    @Test
    fun `widget layouts only use RemoteViews safe views`() {
        val layoutDir = File("src/main/res/layout")
        val layouts = layoutDir.listFiles { file ->
            file.name.startsWith("widget_") && file.name.endsWith(".xml")
        }
        assertTrue("没找到 widget 布局文件", !layouts.isNullOrEmpty())

        for (file in layouts!!) {
            // 先去掉 XML 注释再扫：注释里为了说明禁令常会写出 View 名字，
            // 那些不是真的控件，不能算违规。
            val source = file.readText().replace(Regex("""<!--.*?-->""", RegexOption.DOT_MATCHES_ALL), "")
            val tags = Regex("""<([A-Za-z][A-Za-z0-9_.]*)""")
                .findAll(source)
                .map { it.groupValues[1] }
                .toSet()
            val unsupported = tags.filterNot { it in allowedViews }
            assertTrue(
                "布局 ${file.name} 用了 RemoteViews 不支持的 View：" +
                    "${unsupported.joinToString()}（会显示「载入窗口小部件时出现问题」）",
                unsupported.isEmpty(),
            )
        }
    }
}
