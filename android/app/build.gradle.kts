import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // Firebase 两个插件必须排在 Flutter 插件之后：google-services 要在 Android
    // 插件应用完、能拿到 variant 之后才有东西可注入（写成前置会报
    // "google-services plugin must be applied after the android plugin"）。
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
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

        ndk {
            // 只保留真实设备会用到的两种 ARM ABI。x86_64 只存在于模拟器，
            // 放进 release 包会白占约 21MB；模拟器验证走 debug 构建（--target-platform android-x64）。
            abiFilters += listOf("armeabi-v7a", "arm64-v8a")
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
}

flutter {
    source = "../.."
}

// 关于 Crashlytics 的符号表（mapping）上传：暂时沿用插件默认行为，没有在这里
// 写 `firebaseCrashlytics { mappingFileUploadEnabled = ... }`。
//
// 原因是 AGP 9 启用了新的 DSL（`android.newDsl=true`），Crashlytics 插件注册的
// 扩展不再生成 Kotlin 类型安全访问器，写成 `firebaseCrashlytics { }` 会直接
// 报 "Unresolved reference"，整个脚本编译不过。
//
// 当前 release APK 未开启混淆（构建命令里没有 --obfuscate），Java/Kotlin 层
// 堆栈本就可读，是否上传 mapping 对可读性没有影响；若 CI 出现上传卡住，再按
// 上面的背景改成 Groovy 侧配置或升级插件版本处理。
