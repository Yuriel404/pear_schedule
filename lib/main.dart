import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/window_setup.dart';
import 'services/diagnostic_log.dart';

export 'app/app.dart' show MyApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 桌面窗口：尺寸、最小尺寸、位置记忆。手机与 Web 上是空实现（条件导入），
  // 这里不需要再判平台。要 await：首帧之前把尺寸定下来，否则会先按系统默认
  // 尺寸画一帧再跳成目标尺寸，看着像闪了一下。
  await setUpDesktopWindow();
  // 启动阶段不再初始化任何遥测：Firebase 已彻底移除（依赖与原生配置均已删除，
  // 原因见 app/telemetry_gate_io.dart 顶部注释），Clarity 的初始化放在
  // [TelemetryGate] 里——未授权时连初始化都不会发生，授权变化时由它动态生效。
  // 包一层 Zone 只是为了拦 print：Clarity 的日志（`[Clarity] X: ...`）只往
  // stdout 打、没有回调接口，而它打日志时跑的就是这个 Zone。拦住后除了照旧
  // 输出到控制台，再抄一份给应用内「诊断日志」，用户导出报告时就能一起看到。
  //
  // 这里用的是 runZoned 而不是 runZonedGuarded：只加 print 钩子、**不动错误
  // 处理**，未捕获异常仍走 Flutter 默认路径，行为与不包这一层时一致。
  runZoned(
    // Web 代理由网络层在首次请求时初始化，不阻塞本地页面。
    // 不在 runApp 之前做任何磁盘读取：那会直接推迟首帧。
    () => runApp(const MyApp()),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        // 不是应用调试前缀（或 Clarity）的行，或诊断日志尚未打开时，
        // addConsoleLine 内部直接丢弃；[diag] 自身镜像不会递归记录。
        parent.print(zone, line);
        DiagnosticLog.current?.addConsoleLine(line);
      },
    ),
  );
}
