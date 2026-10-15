import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app.dart';
// 遥测（Clarity + Firebase）的接入隔离在条件导入后面：两套 SDK 都依赖
// 'dart:io'，Web 端编译到就会报 "dart:io is not available on this platform"，
// 而 import 是编译期解析的、没法用运行时平台判断绕开。原生端取 _io 那一份，
// 其余平台取空实现（不读授权、不初始化、不包裹）。
import 'app/telemetry_gate.dart'
    if (dart.library.io) 'app/telemetry_gate_io.dart';
import 'services/diagnostic_log.dart';

export 'app/app.dart' show MyApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 数据收集**默认关闭**：只有用户明确授权过（存档里为 true）才初始化遥测。
  // 未授权时这一步什么都不做，因而不会产生任何采集请求；授权状态以后在
  // 设置页或首次弹窗里改变时，由 TelemetryGate 动态生效。
  final dataCollectionEnabled = await readDataCollectionConsent();
  await initTelemetry(dataCollectionEnabled);
  // 包一层 Zone 只是为了拦 print：Clarity 的日志（`[Clarity] X: ...`）只往
  // stdout 打、没有回调接口，而它打日志时跑的就是这个 Zone。拦住后除了照旧
  // 输出到控制台，再抄一份给应用内「诊断日志」，用户导出报告时就能一起看到。
  //
  // 这里用的是 runZoned 而不是 runZonedGuarded：只加 print 钩子、**不动错误
  // 处理**，未捕获异常仍走 Flutter 默认路径，行为与不包这一层时一致。
  runZoned(
    // Web 代理由网络层在首次请求时初始化，不阻塞本地页面。
    () => runApp(const MyApp()),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        // 不是 Clarity 的行，或诊断日志尚未打开时，addClarityLine 内部直接丢弃。
        parent.print(zone, line);
        DiagnosticLog.current?.addClarityLine(line);
      },
    ),
  );
}
