import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 四种桌面组件的标识，`key` 与原生 `WidgetPinBridge.providers` 的键一一对应。
enum WidgetProviderKind {
  today('today', '今日焦点', '左侧下一节，右侧今日课程'),
  todayList('today_list', '今日列表', '整宽时间轴，显示教室'),
  next('next', '下一节', '只显示马上要上的那一节'),
  week('week', '本周课表', '一周七天，可切换周次');

  const WidgetProviderKind(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;
}

/// 桌面是否支持「一键添加」，以及哪些形态已经加过。
class WidgetPinStatus {
  const WidgetPinStatus({
    required this.supported,
    required this.manufacturer,
    required this.installed,
  });

  final bool supported;
  final String manufacturer;
  final Set<WidgetProviderKind> installed;
}

/// 发起请求的结果。`requested` 只表示系统接下了请求，用户还要在弹窗里确认。
enum WidgetPinOutcome { requested, unsupported, failed, unknownProvider }

/// 「添加到桌面」的桥接。
///
/// 系统 API `requestPinAppWidget`（Android 8.0+）由启动器负责弹确认框，
/// 各厂商的面板名字不同，失败时的引导文案由 [manualAddHint] 按厂商给。
class WidgetPinService {
  const WidgetPinService();

  static const _channel = MethodChannel('njust_schedule/widget_pin');

  Future<WidgetPinStatus?> status() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('status');
      if (raw == null) return null;
      final installed = <WidgetProviderKind>{};
      for (final key in (raw['installed'] as List<Object?>? ?? const [])) {
        for (final kind in WidgetProviderKind.values) {
          if (kind.key == key) {
            installed.add(kind);
            break;
          }
        }
      }
      return WidgetPinStatus(
        supported: raw['supported'] == true,
        manufacturer: (raw['manufacturer'] as String? ?? '').toLowerCase(),
        installed: installed,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<WidgetPinOutcome> requestPin(WidgetProviderKind kind) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return WidgetPinOutcome.unsupported;
    }
    try {
      final result = await _channel.invokeMethod<String>('requestPin', {
        'provider': kind.key,
      });
      return switch (result) {
        'requested' => WidgetPinOutcome.requested,
        'unknown_provider' => WidgetPinOutcome.unknownProvider,
        'unsupported' => WidgetPinOutcome.unsupported,
        _ => WidgetPinOutcome.failed,
      };
    } on PlatformException {
      return WidgetPinOutcome.failed;
    } on MissingPluginException {
      return WidgetPinOutcome.unsupported;
    }
  }
}

/// 桌面不支持自动添加时的手动路径。
///
/// 各家把入口叫得不一样：小米叫「小部件」，OPPO/vivo/华为各有自己的名字，
/// 说错一个词用户就找不到，所以按厂商给。
String manualAddHint(String manufacturer) {
  final name = manufacturer.toLowerCase();
  if (name.contains('xiaomi') ||
      name.contains('redmi') ||
      name.contains('poco')) {
    return '长按桌面空白处，选择「添加小部件」';
  }
  if (name.contains('oppo') ||
      name.contains('oneplus') ||
      name.contains('realme')) {
    return '长按桌面空白处，选择「小部件」';
  }
  if (name.contains('vivo') || name.contains('iqoo')) {
    return '长按桌面空白处，选择「原子组件」';
  }
  if (name.contains('huawei') || name.contains('honor')) {
    return '长按桌面空白处，选择「服务卡片」';
  }
  return '长按桌面空白处，选择「小组件」';
}
