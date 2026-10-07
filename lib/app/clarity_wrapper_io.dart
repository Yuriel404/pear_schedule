import 'dart:io' show Platform;

import 'package:clarity_flutter/clarity_flutter.dart';
import 'package:flutter/widgets.dart';

/// Clarity 项目 ID（clarity.microsoft.com 项目设置里那个）。
///
/// 不是密钥：它要随客户端一起分发，抓包就能看到，所以直接写在代码里。
const String _clarityProjectId = 'yu11c22alm';

/// 把 [app] 套进 [ClarityWidget]（原生端的真实实现）。
///
/// 只在 Android / iOS 上启用：`clarity_flutter` 的 pubspec 只声明了这两个平台
/// （`platforms: android / ios`）。桌面端虽然有 `dart:io` 能编译通过，但没有
/// 对应的原生实现，套上去只会多一层永远不上报的 widget，直接跳过。
///
/// 该文件由 `main.dart` 条件导入，Web 构建不会编译到它。
Widget wrapWithClarity(Widget app) {
  if (!Platform.isAndroid && !Platform.isIOS) return app;

  return ClarityWidget(
    app: app,
    clarityConfig: ClarityConfig(
      projectId: _clarityProjectId,
      // 恒为 Verbose，**不要**按 kReleaseMode 手动降级。
      //
      // release 下出不出声由 SDK 自己判断（`LoggerUtils.shouldOverride`）：
      // 只有「非 debug 构建 + 未开 CLARITY_RELEASE_LOGGING + level ≤ Error」
      // 三条同时成立才降级为 None。于是：
      //   flutter run / debug 包  → 直接输出 [Clarity] 日志
      //   release 包（默认）      → SDK 自行静默，不污染发布日志
      //   release 包 + --dart-define=CLARITY_RELEASE_LOGGING=true → 照常输出
      // 若这里写成 `kReleaseMode ? None : Verbose`，最后那种排查场景会被一并
      // 掐死：传 None 时 SDK 根本不知道你想看日志。
      //
      // 日志走 print、带 [Clarity] 前缀，Android 上 `adb logcat -s flutter` 可见；
      // 另有 CLARITY_TRACE_LOGGING=true 可打开 SDK 内部的耗时 trace。
      logLevel: LogLevel.Verbose,
    ),
  );
}
