import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 截屏事件的监听中心。
///
/// 关于能力边界（重要）：App **读不到截图的像素**，也不该为了这件事去申请
/// 相册权限。这里只回答一个更窄的问题——「用户刚刚截取了当前这一屏」，
/// 至于这一屏里有没有学号 / 成绩 / 姓名，由页面自己判断（见各页面的
/// `_onScreenshot`）。
///
/// 能力来源只有一处：Android 14（API 34）起系统提供的
/// `Activity.ScreenCaptureCallback`，免权限、不读相册。更低版本没有官方接口，
/// 原生侧 `start` 直接返回 false，这里保持静默（不弹任何东西）。
class ScreenshotWatch {
  ScreenshotWatch._();

  static final ScreenshotWatch instance = ScreenshotWatch._();

  static const _channel = MethodChannel('njust_schedule/screen_capture');

  final _listeners = <VoidCallback>[];
  Future<void>? _started;

  /// 当前平台 / 系统是否支持截屏回调；未初始化前为 false。
  bool supported = false;

  /// 注册一个监听。重复调用只会在第一次真正去原生注册。
  Future<void> add(VoidCallback listener) {
    _listeners.add(listener);
    return _ensureStarted();
  }

  void remove(VoidCallback listener) {
    _listeners.remove(listener);
  }

  Future<void> _ensureStarted() {
    return _started ??= _start();
  }

  Future<void> _start() async {
    // 桌面端没有这个通道，直接当不支持，避免无意义的 MissingPluginException。
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'onScreenshot') return null;
      debugPrint('[screenshot] event, listeners=${_listeners.length}');
      // 复制一份再遍历：回调里页面可能已经 dispose 并从列表里摘掉自己。
      for (final listener in List<VoidCallback>.of(_listeners)) {
        listener();
      }
      return null;
    });
    try {
      supported = await _channel.invokeMethod<bool>('start') ?? false;
    } catch (error) {
      // 通道不可用（旧包、桌面端）就是「不支持」，不该让页面感知到异常。
      debugPrint('[screenshot] start failed: $error');
      supported = false;
    }
    debugPrint('[screenshot] start -> supported=$supported');
  }
}
