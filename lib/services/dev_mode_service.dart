import 'package:flutter/foundation.dart';

/// 开发模式：按功能覆盖云端开关，用于开发 / 审核期验收。
///
/// 典型场景：百度网盘 OAuth 尚在审核，云端 `feature_flags.json` 把入口关掉；
/// 验收「开启态」时不必改 CDN，在备份页长按「备份包含」标题打开功能面板，
/// 把「百度网盘备份」切成「开启」即可。也可以切成「关闭」，验证关闭态 UI。
///
/// **覆盖只存在内存里**，App 重启即失效。刻意不持久化：正式包万一忘了恢复，
/// 重启就能自愈，不会把开发态长期留给用户。
class DevModeService extends ChangeNotifier {
  final Map<String, bool> _overrides = {};

  /// 当前所有本地覆盖（功能键 → 开关）。只读快照。
  Map<String, bool> get overrides => Map.unmodifiable(_overrides);

  bool get hasOverrides => _overrides.isNotEmpty;

  /// 读取某个功能的本地覆盖；null 表示跟随云端。
  bool? overrideFor(String key) => _overrides[key];

  /// 设置覆盖；传 null 表示恢复跟随云端。
  void setOverride(String key, bool? value) {
    if (value == null) {
      if (_overrides.remove(key) == null) return;
    } else {
      if (_overrides[key] == value) return;
      _overrides[key] = value;
    }
    notifyListeners();
  }
}
