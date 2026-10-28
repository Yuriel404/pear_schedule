import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/account_type.dart';

void main() {
  group('AccountType.fromStudentId', () {
    test('纯数字学号：首位 9 为本科生', () {
      expect(AccountType.fromStudentId('91234567890'), AccountType.undergraduate);
      expect(AccountType.fromStudentId('91234567890X'), AccountType.undergraduate);
    });

    test('纯数字学号：首位非 9 为研究生', () {
      expect(AccountType.fromStudentId('123456789012'), AccountType.graduate);
      expect(AccountType.fromStudentId('202112345678'), AccountType.graduate);
    });

    test('JY 前缀的本科生学号不再被判成研究生', () {
      // 交换 / 联合培养：去掉前缀后仍是 9 开头，按本科生走本科教务门户。
      expect(AccountType.fromStudentId('JY9123456789'), AccountType.undergraduate);
      expect(AccountType.fromStudentId('jy9123456789'), AccountType.undergraduate);
      expect(AccountType.fromStudentId(' JY9abc '), AccountType.undergraduate);
    });

    test('JY 前缀但去掉前缀后不是 9，仍按研究生处理', () {
      expect(AccountType.fromStudentId('JY2123456789'), AccountType.graduate);
    });

    test('其它字母前缀同样先剥掉再看首位', () {
      // 学校出现过不止 JY 一种字母开头：判定的是前缀之后的正式学号。
      expect(AccountType.fromStudentId('A9123456789'), AccountType.undergraduate);
      expect(AccountType.fromStudentId('ZY9123456789'), AccountType.undergraduate);
      expect(AccountType.fromStudentId('a9123456789'), AccountType.undergraduate);
      expect(AccountType.fromStudentId('B2021123456'), AccountType.graduate);
    });

    test('字母前缀前面有空白也能识别', () {
      expect(AccountType.fromStudentId('  A9123456789  '), AccountType.undergraduate);
    });

    test('异常输入落到研究生，不抛错', () {
      expect(AccountType.fromStudentId(''), AccountType.graduate);
      expect(AccountType.fromStudentId('JY'), AccountType.graduate);
      expect(AccountType.fromStudentId('ABC'), AccountType.graduate);
    });
  });
}
