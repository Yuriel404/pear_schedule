package com.njustschedule.njust_schedule

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.view.animation.DecelerateInterpolator
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener

/**
 * 冷启动第二阶段（原生层）：
 *
 *  1. Android 12+ 系统启动画面：应用图标（LaunchTheme，由系统绘制）。
 *  2. 本类显示的自定义画面：图片 + 文字，作为覆盖层盖在 FlutterView 之上。
 *     此时 FlutterActivity 已经创建 FlutterEngine 并开始执行 Dart，
 *     引擎初始化（Dart isolate、框架初始化、首帧构建）与阶段二画面同时进行。
 *  3. Flutter 画出首帧后（[FlutterUiDisplayListener.onFlutterUiDisplayed]），
 *     在满足最短展示时长后淡出覆盖层，把画面交给 Flutter UI。
 *
 * 不新增 Activity、不缓存引擎，所以深链、通知路由、返回栈与引擎生命周期
 * 都和原来完全一致。
 *
 * 自定义方式：
 *  - 显示开关：`android/app/src/main/assets/splash_config.json`（见 [SplashStage2Config]）。
 *    `enabled=false` 跳过整个阶段二画面，`showImage=false` 隐藏图片（保留文字），
 *    `showText=false` 隐藏文字（保留图片）。修改后重新构建 APK 生效。
 *  - 换图：改 `res/layout/splash_stage2.xml` 里 ImageView 的 `android:src`
 *    （或直接替换 `res/drawable-xxhdpi/splash_stage2_logo.png`，
 *    这是从 launch_logo 去掉白底得到的透明底版本）。
 *  - 换字：改 `res/values/strings.xml` 的 `splash_stage2_title` /
 *    `splash_stage2_subtitle`。
 *  - 时长：改下面 [MIN_VISIBLE_MS]、[FADE_IN_MS]、[FADE_OUT_MS]。
 */
class LaunchSplashOverlay(private val activity: MainActivity) : FlutterUiDisplayListener {
    private val handler = Handler(Looper.getMainLooper())
    private var overlay: View? = null
    private var flutterView: FlutterView? = null
    private var overlayVisibleAt = -1L
    private var firstFrameAt = -1L
    private var timedOut = false
    private var revealing = false
    private var finished = false

    private val revealRunnable = Runnable { revealNow() }

    /** 在 `super.onCreate` 之后调用：把覆盖层加到 FlutterView 之上并开始等待首帧。 */
    fun show() {
        if (overlay != null || finished) return
        val config = SplashStage2Config.load(activity)
        Log.d(
            TAG,
            "stage2 config: enabled=${config.enabled}, " +
                "showImage=${config.showImage}, showText=${config.showText}",
        )
        if (!config.hasVisibleContent) {
            Log.d(TAG, "stage2 skipped by $SplashStage2Config.ASSET_NAME")
            return
        }
        val content = activity.findViewById<ViewGroup>(android.R.id.content) ?: return
        val view = LayoutInflater.from(activity)
            .inflate(R.layout.splash_stage2, content, false)
        if (!config.showImage) {
            view.findViewById<View>(R.id.splash_stage2_image).visibility = View.GONE
        }
        if (!config.showText) {
            view.findViewById<View>(R.id.splash_stage2_title).visibility = View.GONE
            view.findViewById<View>(R.id.splash_stage2_subtitle).visibility = View.GONE
        }
        content.addView(
            view,
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )
        overlay = view
        Log.d(TAG, "stage2 overlay attached")

        val contentView = view.findViewById<View>(R.id.splash_stage2_content)
        val density = activity.resources.displayMetrics.density
        contentView.alpha = 0f
        contentView.translationY = 8f * density

        // 背景铺满全屏（含系统栏区域），内容只在安全区域内居中。
        ViewCompat.setOnApplyWindowInsetsListener(view) { v, insets ->
            val bars = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout(),
            )
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }

        // 以「真正画出第一帧」的时刻作为最短展示时长的起点，而不是 show() 被调用的时刻。
        view.viewTreeObserver.addOnPreDrawListener(
            object : ViewTreeObserver.OnPreDrawListener {
                override fun onPreDraw(): Boolean {
                    if (view.viewTreeObserver.isAlive) {
                        view.viewTreeObserver.removeOnPreDrawListener(this)
                    }
                    onOverlayDrawn(contentView)
                    return true
                }
            },
        )

        // 兜底：引擎异常或首帧迟迟不来时也把画面交还给 Flutter，避免一直盖住。
        handler.postDelayed({ onTimeout() }, MAX_VISIBLE_MS)

        val found = findFlutterView(content)
        flutterView = found
        if (found == null) {
            // 找不到 FlutterView 时不要卡住启动：按超时逻辑处理。
            onTimeout()
            return
        }
        if (found.hasRenderedFirstFrame()) {
            onFlutterUiDisplayed()
        } else {
            found.addOnFirstFrameRenderedListener(this)
        }
    }

    private fun onOverlayDrawn(contentView: View) {
        if (finished) return
        overlayVisibleAt = SystemClock.uptimeMillis()
        Log.d(TAG, "stage2 overlay drawn")
        contentView.animate()
            .alpha(1f)
            .translationY(0f)
            .setDuration(FADE_IN_MS)
            .setInterpolator(DecelerateInterpolator())
            .start()
        scheduleReveal()
    }

    override fun onFlutterUiDisplayed() {
        if (finished) return
        firstFrameAt = SystemClock.uptimeMillis()
        Log.d(TAG, "flutter first frame displayed")
        scheduleReveal()
    }

    override fun onFlutterUiNoLongerDisplayed() {
        // Flutter 视图暂时不再显示（例如切到后台或渲染器重建）时，
        // 启动画面已经结束，不需要重新盖上。
    }

    private fun onTimeout() {
        if (finished) return
        timedOut = true
        Log.d(TAG, "stage2 timeout, hand over to Flutter")
        scheduleReveal()
    }

    /**
     * 满足「Flutter 首帧已出（或已超时）」+「阶段二画面已展示至少 MIN_VISIBLE_MS」后，
     * 再安排淡出。三个事件（画面首绘、Flutter 首帧、超时）到达顺序不确定，
     * 所以每个事件到达时都重新计算一次。
     */
    private fun scheduleReveal() {
        if (finished || revealing) return
        if (overlayVisibleAt < 0) {
            // 画面还没真正画出来：等 onPreDraw 再算。
            return
        }
        if (firstFrameAt < 0 && !timedOut) return
        val now = SystemClock.uptimeMillis()
        val wait = (overlayVisibleAt + MIN_VISIBLE_MS - now).coerceAtLeast(0L)
        handler.removeCallbacks(revealRunnable)
        handler.postDelayed(revealRunnable, wait)
    }

    private fun revealNow() {
        if (finished || revealing) return
        revealing = true
        removeFirstFrameListener()
        val view = overlay ?: return
        Log.d(TAG, "stage2 fade out")
        view.animate()
            .alpha(0f)
            .setDuration(FADE_OUT_MS)
            .withEndAction {
                (view.parent as? ViewGroup)?.removeView(view)
                overlay = null
                finished = true
                handler.removeCallbacksAndMessages(null)
            }
            .start()
    }

    /** Activity 销毁时调用：取消所有回调、摘掉监听并移除覆盖层。 */
    fun dispose() {
        handler.removeCallbacksAndMessages(null)
        removeFirstFrameListener()
        val view = overlay
        if (view != null) {
            view.animate().cancel()
            (view.parent as? ViewGroup)?.removeView(view)
        }
        overlay = null
        finished = true
    }

    private fun removeFirstFrameListener() {
        flutterView?.removeOnFirstFrameRenderedListener(this)
        flutterView = null
    }

    private fun findFlutterView(root: View): FlutterView? {
        if (root is FlutterView) return root
        if (root is ViewGroup) {
            for (i in 0 until root.childCount) {
                val found = findFlutterView(root.getChildAt(i))
                if (found != null) return found
            }
        }
        return null
    }

    private companion object {
        const val TAG = "LaunchSplash"

        /** 阶段二画面至少展示这么久（从它真正画出来算），避免一闪而过。 */
        const val MIN_VISIBLE_MS = 800L

        /** 兜底上限：超过这么久即使 Flutter 还没画首帧也交还画面。 */
        const val MAX_VISIBLE_MS = 6000L

        /** 图片 + 文字淡入时长。 */
        const val FADE_IN_MS = 320L

        /** 首帧就绪后的覆盖层淡出时长。 */
        const val FADE_OUT_MS = 240L
    }
}
