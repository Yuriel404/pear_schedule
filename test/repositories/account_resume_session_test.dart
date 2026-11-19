import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/session_persistence.dart';

/// 扫码登录只有学号、没有密码。这里钉住「能不能静默续期」的判定：
/// 不能只看有没有保存的密码，否则扫码用户点一下刷新就被要求重新扫码。
class _FakeStorage implements PreferencesService {
  final Map<String, String> values = {};
  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key];
  @override
  bool? getBool(String key) => null;
  @override
  double? getDouble(String key) => null;
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async => true;
  @override
  Future<bool> setDouble(String key, double value) async => true;
  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeSessionPersistence implements SessionPersistence {
  _FakeSessionPersistence(this.session);
  PersistedSession? session;

  @override
  Future<PersistedSession?> read() async => session;

  @override
  Future<void> write({
    required String username,
    required List<Map<String, dynamic>> cookies,
  }) async {}

  @override
  Future<void> clear() async => session = null;
}

/// 带过期时间的长效 Cookie（模拟勾了「记住我」换来的 CASTGC）。
List<Map<String, dynamic>> _castgcCookie(Duration ttl) => [
  {
    'name': 'CASTGC',
    'value': 'TGT-1-test',
    'domain': 'ids.njust.edu.cn',
    'path': '/authserver',
    'expires': DateTime.now().add(ttl).millisecondsSinceEpoch,
  },
];

void main() {
  const studentId = '923116850532';

  group('可续期判据（canResumeSession）', () {
    test('有账号密码 → 可续期，学号取自保存的凭据', () async {
      final storage = _FakeStorage()
        ..values['saved_username'] = studentId
        ..values['saved_password'] = 'secret';
      final repository = LocalAccountRepository(NjustJwcService(), storage);

      await repository.restore();

      expect(repository.hasSavedCredentials, isTrue);
      expect(repository.canResumeSession, isTrue);
      expect(repository.resumableUsername, studentId);
    });

    test('扫码登录：没有密码但有学号与会话 → 仍算可续期', () async {
      final storage = _FakeStorage()
        ..values['last_login_student_id'] = studentId;
      final persistence = _FakeSessionPersistence(
        PersistedSession(
          cookies: _castgcCookie(const Duration(days: 7)),
          savedAt: DateTime.now(),
          username: studentId,
        ),
      );
      final repository = LocalAccountRepository(
        NjustJwcService(sessionPersistence: persistence),
        storage,
      );

      await repository.restore();

      // 关键：没有密码，旧的 hasSavedCredentials 判据为 false。
      expect(repository.hasSavedCredentials, isFalse);
      expect(repository.canResumeSession, isTrue);
      expect(repository.resumableUsername, studentId);
    });

    test('只有学号、本地没有可用会话 → 不可续期（要去重新登录）', () async {
      final storage = _FakeStorage()
        ..values['last_login_student_id'] = studentId;
      final repository = LocalAccountRepository(NjustJwcService(), storage);

      await repository.restore();

      expect(repository.canResumeSession, isFalse);
      expect(repository.resumableUsername, studentId);
    });

    test('会话已超出复用窗口 → 不可续期', () async {
      final storage = _FakeStorage()
        ..values['last_login_student_id'] = studentId;
      final persistence = _FakeSessionPersistence(
        PersistedSession(
          // 会话型 Cookie（没有 Max-Age）：窗口退化成「保存时间 + 6 小时」。
          cookies: [
            {'name': 'CASTGC', 'value': 'TGT-1-test'},
          ],
          savedAt: DateTime.now().subtract(const Duration(days: 2)),
          username: studentId,
        ),
      );
      final repository = LocalAccountRepository(
        NjustJwcService(sessionPersistence: persistence),
        storage,
      );

      await repository.restore();

      expect(repository.canResumeSession, isFalse);
    });

    test('会话属于别的学号 → 不可续期（不冒用别人的会话）', () async {
      final storage = _FakeStorage()
        ..values['last_login_student_id'] = studentId;
      final persistence = _FakeSessionPersistence(
        PersistedSession(
          cookies: _castgcCookie(const Duration(days: 7)),
          savedAt: DateTime.now(),
          username: '923116859999',
        ),
      );
      final repository = LocalAccountRepository(
        NjustJwcService(sessionPersistence: persistence),
        storage,
      );

      await repository.restore();

      expect(repository.canResumeSession, isFalse);
    });

    test('退出登录后不可续期，也不留下可复用的会话', () async {
      final storage = _FakeStorage()
        ..values['saved_username'] = studentId
        ..values['saved_password'] = 'secret';
      final repository = LocalAccountRepository(NjustJwcService(), storage);
      await repository.restore();
      expect(repository.canResumeSession, isTrue);

      await repository.logout();

      expect(repository.canResumeSession, isFalse);
      expect(repository.hasSavedCredentials, isFalse);
    });
  });
}
