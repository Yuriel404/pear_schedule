import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/viewmodels/session_actions.dart';

/// 守的是扫码登录那条路径：本地没有密码，静默续期时必须能落到请求层去复用
/// 会话，不能被「请输入学号和密码」这道前置校验拦住。
void main() {
  group('登录输入校验', () {
    test('用户直接输账密：密码为空即缺输入', () {
      expect(
        SessionActions.missingLoginInput(username: '923106001', password: ''),
        isTrue,
      );
    });

    test('普通账密登录：齐全时放行', () {
      expect(
        SessionActions.missingLoginInput(
          username: '923106001',
          password: 'secret',
        ),
        isFalse,
      );
    });

    test('静默续期允许空密码（扫码登录只有学号与会话）', () {
      expect(
        SessionActions.missingLoginInput(
          username: '923106001',
          password: '',
          allowEmptyPassword: true,
        ),
        isFalse,
      );
    });

    test('继续单处登录允许空密码', () {
      expect(
        SessionActions.missingLoginInput(
          username: '923106001',
          password: '',
          continueSingleSession: true,
        ),
        isFalse,
      );
    });

    test('学号为空时任何开关都拦下', () {
      expect(
        SessionActions.missingLoginInput(
          username: '   ',
          password: 'secret',
          allowEmptyPassword: true,
          continueSingleSession: true,
        ),
        isTrue,
      );
    });
  });
}
