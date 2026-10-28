package com.njustschedule.njust_schedule

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var screenCaptureChannel: MethodChannel? = null
    private var screenCaptureCallback: Activity.ScreenCaptureCallback? = null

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
                "start" -> result.success(startScreenCapture())
                "stop" -> {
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

    /**
     * 注册「本页被截屏」回调；返回是否真的注册成功。
     *
     * 只在 API 34+ 存在这个能力：`Activity.ScreenCaptureCallback` 由系统在用户
     * 截取当前界面时回调一次，不需要任何权限，也不需要读相册。
     */
    private fun startScreenCapture(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return false
        if (screenCaptureCallback != null) return true
        val callback = Activity.ScreenCaptureCallback {
            screenCaptureChannel?.invokeMethod("onScreenshot", null)
        }
        return try {
            registerScreenCaptureCallback(mainExecutor, callback)
            screenCaptureCallback = callback
            true
        } catch (error: Exception) {
            false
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
