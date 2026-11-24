import java.io.FileInputStream
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 每次构建自动注入构建时间（`--dart-define=BUILD_TIME=<ISO8601>`）。
//
// 不这么做的话，只有 tool/release.dart 发版时才带这个值，日常 `flutter build apk`
// 出来的包在「构建信息」面板里永远显示「开发构建（未注入）」——同一个版本号装上
// 好几轮之后，就分不清手机里到底是哪一次构建。
//
// 机制：flutter_tools 只在命令行传了 --dart-define 时才给 Gradle 传
// `-Pdart-defines`，而 Flutter Gradle 插件执行时用
// `project.findProperty("dart-defines")` 读它。这里在脚本期（早于插件回调）补一个
// 同名属性，编码格式与 flutter_tools 一致：每个 "KEY=VALUE" 各自 base64，再用
// 逗号连接。
//
// 已经由命令行传入时不覆盖：发版脚本给的时间才是那次发布该记的时间。
run {
    val existingRaw = project.findProperty("dart-defines")?.toString().orEmpty()
    val existingDefines = existingRaw.split(',')
        .map { it.trim() }
        .filter { it.isNotEmpty() }
    val alreadyInjected = existingDefines.any { item ->
        runCatching {
            String(Base64.getDecoder().decode(item), Charsets.UTF_8)
        }.getOrDefault("").startsWith("BUILD_TIME=")
    }
    if (!alreadyInjected) {
        // 与 parseBuildTime() 的约定一致：写 UTC 瞬时值（带 Z），App 侧统一加 8 小时展示。
        // 截到秒：Dart 的 DateTime.parse 只认到微秒，纳秒尾巴没必要留着。
        val buildTimeUtc = Instant.now().truncatedTo(ChronoUnit.SECONDS).toString()
        val encoded = Base64.getEncoder()
            .encodeToString("BUILD_TIME=$buildTimeUtc".toByteArray(Charsets.UTF_8))
        project.extensions.extraProperties.set(
            "dart-defines",
            (existingDefines + encoded).joinToString(","),
        )
    }
}

// 发布签名从 android/key.properties 读取（该文件不入库）。
// 密钥必须长期保持不变：更换密钥会让已安装用户无法直接升级。
//
// 预期签名证书指纹，构建后可用下面这条命令核对是否被换掉：
//   apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
//   SHA-256: 64:C3:4F:46:CD:C5:30:22:36:2C:F1:C7:70:D2:67:FB:66:74:49:B5:ED:A9:4E:D2:CF:15:39:FE:BC:42:5A:7F
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}
val hasReleaseKeystore = keystorePropertiesFile.exists()

// 可选的 ABI 构建覆盖，供需要单独验证模拟器 / ARM 包的场景使用：
//   $env:SCHEDULE_ABI_TARGETS = "x86_64"
//   flutter build apk --debug --target-platform android-x64
//
// 未设置时仍维持默认发布口径：只打 armeabi-v7a 与 arm64-v8a。
// 这里不接受未知值，避免“命令写对了、产物却仍然包含全部 ABI”。
val requestedAbiTargetsValue =
    providers.gradleProperty("scheduleAbiTargets").orNull
        ?: providers.environmentVariable("SCHEDULE_ABI_TARGETS").orNull
val requestedAbiTargets = requestedAbiTargetsValue
    ?.split(',')
    ?.map { it.trim() }
    ?.filter { it.isNotEmpty() }
    ?.distinct()
    .orEmpty()
val supportedAbiTargets = setOf("armeabi-v7a", "arm64-v8a", "x86_64")
val unknownAbiTargets = requestedAbiTargets.filterNot(supportedAbiTargets::contains)
if (unknownAbiTargets.isNotEmpty()) {
    throw GradleException(
        "不支持的 scheduleAbiTargets：${unknownAbiTargets.joinToString()}；" +
            "可选值为 ${supportedAbiTargets.joinToString()}。",
    )
}

// 缺少密钥时让 release 构建直接失败，而不是静默退回 debug 签名：
// debug 签名的包与已发布版本签名不一致，用户安装会报「应用签名不一致」。
if (!hasReleaseKeystore &&
    gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
) {
    throw GradleException(
        "缺少 android/key.properties，无法为 release 构建签名。\n" +
            "请从密钥备份恢复该文件（storeFile / storePassword / keyAlias / keyPassword）。\n" +
            "不要改用 debug 签名：签名变化会导致已安装用户无法升级。",
    )
}

android {
    namespace = "com.njustschedule.njust_schedule"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications 用到 java.time 等 Java 8+ API，
        // 在低版本 Android 上靠 desugaring 提供（缺了它 :app:checkDebugAarMetadata 会直接失败）。
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.njustschedule.njust_schedule"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // RemoteViews 的渲染只在真机 / 模拟器上才会真正发生（launcher 侧 inflate），
        // 普通 JVM 单测覆盖不到。这里挂上 instrumentation runner，供
        // src/androidTest 下的「小组件布局能否 inflate」用例使用。
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        ndk {
            // 默认只保留真实设备会用到的两种 ARM ABI。x86_64 只存在于模拟器，
            // 放进正式包会白占空间；需要单独产包时通过 scheduleAbiTargets 显式覆盖。
            abiFilters +=
                requestedAbiTargets.ifEmpty { listOf("armeabi-v7a", "arm64-v8a") }
        }
    }

    packaging {
        jniLibs {
            // Flutter 引擎会跟随 target-platform 裁剪，但部分插件的预编译 JNI
            // 库不会读取 defaultConfig.ndk.abiFilters；这里再按目标 ABI 从最终
            // APK 中剔除其余 lib/<abi>/，保证产物真正是单 ABI。
            if (requestedAbiTargets.isNotEmpty()) {
                excludes +=
                    supportedAbiTargets
                        .filterNot(requestedAbiTargets::contains)
                        .map { "lib/$it/**" }
            }
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // 使用固定的发布签名，不再退回 debug 签名（原因见文件开头说明）。
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
        debug {
            // debug 包同样用发布签名：模拟器/真机上常装有 release 签名的正式包，
            // 签名一致才能 `adb install -r` 覆盖安装并保留应用数据（账号、会话、
            // 备注等）；同时不影响 flutter run 的热重载调试。
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

// Kotlin 2.4 起 jvmTarget 走新的 compilerOptions DSL（旧的 android.kotlinOptions 已废弃）。
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // 与上面的 isCoreLibraryDesugaringEnabled 配套：为低版本 Android 补上
    // java.time 等 Java 8+ API（flutter_local_notifications 依赖它）。
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    testImplementation("junit:junit:4.13.2")
    // 小组件布局的 inflate 校验（见 src/androidTest）。
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:core:1.6.1")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}

flutter {
    source = "../.."
}
