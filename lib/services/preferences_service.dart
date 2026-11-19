import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local key/value IO. Repositories own decoding, defaults and cache policy.
abstract class PreferencesService {
  Future<PreferencesService> open();
  String? getString(String key);
  bool? getBool(String key);
  double? getDouble(String key);
  Future<bool> setString(String key, String value);
  Future<bool> setBool(String key, bool value);
  Future<bool> setDouble(String key, double value);
  Future<bool> remove(String key);
}

class SharedPreferencesService implements PreferencesService {
  SharedPreferences? _preferences;

  /// 原生存储不可用时置位：读取一律返回 null（等价全新安装的默认值），写入返回 false。
  ///
  /// 为什么需要这个降级（见 `docs/SharedPreferences单元素列表故障分析.md`）：
  /// `shared_preferences_android` 的 `getAll()` 会把历史上用 Java 序列化保存的
  /// 字符串列表反序列化回来，只要其中一个值的类型不在它自己的白名单里（例如
  /// 1.2.0/1.2.1 写下的 `Collections$SingletonList`），整个调用就会抛异常。
  /// 那时 `SharedPreferences.getInstance()` 必然失败，属于插件层面的全量失败，
  /// 单个 key 的 try/catch 救不回来。若不兜底，用户看到的是「设置全部消失」
  /// 甚至启动即失败；兜底之后至少能以默认配置正常使用。
  bool _degraded = false;

  @override
  Future<PreferencesService> open() async {
    if (_preferences != null || _degraded) return this;
    try {
      _preferences = await SharedPreferences.getInstance();
    } catch (error) {
      // 已经由原生在启动时清理历史脏数据（LegacyPrefsSanitizer），
      // 这里只是防止未来的新脏数据把「读不到设置」放大成「应用不可用」。
      _degraded = true;
      debugPrint('[prefs] 本地设置不可用，已降级为默认值：$error');
    }
    return this;
  }

  @override
  String? getString(String key) => _preferences?.getString(key);
  @override
  bool? getBool(String key) => _preferences?.getBool(key);
  @override
  double? getDouble(String key) => _preferences?.getDouble(key);

  @override
  Future<bool> setString(String key, String value) async {
    final preferences = _preferences;
    if (preferences == null) return false;
    return preferences.setString(key, value);
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    final preferences = _preferences;
    if (preferences == null) return false;
    return preferences.setBool(key, value);
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    final preferences = _preferences;
    if (preferences == null) return false;
    return preferences.setDouble(key, value);
  }

  @override
  Future<bool> remove(String key) async {
    final preferences = _preferences;
    if (preferences == null) return false;
    return preferences.remove(key);
  }
}
