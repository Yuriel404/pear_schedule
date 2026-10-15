import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/credential_obfuscation.dart';

void main() {
  group('obfuscateCredential / deobfuscateCredential', () {
    test('混淆后不含明文，且可无损还原', () {
      const password = 'P@ssw0rd-123!密';
      final mixed = obfuscateCredential(password);
      expect(mixed, isNot(contains(password)));
      expect(mixed.startsWith('njs1.'), isTrue);
      expect(deobfuscateCredential(mixed), password);
    });

    test('同一明文混淆结果确定（固定密钥），不同明文结果不同', () {
      expect(obfuscateCredential('abc'), obfuscateCredential('abc'));
      expect(obfuscateCredential('abc'), isNot(obfuscateCredential('abd')));
    });

    test('支持任意 UTF-8 内容（中文、符号、空白）', () {
      const cases = ['123456789012', '密码123', ' a b\tc ', '🎉👍'];
      for (final value in cases) {
        expect(deobfuscateCredential(obfuscateCredential(value)), value);
      }
    });

    test('空串原样返回', () {
      expect(obfuscateCredential(''), '');
      expect(deobfuscateCredential(''), '');
    });

    test('历史明文（无前缀）读取时原样透传，实现平滑迁移', () {
      expect(deobfuscateCredential('123456789012'), '123456789012');
      expect(deobfuscateCredential('plain-password'), 'plain-password');
    });

    test('带前缀但内容损坏时返回 null，按“没有保存过”处理', () {
      expect(deobfuscateCredential('njs1.%%%not-base64%%%'), isNull);
      expect(deobfuscateCredential('njs1.'), isNull);
    });

    test('null 原样返回', () {
      expect(deobfuscateCredential(null), isNull);
    });

    test('isCredentialObfuscated 只认前缀', () {
      expect(isCredentialObfuscated(obfuscateCredential('x')), isTrue);
      expect(isCredentialObfuscated('plain'), isFalse);
      expect(isCredentialObfuscated(null), isFalse);
    });
  });
}
