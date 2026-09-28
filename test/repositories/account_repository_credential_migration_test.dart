import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

class _FakeStorage implements PreferencesService {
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
  group('LocalAccountRepository 凭据存储', () {
    test('restore 把历史明文密码升级为混淆格式；用户名保持明文', () async {
      final storage = _FakeStorage();
      await storage.setString('saved_username', '123456789012');
      await storage.setString('saved_password', 'plain-password');

      final repository = LocalAccountRepository(NjustJwcService(), storage);
      await repository.restore();

      // 读出的凭据与原文一致（自动登录照常可用）。
      expect(repository.savedUsername, '123456789012');
      expect(repository.savedPassword, 'plain-password');

      // 用户名明文（非机密，同文件多处明文可见）；密码已混淆且不含明文。
      expect(storage.getString('saved_username'), '123456789012');
      final storedPassword = storage.getString('saved_password')!;
      expect(isCredentialObfuscated(storedPassword), isTrue);
      expect(storedPassword, isNot(contains('plain-password')));

      // 二次 restore 幂等。
      await repository.restore();
      expect(repository.savedUsername, '123456789012');
      expect(repository.savedPassword, 'plain-password');
      expect(storage.getString('saved_username'), '123456789012');
    });

    test('上一版混淆过的用户名 restore 后重写为明文', () async {
      final storage = _FakeStorage();
      await storage.setString(
        'saved_username',
        obfuscateCredential('123456789012'),
      );
      await storage.setString(
        'saved_password',
        obfuscateCredential('secret'),
      );

      final repository = LocalAccountRepository(NjustJwcService(), storage);
      await repository.restore();

      expect(repository.savedUsername, '123456789012');
      expect(repository.savedPassword, 'secret');
      expect(storage.getString('saved_username'), '123456789012');
      expect(isCredentialObfuscated(storage.getString('saved_password')), isTrue);
    });

    test('已经是目标格式（明文用户名 + 混淆密码）时 restore 不改写', () async {
      final storage = _FakeStorage();
      await storage.setString('saved_username', '123456789012');
      await storage.setString('saved_password', obfuscateCredential('secret'));

      final repository = LocalAccountRepository(NjustJwcService(), storage);
      await repository.restore();

      expect(repository.savedUsername, '123456789012');
      expect(repository.savedPassword, 'secret');
      expect(storage.getString('saved_username'), '123456789012');
      expect(
        storage.getString('saved_password'),
        obfuscateCredential('secret'),
      );
    });

    test('未保存凭据时 restore 为空，不写入任何内容', () async {
      final storage = _FakeStorage();
      final repository = LocalAccountRepository(NjustJwcService(), storage);
      await repository.restore();

      expect(repository.savedUsername, isNull);
      expect(repository.savedPassword, isNull);
      expect(repository.hasSavedCredentials, isFalse);
    });
  });
}
