package com.njustschedule.njust_schedule

import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.OpenableColumns
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import com.njustschedule.njust_schedule.widget.WidgetUpdater
import com.njustschedule.njust_schedule.widget.WidgetPinBridge
import com.njustschedule.njust_schedule.widget.CourseNotificationManager
import com.njustschedule.njust_schedule.widget.ExamNotificationManager
import com.njustschedule.njust_schedule.widget.WidgetScheduler
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var screenCaptureChannel: MethodChannel? = null
    private var screenCaptureCallback: Activity.ScreenCaptureCallback? = null
    private var screenCaptureWanted = false
    private var backupChannel: MethodChannel? = null
    private var pendingBackupUri: Uri? = null
    private var oauthChannel: MethodChannel? = null
    private var githubOAuthChannel: MethodChannel? = null
    private var accountOAuthChannel: MethodChannel? = null
    private var pendingBaiduOAuthUri: Uri? = null
    private var pendingGithubOAuthUri: Uri? = null
    private var pendingAccountOAuthUri: Uri? = null
    private var widgetRouteChannel: MethodChannel? = null
    private var pendingWidgetRoute: String? = null
    private var launchSplashOverlay: LaunchSplashOverlay? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // super.onCreate 会创建并启动 FlutterEngine（Dart 在后台线程开始执行），
        // 同时把 FlutterView 设为内容视图。紧接着我们把原生阶段二画面盖在
        // FlutterView 之上：引擎初始化在覆盖层下方继续，直到 Flutter 首帧就绪。
        super.onCreate(savedInstanceState)
        // 只在真正的冷启动时显示阶段二；进程恢复 / Activity 重建直接进 Flutter。
        if (savedInstanceState == null) {
            launchSplashOverlay = LaunchSplashOverlay(this).also { it.show() }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 系统「用梨课程打开」会把 .likecheng 备份作为 content:// URI 交进来。
        // 原生层只负责读取并暂存，Dart 启动后再主动取走并进入恢复页。
        pendingBackupUri = backupUriOf(intent)
        routeOAuthUri(oauthUriOf(intent))
        // 原生发的考试提醒不经过 flutter_local_notifications，payload 只能靠
        // 这里转交：冷启动读 intent extra，运行中由 onNewIntent 主动通知。
        pendingWidgetRoute = intent?.getStringExtra(ExamNotificationManager.EXTRA_ROUTE)
        intent?.removeExtra(ExamNotificationManager.EXTRA_ROUTE)
        val widgetRouteChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/widget_route",
        )
        this.widgetRouteChannel = widgetRouteChannel
        widgetRouteChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> {
                    val route = pendingWidgetRoute
                    pendingWidgetRoute = null
                    result.success(route)
                }

                else -> result.notImplemented()
            }
        }
        val backupChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/opened_backup",
        )
        this.backupChannel = backupChannel
        backupChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> takeOpenedBackup(result)
                else -> result.notImplemented()
            }
        }
        val oauthChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/baidu_oauth",
        )
        this.oauthChannel = oauthChannel
        oauthChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> {
                    val uri = pendingBaiduOAuthUri
                    pendingBaiduOAuthUri = null
                    result.success(uri?.toString())
                }

                else -> result.notImplemented()
            }
        }

        val githubOAuthChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/github_oauth",
        )
        this.githubOAuthChannel = githubOAuthChannel
        githubOAuthChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> {
                    val uri = pendingGithubOAuthUri
                    pendingGithubOAuthUri = null
                    result.success(uri?.toString())
                }

                else -> result.notImplemented()
            }
        }

        val accountOAuthChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/account_oauth",
        )
        this.accountOAuthChannel = accountOAuthChannel
        accountOAuthChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> {
                    val uri = pendingAccountOAuthUri
                    pendingAccountOAuthUri = null
                    result.success(uri?.toString())
                }

                else -> result.notImplemented()
            }
        }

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

        // 通知附件：下载完成后显式弹出系统应用选择器，而不是直接交给默认关联应用。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/attachment_opener",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openWithChooser" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.success(false)
                    } else {
                        result.success(openAttachmentWithChooser(path))
                    }
                }

                else -> result.notImplemented()
            }
        }

        // 桌面小组件：Dart 侧写完「日期 → 课程」后通知这里立即重绘，
        // 不必等下一次 AlarmManager 触发。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/today_widget",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "refresh" -> {
                    WidgetUpdater.updateAll(this)
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }

        // 「添加到桌面」：走系统 requestPinAppWidget，由启动器弹确认框。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WidgetPinBridge.CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(WidgetPinBridge.status(this))
                "requestPin" -> {
                    val provider = call.argument<String>("provider").orEmpty()
                    result.success(WidgetPinBridge.requestPin(this, provider))
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "njust_schedule/course_notification",
        ).setMethodCallHandler { call, result ->            when (call.method) {
                "refresh" -> {
                    CourseNotificationManager.refresh(this)
                    WidgetScheduler.schedule(this)
                    result.success(null)
                }

                "showDeveloperPreview" -> {
                    result.success(CourseNotificationManager.showDeveloperPreview(this))
                }

                "status" -> {
                    result.success(CourseNotificationManager.status(this))
                }

                "openPromotedSettings" -> {
                    val opened = openPromotedNotificationSettings()
                    result.success(opened)
                }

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

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (routeOAuthUri(oauthUriOf(intent))) {
            return
        }
        val route = intent.getStringExtra(ExamNotificationManager.EXTRA_ROUTE)
        if (!route.isNullOrBlank()) {
            pendingWidgetRoute = route
            widgetRouteChannel?.invokeMethod("available", null)
        }
        val backupUri = backupUriOf(intent)
        if (backupUri != null) {
            pendingBackupUri = backupUri
            backupChannel?.invokeMethod("available", null)
        }
    }

    private fun openPromotedNotificationSettings(): Boolean {
        if (Build.VERSION.SDK_INT < 36) return false
        val direct = Intent("android.settings.MANAGE_APP_PROMOTED_NOTIFICATIONS").apply {
            data = Uri.parse("package:$packageName")
        }
        return try {
            startActivity(direct)
            true
        } catch (_: Exception) {
            try {
                startActivity(
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    },
                )
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun oauthUriOf(intent: Intent?): Uri? {
        val uri = intent?.data ?: return null
        return if (
            uri.scheme.equals("likecheng", ignoreCase = true) &&
            uri.host.equals("oauth", ignoreCase = true)
        ) {
            uri
        } else {
            null
        }
    }

    private fun routeOAuthUri(uri: Uri?): Boolean {
        val path = uri?.path.orEmpty()
        return when {
            path.startsWith("/baidu") -> {
                pendingBaiduOAuthUri = uri
                oauthChannel?.invokeMethod("available", null)
                true
            }

            path.startsWith("/github") -> {
                pendingGithubOAuthUri = uri
                githubOAuthChannel?.invokeMethod("available", null)
                true
            }

            path.startsWith("/account") -> {
                pendingAccountOAuthUri = uri
                accountOAuthChannel?.invokeMethod("available", null)
                true
            }

            else -> false
        }
    }

    private fun backupUriOf(intent: Intent?): Uri? {
        val uri = intent?.data ?: return null
        return if (uri.scheme.equals("content", ignoreCase = true) ||
            uri.scheme.equals("file", ignoreCase = true)
        ) {
            uri
        } else {
            null
        }
    }

    private fun takeOpenedBackup(result: MethodChannel.Result) {
        val uri = pendingBackupUri
        pendingBackupUri = null
        if (uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val name = openedBackupName(uri)
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (bytes == null || bytes.isEmpty()) {
                    runOnUiThread {
                        result.error("empty_backup", "备份文件为空或无法读取", null)
                    }
                    return@Thread
                }
                runOnUiThread {
                    result.success(
                        mapOf(
                            "name" to name,
                            "bytes" to bytes,
                        ),
                    )
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("read_failed", error.message ?: "读取备份文件失败", null)
                }
            }
        }.start()
    }

    private fun openedBackupName(uri: Uri): String {
        contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) {
                    val name = cursor.getString(index)?.trim().orEmpty()
                    if (name.isNotEmpty()) return name
                }
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "LiKeCheng-backup.likecheng"
    }

    override fun onPostResume() {
        super.onPostResume()
        // resume 之后才注册：Activity 尚未 resume 时注册可能直接抛异常，而异常会被
        // 静默吞掉，表现就是「功能装上了但从来不提示」。
        if (screenCaptureWanted) registerScreenCapture()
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
        launchSplashOverlay?.dispose()
        launchSplashOverlay = null
        stopScreenCapture()
        super.onDestroy()
    }

    private fun openAttachmentWithChooser(filePath: String): Boolean {
        val file = File(filePath)
        if (!file.exists() || !file.isFile) return false
        val extension = file.extension.lowercase()
        val mimeType =
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "*/*"
        return try {
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileProvider.com.crazecoder.openfile",
                file,
            )
            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mimeType)
                clipData = ClipData.newUri(contentResolver, file.name, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addCategory(Intent.CATEGORY_DEFAULT)
            }
            val chooser = Intent.createChooser(viewIntent, "选择打开方式").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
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
