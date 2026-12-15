import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/user_center_claims.dart';

/// 拼一个不做签名校验的 JWT：header 与 signature 用占位，只关心载荷。
String _jwt(Map<String, dynamic> payload) {
  final header = base64Url.encode(utf8.encode('{"alg":"RS256","typ":"JWT"}'));
  final body = base64Url.encode(utf8.encode(jsonEncode(payload)));
  return '$header.$body.c2ln';
}

void main() {
  group('decodeJwtPayload', () {
    test('解出载荷 JSON', () {
      final token = _jwt(<String, dynamic>{'sub': '2024001', 'tag': 'teacher'});
      final payload = decodeJwtPayload(token);

      expect(payload, isNotNull);
      expect(payload!['sub'], '2024001');
      expect(payload['tag'], 'teacher');
    });

    test('段数不足返回 null', () {
      expect(decodeJwtPayload('not-a-jwt'), isNull);
      expect(decodeJwtPayload(''), isNull);
    });

    test('载荷不是合法 JSON 时返回 null', () {
      final header = base64Url.encode(utf8.encode('{}'));
      final body = base64Url.encode(utf8.encode('不是 JSON'));
      expect(decodeJwtPayload('$header.$body.x'), isNull);
    });
  });

  group('UserCenterClaims', () {
    test('学籍属性从 properties 读取，tag 命中即判定已核验', () {
      final claims = UserCenterClaims.fromJson(<String, dynamic>{
        'sub': '2024001',
        'name': '张三',
        'tag': 'verified_student',
        'properties': <String, dynamic>{
          'student_id': '2024001',
          'verified_by': 'campus_cas',
          'has_custom_password': 'true',
        },
      });

      expect(claims.isVerifiedStudent, isTrue);
      expect(claims.studentId, '2024001');
      expect(claims.verifiedBy, 'campus_cas');
      expect(claims.hasCustomPassword, isTrue);
    });

    test('tag 不符或学号为空都不算已核验', () {
      final wrongTag = UserCenterClaims.fromJson(<String, dynamic>{
        'sub': '2024001',
        'tag': 'normal',
        'properties': <String, dynamic>{'student_id': '2024001'},
      });
      expect(wrongTag.isVerifiedStudent, isFalse);

      final noStudentId = UserCenterClaims.fromJson(<String, dynamic>{
        'sub': '2024001',
        'tag': 'verified_student',
        'properties': <String, dynamic>{},
      });
      expect(noStudentId.isVerifiedStudent, isFalse);
    });

    test('aud 支持字符串与数组两种写法', () {
      final single = UserCenterClaims.fromJson(<String, dynamic>{
        'aud': 'app_course',
      });
      expect(single.audience, <String>['app_course']);

      final many = UserCenterClaims.fromJson(<String, dynamic>{
        'aud': <dynamic>['app_course', 'app_exam', 42],
      });
      expect(many.audience, <String>['app_course', 'app_exam']);
    });

    test('exp 支持整数、浮点与字符串', () {
      final expected = DateTime.fromMillisecondsSinceEpoch(
        1700000000 * 1000,
        isUtc: true,
      );
      for (final raw in <Object>[
        1700000000,
        1700000000.0,
        '1700000000',
      ]) {
        final claims = UserCenterClaims.fromJson(<String, dynamic>{'exp': raw});
        expect(claims.expiresAt, expected, reason: 'exp=$raw');
      }
    });

    test('字段缺失时全部退化为空值，不抛异常', () {
      final claims = UserCenterClaims.fromJson(const <String, dynamic>{});
      expect(claims.subject, '');
      expect(claims.tag, '');
      expect(claims.studentId, '');
      expect(claims.name, isNull);
      expect(claims.expiresAt, isNull);
      expect(claims.isVerifiedStudent, isFalse);
    });
  });

  test('decodeUserCenterClaims 串起解析与建模', () {
    final token = _jwt(<String, dynamic>{
      'sub': '2024001',
      'tag': 'verified_student',
      'properties': <String, dynamic>{'student_id': '2024001'},
    });
    final claims = decodeUserCenterClaims(token);
    expect(claims, isNotNull);
    expect(claims!.isVerifiedStudent, isTrue);
  });
}
