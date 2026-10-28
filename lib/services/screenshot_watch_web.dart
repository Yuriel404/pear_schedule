import 'package:flutter/foundation.dart';

/// Web 端没有「截屏」这回事（浏览器不提供任何通知），全部是空实现。
///
/// 与 [_io] 版保持同一套接口，页面不需要区分平台。
class ScreenshotWatch {
  ScreenshotWatch._();

  static final ScreenshotWatch instance = ScreenshotWatch._();

  /// Web 端恒为 false。
  bool supported = false;

  Future<void> add(VoidCallback listener) async {}

  void remove(VoidCallback listener) {}
}
