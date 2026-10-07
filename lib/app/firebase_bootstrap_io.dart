import 'dart:io' show Platform;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import '../services/diagnostic_log.dart';

/// 编译期开关：`--dart-define=FIREBASE_ENABLED=false` 可整体停用 Firebase。
///
/// 用途：跑真机调试、或在没有 Firebase 凭据的构建（比如只想验证包体）时，
/// 不需要改代码就能把初始化与上报全部掐断。默认开启。
const bool _firebaseEnabled = bool.fromEnvironment('FIREBASE_ENABLED', defaultValue: true);

/// 初始化 Firebase（Analytics + Crashlytics），并把 Flutter 的错误出口接到
/// Crashlytics。
///
/// **只在 Android 上生效**：目前 Firebase 项目只注册了 Android 应用
/// （applicationId `com.njustschedule.njust_schedule`）。桌面端（Windows /
/// Linux / macOS）虽然同样有 `dart:io`、能编译通过，但没有对应的 Firebase 应用
/// 配置，初始化会失败，所以先按平台挡掉。
///
/// 抛错一律吞掉：Firebase 只是可观测性设施，**初始化失败绝不能影响启动**。
/// 失败信息会写进应用内「诊断日志」，方便用户导出报告时看到原因。
Future<void> initFirebase() async {
  if (!_firebaseEnabled || !Platform.isAndroid) return;

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.android,
    );

    await FirebaseCrashlytics.instance
        .setCrashlyticsCollectionEnabled(true);
    await FirebaseAnalytics.instance
        .setAnalyticsCollectionEnabled(true);

    // 框架层错误（build / layout / paint 期间抛的异常，以及
    // FlutterError.reportError 提交的错误）。
    //
    // 先 presentError 保留原有行为：控制台照常打印红屏信息、debug 下照常显示。
    // 不写这一句的话，错误会被 Crashlytics 接管后就地消失，排查时看不到。
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      FirebaseCrashlytics.instance.recordFlutterFatalError(details);
    };

    // Flutter 框架之外的异步错误（Future / Zone 里没人接的异常）。
    // 返回 true 表示「已处理」，阻止它继续走系统默认的崩溃路径。
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };

    final detail = 'projectId=${DefaultFirebaseOptions.android.projectId}';
    // 打一行 logcat：初始化失败时代码里是静默吞掉的，没有这行就只能靠用户
    // 导出诊断日志才看得见，排障成本太高。用 `adb logcat -s flutter` 可见。
    debugPrint('[Firebase] 初始化完成 $detail');
    DiagnosticLog.current?.add(
      step: 'Firebase',
      detail: '初始化完成 $detail',
    );
  } catch (e) {
    // 不 rethrow：可观测性设施挂掉不应该让 App 起不来。
    debugPrint('[Firebase] 初始化失败：$e');
    DiagnosticLog.current?.add(
      step: 'Firebase',
      detail: '初始化失败：$e',
      isError: true,
    );
  }
}
