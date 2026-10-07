import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app.dart';
// Clarity 的接入被隔离在条件导入后面：clarity_flutter 内部大量 import
// 'dart:io'，Web 端编译到它就会报 "dart:io is not available on this platform"，
// 而 import 是编译期解析的、没法用运行时平台判断绕开。原生端取 _io 那一份，
// 其余平台取空实现（原样返回 app）。
import 'app/clarity_wrapper.dart'
    if (dart.library.io) 'app/clarity_wrapper_io.dart';
// 同 Clarity：Firebase 只在原生端初始化，Web 端取空实现。
import 'app/firebase_bootstrap.dart'
    if (dart.library.io) 'app/firebase_bootstrap_io.dart';
import 'services/diagnostic_log.dart';

export 'app/app.dart' show MyApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Firebase 必须在 runApp 之前完成：Crashlytics 的错误出口要在第一帧之前
  // 挂上，否则启动早期抛的异常还是会走默认路径、进不了控制台。
  // 内部已按平台（仅 Android）与开关过滤，非 Android 是直接返回的空操作。
  await initFirebase();
  // 包一层 Zone 只是为了拦 print：Clarity 的日志（`[Clarity] X: ...`）只往
  // stdout 打、没有回调接口，而它打日志时跑的就是这个 Zone。拦住后除了照旧
  // 输出到控制台，再抄一份给应用内「诊断日志」，用户导出报告时就能一起看到。
  //
  // 这里用的是 runZoned 而不是 runZonedGuarded：只加 print 钩子、**不动错误
  // 处理**，未捕获异常仍走 Flutter 默认路径，行为与不包这一层时一致。
  runZoned(
    // Web 代理由网络层在首次请求时初始化，不阻塞本地页面。
    () => runApp(wrapWithClarity(const MyApp())),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        // 不是 Clarity 的行，或诊断日志尚未打开时，addClarityLine 内部直接丢弃。
        parent.print(zone, line);
        DiagnosticLog.current?.addClarityLine(line);
      },
    ),
  );
}
