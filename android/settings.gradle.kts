pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.1.0" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
    // Firebase：这两个插件本来由 `flutterfire configure` 自动写入，这里手工对齐。
    //   google-services  —— 读 android/app/google-services.json，把 project_id /
    //                       api_key / app_id 注入到 res/values 供 firebase_core 读取；
    //   crashlytics      —— 注入 build_id、并在 release 构建时上传符号表。
    // 版本号取 Maven（dl.google.com）上当前的最新 release：4.5.0 / 3.0.8。
    id("com.google.gms.google-services") version "4.5.0" apply false
    id("com.google.firebase.crashlytics") version "3.0.8" apply false
}

include(":app")
