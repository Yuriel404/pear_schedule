package com.njustschedule.njust_schedule

import android.content.Context
import android.util.Log
import org.json.JSONObject

/**
 * 冷启动第二阶段（原生覆盖层）的开关配置，来自 APK 内的
 * `assets/splash_config.json`（源文件：`android/app/src/main/assets/splash_config.json`）。
 *
 * ```json
 * {
 *   "enabled": true,
 *   "showImage": true,
 *   "showText": true
 * }
 * ```
 *
 * - `enabled`：false 时整段阶段二画面都不显示（系统启动画面退场后直接进 Flutter）；
 * - `showImage`：false 时隐藏阶段二的图片，只保留文字；
 * - `showText`：false 时隐藏阶段二的标题与副标题，只保留图片。
 *
 * 两个内容开关都为 false 时等同于 `enabled=false`。
 * 文件缺失、字段缺失或 JSON 非法时，使用全开的默认值，保持原有启动表现。
 * 修改这个文件后需要重新构建 APK 才会生效（每次冷启动读取一次）。
 */
internal data class SplashStage2Config(
    val enabled: Boolean = true,
    val showImage: Boolean = true,
    val showText: Boolean = true,
) {
    /** 是否有任何内容可显示；没有内容时直接跳过覆盖层，不展示空背景。 */
    val hasVisibleContent: Boolean
        get() = enabled && (showImage || showText)

    companion object {
        const val ASSET_NAME = "splash_config.json"
        private const val TAG = "LaunchSplash"
        private val defaults = SplashStage2Config()

        fun load(context: Context): SplashStage2Config {
            return try {
                val text = context.assets.open(ASSET_NAME)
                    .bufferedReader(Charsets.UTF_8)
                    .use { it.readText() }
                parse(text)
            } catch (error: Exception) {
                Log.w(TAG, "读取 $ASSET_NAME 失败，使用默认配置", error)
                defaults
            }
        }

        fun parse(text: String): SplashStage2Config {
            return try {
                val json = JSONObject(text)
                SplashStage2Config(
                    enabled = json.optBoolean("enabled", true),
                    showImage = json.optBoolean("showImage", true),
                    showText = json.optBoolean("showText", true),
                )
            } catch (error: Exception) {
                Log.w(TAG, "$ASSET_NAME 格式错误，使用默认配置", error)
                defaults
            }
        }
    }
}
