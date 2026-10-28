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

/// 落盘 JSON 的时间只保留毫秒，测试基准时间也截断到毫秒，避免微秒误差。
DateTime _nowMillis() =>
    DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch);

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

  group('PersistedSession.reusableUntil', () {
    PersistedSession session(
      List<Map<String, dynamic>> cookies, {
      DateTime? savedAt,
    }) => PersistedSession(
      cookies: cookies,
      savedAt: savedAt ?? DateTime.now(),
      username: '123456789012',
    );

    Map<String, dynamic> cookie(String name, {DateTime? expires}) => {
      'name': name,
      'value': 'v',
      'expires': expires?.millisecondsSinceEpoch,
    };

    test('没有带有效期的 Cookie：退化成兜底窗口（6 小时）', () {
      final savedAt = _nowMillis();
      final until = session([
        cookie('JSESSIONID'),
        cookie('CASTGC'),
      ], savedAt: savedAt).reusableUntil();

      expect(until, savedAt.add(const Duration(hours: 6)));
    });

    test('免登录票据还在：窗口跟着票据的实际过期时间走', () {
      final savedAt = _nowMillis();
      final ticketExpiry = savedAt.add(const Duration(days: 30));
      final until = session([
        cookie('JSESSIONID'),
        cookie('cgstc', expires: ticketExpiry),
      ], savedAt: savedAt).reusableUntil();

      expect(until, ticketExpiry);
    });

    test('多个带有效期的 Cookie 取最晚的一个', () {
      final savedAt = _nowMillis();
      final near = savedAt.add(const Duration(days: 2));
      final far = savedAt.add(const Duration(days: 20));
      final until = session([
        cookie('CASTGC', expires: near),
        cookie('cgstc', expires: far),
      ], savedAt: savedAt).reusableUntil();

      expect(until, far);
    });

    test('界面语言 Cookie 的有效期不参与计算', () {
      final savedAt = _nowMillis();
      final until = session([
        cookie('JSESSIONID'),
        cookie(
          'org.springframework.web.servlet.i18n.CookieLocaleResolver.LOCALE',
          expires: savedAt.add(const Duration(days: 30)),
        ),
      ], savedAt: savedAt).reusableUntil();

      expect(until, savedAt.add(const Duration(hours: 6)));
    });

    test('服务端给出超长有效期时受防呆上限约束（90 天）', () {
      final savedAt = _nowMillis();
      final until = session([
        cookie('cgstc', expires: savedAt.add(const Duration(days: 3650))),
      ], savedAt: savedAt).reusableUntil();

      expect(until, savedAt.add(const Duration(days: 90)));
    });

    test('票据已过期：截止时间已过，调用方据此直接走登录', () {
      final savedAt = DateTime.now().subtract(const Duration(days: 40));
      final until = session([
        cookie(
          'cgstc',
          expires: DateTime.now().subtract(const Duration(days: 10)),
        ),
      ], savedAt: savedAt).reusableUntil();

      expect(until.isBefore(DateTime.now()), isTrue);
    });
  });
}
