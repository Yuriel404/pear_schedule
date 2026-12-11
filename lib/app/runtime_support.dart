import 'package:flutter/foundation.dart';

/// 当前运行时真正具备哪些能力。
///
/// 判断依据是**插件的平台实现**，不是"代码里有调用"。项目里几个插件只在部分
/// 平台有原生实现（`workmanager` 只有 Android / iOS，`video_player` 没有
/// Windows，`flutter_blue_plus` 没有 Windows，`open_filex` 没有 Windows），
/// 而条件导入只能区分 Web 与原生，区分不了原生里的哪个系统——桌面上照样会
/// 走到 `_io` 分支去调一个不存在的实现。
///
/// 所以这里按 [defaultTargetPlatform] 再判一次，调用方在进入能力之前先问。
/// 新增平台判断一律加到这一处，不要在调用点各写一套 `Platform.isAndroid`。
abstract final class RuntimeSupport {
  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get _isIos =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static bool get _isMacOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  static bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static bool get _isLinux =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  /// 桌面三平台（Windows / macOS / Linux）。
  ///
  /// 「手机与桌面」这个二分在窗口管理、文件打开这类能力上反复出现，收成一处，
  /// 免得每个调用点各写一串 `Platform.isWindows || ...`。
  static bool get isDesktop => _isWindows || _isMacOS || _isLinux;

  /// 后台周期同步（WorkManager / BGTaskScheduler）。
  ///
  /// 只有 Android 与 iOS 有系统级后台调度。桌面端进程退出后没有可挂靠的服务，
  /// 「后台检查考试与成绩」这件事在桌面上只能靠应用开着才发生。
  static bool get supportsBackgroundSync => _isAndroid || _isIos;

  /// 蓝牙接收端（`flutter_ble_peripheral`）。
  ///
  /// 广播本身支持 Android / iOS / macOS / Windows（**没有 Linux**）。但点下
  /// 「等待接收」之前还要过一道权限申请，走的是 `BleTransferService.
  /// ensurePermissions` → `permission_handler`，而 `permission_handler` 只有
  /// Android / iOS / Windows / Web 实现，**没有 macOS**。取交集后 macOS 上按
  /// 下去必然停在「未获得蓝牙权限」，所以这里不含 macOS。
  static bool get supportsBleAdvertise => _isAndroid || _isIos || _isWindows;

  /// 蓝牙发送端（`flutter_blue_plus`）。
  ///
  /// 扫描本身支持 Android / iOS / Linux / macOS / Web（**没有 Windows**），
  /// 同样要先过 `permission_handler`：Linux 没有实现，macOS 也没有，只剩
  /// Android / iOS。
  ///
  /// Web 有 `flutter_blue_plus_web`，但 `permission_handler_html` 授不出蓝牙
  /// 权限，界面会永远停在「授权蓝牙」这一步；这一整套在 Web 上也没有验证过，
  /// 因此沿用改动前的门（Web 不显示），不要因为插件有 Web 实现就放开。
  ///
  /// 两个方向用的是不同的库，平台覆盖并不一样：Windows 只能当接收端（手机
  /// 把课表推给电脑）。判断必须分开，别合并成一个「支持蓝牙传输」。
  static bool get supportsBleScan => _isAndroid || _isIos;

  /// 课表背景视频。
  ///
  /// 需要三件事同时成立：`image_picker` 选得到文件、`background_video_store`
  /// 能把文件复制进应用目录、`video_player` 放得出来。
  ///
  /// `video_player` 的实现在 Android / iOS / macOS / Web；但
  /// `background_video_store` 在 Web 是桩（返回 null），视频存不住，所以 Web
  /// 不算。Windows 与 Linux 缺 `video_player`，调用会抛
  /// MissingPluginException。
  static bool get supportsVideoBackground =>
      _isAndroid || _isIos || _isMacOS;

  /// 应用内下载并安装新版本 APK。
  ///
  /// 只有 Android 能装 APK；其他平台的更新由各自的分发渠道负责（Windows 走
  /// MSIX / 安装包）。
  static bool get supportsSelfUpdate => _isAndroid;

  /// 桌面小组件与课程实时通知。
  ///
  /// 只做了 Android：小组件靠 `home_widget` 推数值 + `Chronometer` 走时，
  /// 课程前后与课中的实时通知靠前台服务，`today_widget_sync` /
  /// `course_notification_sync` / `widget_pin_service` 三个服务也都只判
  /// Android。iOS 的 WidgetKit 是 SwiftUI 时间线，与这套推送模型对不上；
  /// 桌面端没有小组件容器。入口与页面里的开关都按这一条收口。
  static bool get supportsHomeWidget => _isAndroid;

  /// 用系统默认程序打开文件。
  ///
  /// `open_filex` 没有 Windows 实现，桌面端要打开文件得走 `ShellExecute`，
  /// 目前没有这个需求，一律按「不支持」处理。
  static bool get supportsFileOpen => _isAndroid || _isIos || _isMacOS;

  /// 崩溃与行为上报（`clarity_flutter`）。
  ///
  /// 只接了 Android / iOS 的 SDK；桌面端不上报，避免在没有实现时反复抛异常。
  static bool get supportsTelemetry => _isAndroid || _isIos;
}
