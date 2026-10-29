package com.njustschedule.njust_schedule

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import android.view.Surface
import android.view.SurfaceHolder
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var screenCaptureChannel: MethodChannel? = null
    private var screenCaptureCallback: Activity.ScreenCaptureCallback? = null
    private var screenCaptureWanted = false
    private var flutterSurfaceView: FlutterSurfaceView? = null

    override fun onFlutterSurfaceViewCreated(view: FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(view)
        flutterSurfaceView = view
        view.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) {
                requestDisplayRefreshRate()
            }
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}
            override fun surfaceDestroyed(holder: SurfaceHolder) {}
        })
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 截屏提醒：Android 14（API 34）起系统提供「本页被截屏」的回调，免权限、
        // 不读相册。更低版本没有官方接口，start 返回 false，Dart 侧静默不启用。
        val screenCaptureChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/screen_capture",
        )
        this.screenCaptureChannel = screenCaptureChannel
        screenCaptureChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    screenCaptureWanted = true
                    // 能力判断与「这次是否注册成功」分开：start 发生在 onCreate 阶段，
                    // 此时 Activity 还没 resume，注册可能直接抛异常。真正的注册交给
                    // onPostResume，这里只回答「系统是否具备这个能力」。
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                        registerScreenCapture()
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                "stop" -> {
                    screenCaptureWanted = false
                    stopScreenCapture()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/update_installer",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> {
                    val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        packageManager.canRequestPackageInstalls()
                    } else {
                        true
                    }
                    result.success(canInstall)
                }

                "openManageUnknownAppSources" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        )
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                    }
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/image_saver",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveImageToGallery" -> handleSaveImage(call, result)
                else -> result.notImplemented()
            }
        }

        // 二维码登录的剪贴板文案要带上设备型号，避免用户分不清链接属于哪台设备。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/device",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "model" -> {
                    val model = listOf(Build.MANUFACTURER, Build.MODEL)
                        .filter { !it.isNullOrBlank() }
                        .joinToString(" ")
                        .trim()
                    result.success(model.ifEmpty { null })
                }

                else -> result.notImplemented()
            }
        }

        // GBK 解码：Dart 只内置 UTF-8，教务旧页面与 IP 归属地接口都是 GBK。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/text_codec",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "decodeGbk" -> {
                    val bytes = call.arguments as? ByteArray
                    if (bytes == null) {
                        result.success(null)
                    } else {
                        result.success(String(bytes, charset("GBK")))
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onPostResume() {
        super.onPostResume()
        // resume 之后才注册：Activity 尚未 resume 时注册可能直接抛异常，而异常会被
        // 静默吞掉，表现就是「功能装上了但从来不提示」。
        if (screenCaptureWanted) registerScreenCapture()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) requestDisplayRefreshRate()
    }

    private fun requestDisplayRefreshRate() {
        val display = window.decorView.display ?: return
        val currentMode = display.mode
        val refreshRate = display.supportedModes
            .filter { it.physicalWidth == currentMode.physicalWidth &&
                it.physicalHeight == currentMode.physicalHeight }
            .maxOf { it.refreshRate }
        window.attributes = window.attributes.apply {
            preferredRefreshRate = refreshRate
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            flutterSurfaceView?.setRequestedFrameRate(refreshRate)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            flutterSurfaceView?.holder?.surface?.takeIf { it.isValid }?.setFrameRate(
                refreshRate,
                Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
            )
        }
    }

    /**
     * 注册「本页被截屏」回调。API 34+ 才有，重复调用是幂等的。
     *
     * `Activity.ScreenCaptureCallback` 由系统在用户截取当前界面时回调一次，
     * 不需要任何权限，也不需要读相册。
     */
    private fun registerScreenCapture() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        if (screenCaptureCallback != null) return
        val callback = Activity.ScreenCaptureCallback {
            Log.d("ScreenCapture", "screenshot captured")
            screenCaptureChannel?.invokeMethod("onScreenshot", null)
        }
        try {
            registerScreenCaptureCallback(mainExecutor, callback)
            screenCaptureCallback = callback
            Log.d("ScreenCapture", "registered")
        } catch (error: Exception) {
            Log.w("ScreenCapture", "register failed", error)
        }
    }

    private fun stopScreenCapture() {
        val callback = screenCaptureCallback ?: return
        screenCaptureCallback = null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        try {
            unregisterScreenCaptureCallback(callback)
        } catch (_: Exception) {
            // 反注册失败不影响后续启动，交给系统回收。
        }
    }

    override fun onDestroy() {
        stopScreenCapture()
        super.onDestroy()
    }

    private fun handleSaveImage(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val fileName = call.argument<String>("fileName")
        val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
        if (bytes == null || bytes.isEmpty() || fileName.isNullOrBlank()) {
            result.error("invalid_args", "缺少图片数据或文件名", null)
            return
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                result.success(saveViaMediaStore(bytes, fileName, mimeType))
            } else {
                result.success(saveToAppDirectory(bytes, fileName))
            }
        } catch (error: Exception) {
            result.error("save_failed", error.message ?: "保存失败", null)
        }
    }

    /**
     * API 29 起应用可以直接向 MediaStore 写入自己产生的媒体文件，无需申请存储权限。
     */
    private fun saveViaMediaStore(
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
    ): Map<String, Any?> {
        val relativePath = "${Environment.DIRECTORY_PICTURES}/梨课程"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
            put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }

        val collection = MediaStore.Images.Media.getContentUri(
            MediaStore.VOLUME_EXTERNAL_PRIMARY,
        )
        val uri = contentResolver.insert(collection, values)
            ?: throw IOException("无法创建相册条目")

        contentResolver.openOutputStream(uri).use { output ->
            if (output == null) {
                throw IOException("无法写入相册条目")
            }
            output.write(bytes)
        }

        val done = ContentValues().apply {
            put(MediaStore.Images.Media.IS_PENDING, 0)
        }
        contentResolver.update(uri, done, null, null)

        return mapOf(
            "location" to "$relativePath/$fileName",
            "fileName" to fileName,
            "inGallery" to true,
        )
    }

    /**
     * API 28 及以下写入共享存储需要 WRITE_EXTERNAL_STORAGE，
     * 这里退化为写入应用专属目录，避免为一个低版本路径申请额外权限。
     */
    private fun saveToAppDirectory(bytes: ByteArray, fileName: String): Map<String, Any?> {
        val directory = getExternalFilesDir(Environment.DIRECTORY_PICTURES) ?: filesDir
        val file = File(directory, fileName)
        file.writeBytes(bytes)
        return mapOf(
            "location" to file.absolutePath,
            "fileName" to fileName,
            "inGallery" to false,
        )
    }
}
