import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/session_persistence.dart';

/// 内存版 PreferencesService，模拟本地 key/value 存储。
class _InMemoryPreferences implements PreferencesService {
  final Map<String, String> _values = {};
  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => _values[key];
  @override
  bool? getBool(String key) => null;
  @override
  double? getDouble(String key) => null;
  @override
  Future<bool> setString(String key, String value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async => true;
  @override
  Future<bool> setDouble(String key, double value) async => true;
  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }
}

void main() {
  group('PreferencesSessionPersistence', () {
    test('写入后读出：Cookie、归属学号与保存时间一致', () async {
      final persistence = PreferencesSessionPersistence(_InMemoryPreferences());
      final cookies = [
        {'domain': 'ids.njust.edu.cn', 'name': 'JSESSIONID', 'value': 'abc'},
      ];
      await persistence.write(username: '123456789012', cookies: cookies);

      final saved = await persistence.read();
      expect(saved, isNotNull);
      expect(saved!.username, '123456789012');
      expect(saved.cookies, cookies);
      expect(saved.isFresh(const Duration(hours: 1)), isTrue);
      expect(saved.belongsTo('123456789012'), isTrue);
    });

    test('归属校验：学号不同即不可复用', () async {
      final persistence = PreferencesSessionPersistence(_InMemoryPreferences());
      await persistence.write(username: '123456789012', cookies: [
        {'name': 'JSESSIONID', 'value': 'abc'},
      ]);

      final saved = await persistence.read();
      expect(saved!.belongsTo('654321098765'), isFalse);
    });

    test('旧版本数据没有 username 字段：归属未知，判定为不可复用', () async {
      final storage = _InMemoryPreferences();
      // 直接模拟旧版本写入的 JSON（无 username 字段）。
      await storage.setString(
        'njust_session_cookies',
        '{"savedAt": ${DateTime.now().millisecondsSinceEpoch},'
        ' "cookies": [{"name": "JSESSIONID", "value": "abc"}]}',
      );
      final persistence = PreferencesSessionPersistence(storage);

      final saved = await persistence.read();
      expect(saved, isNotNull);
      expect(saved!.username, isEmpty);
      expect(saved.belongsTo('123456789012'), isFalse);
    });

    test('clear 后读不到任何会话', () async {
      final persistence = PreferencesSessionPersistence(_InMemoryPreferences());
      await persistence.write(username: '123456789012', cookies: [
        {'name': 'JSESSIONID', 'value': 'abc'},
      ]);
      await persistence.clear();
      expect(await persistence.read(), isNull);
    });

    test('cookies 为空时不写入', () async {
      final storage = _InMemoryPreferences();
      final persistence = PreferencesSessionPersistence(storage);
      await persistence.write(username: '123456789012', cookies: []);
      expect(await persistence.read(), isNull);
    });
  });
}
