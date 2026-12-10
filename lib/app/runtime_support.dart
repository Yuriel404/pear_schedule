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
  /// 支持 Android / iOS / macOS / Windows，**没有 Linux**。
  static bool get supportsBleAdvertise =>
      _isAndroid || _isIos || _isMacOS || _isWindows;

  /// 蓝牙发送端（`flutter_blue_plus`）。
  ///
  /// 支持 Android / iOS / macOS / Linux / Web，**没有 Windows**。
  ///
  /// 两个方向用的是不同的库，平台覆盖并不一样：Windows 只能当接收端（手机
  /// 把课表推给电脑），Linux 只能当发送端。判断必须分开，别合并成一个
  /// 「支持蓝牙传输」。
  static bool get supportsBleScan =>
      kIsWeb || _isAndroid || _isIos || _isMacOS || _isLinux;

  /// 课表背景视频。
  ///
  /// `video_player` 只有 Android / iOS / macOS / Web 实现，Windows 与 Linux
  /// 会直接抛 MissingPluginException。
  static bool get supportsVideoBackground =>
      kIsWeb || _isAndroid || _isIos || _isMacOS;

  /// 应用内下载并安装新版本 APK。
  ///
  /// 只有 Android 能装 APK；其他平台的更新由各自的分发渠道负责（Windows 走
  /// MSIX / 安装包）。
  static bool get supportsSelfUpdate => _isAndroid;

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
