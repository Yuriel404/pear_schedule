import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/services/ids_single_session.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

const _form = IdsSingleSessionForm(
  action: '',
  fields: {'execution': 'e1s2', '_eventId': 'continue'},
);

class _FakeService extends NjustJwcService {
  @override
  Future<bool> login({
    required String username,
    required String password,
    String captcha = '',
    required bool isGraduateAccount,
    bool continueSingleSession = false,
  }) async {
    if (continueSingleSession) return true;
    throw const IdsSingleSessionRequiredException(_form);
  }
}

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

void main() {
  group('单处登录待决定状态', () {
    test('检测到提示页时只进入待决定状态，不误报账密错误', () async {
      final repository = LocalAccountRepository(_FakeService(), _FakeStorage());

      final ok = await repository.login(
        username: '923000001',
        password: 'secret',
        isGraduateAccount: false,
      );

      expect(ok, isFalse);
      expect(repository.needsSingleSessionDecision, isTrue);
      expect(repository.canContinueSingleSession, isTrue);
      expect(repository.singleSessionForm, same(_form));
      expect(repository.lastError, isNull);
      expect(repository.isLoggedIn, isFalse);
    });

    test('用户确认继续后完成登录并清除待决定状态', () async {
      final repository = LocalAccountRepository(_FakeService(), _FakeStorage());
      await repository.login(
        username: '923000001',
        password: 'secret',
        isGraduateAccount: false,
      );
      expect(repository.needsSingleSessionDecision, isTrue);

      final ok = await repository.continueSingleSessionLogin(
        username: '923000001',
        password: 'secret',
        isGraduateAccount: false,
      );

      expect(ok, isTrue);
      expect(repository.isLoggedIn, isTrue);
      expect(repository.needsSingleSessionDecision, isFalse);
      expect(repository.canContinueSingleSession, isFalse);
      expect(repository.savedUsername, '923000001');
    });

    test('取消后清除待决定状态，允许重新登录', () async {
      final repository = LocalAccountRepository(_FakeService(), _FakeStorage());
      await repository.login(
        username: '923000001',
        password: 'secret',
        isGraduateAccount: false,
      );
      expect(repository.needsSingleSessionDecision, isTrue);

      repository.cancelSingleSessionDecision();

      expect(repository.needsSingleSessionDecision, isFalse);
      expect(repository.canContinueSingleSession, isFalse);
      expect(repository.lastError, isNull);
    });
  });
}
