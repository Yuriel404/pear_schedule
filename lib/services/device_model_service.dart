import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 取设备型号，用于免密登录的链接说明。
///
/// 文案里要写清「这条链接会登录到哪台设备上的梨课程」，否则用户转发后
/// 无法判断链接归属；拿不到型号时降级成系统名，不影响登录流程。
class DeviceModelService {
  const DeviceModelService._();

  static const _channel = MethodChannel('njust_schedule/device');

  static Future<String> model() async {
    try {
      final value = await _channel.invokeMethod<String>('model');
      final model = value?.trim() ?? '';
      if (model.isNotEmpty) return model;
    } catch (_) {
      // Web / 桌面 / 未注册通道：降级处理。
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? 'iPhone 或 iPad'
        : 'Android 设备';
  }
}
