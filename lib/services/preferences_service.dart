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
  @override
  Future<PreferencesService> open() async {
    _preferences ??= await SharedPreferences.getInstance();
    return this;
  }

  @override
  String? getString(String key) => _preferences!.getString(key);
  @override
  bool? getBool(String key) => _preferences!.getBool(key);
  @override
  double? getDouble(String key) => _preferences!.getDouble(key);
  @override
  Future<bool> setString(String key, String value) =>
      _preferences!.setString(key, value);
  @override
  Future<bool> setBool(String key, bool value) =>
      _preferences!.setBool(key, value);
  @override
  Future<bool> setDouble(String key, double value) =>
      _preferences!.setDouble(key, value);
  @override
  Future<bool> remove(String key) => _preferences!.remove(key);
}
