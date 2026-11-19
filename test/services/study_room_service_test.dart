import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/study_room_service.dart';

/// 研讨室登录页的 `alert(...)` 语义是本项目最容易踩的坑之一：系统对**任何**
/// 凭据失败都只回一句「请输入用户名！」，原文照抄给用户会被读成「账号没填」。
/// 这里把「原文 → 给用户看的话」的映射钉住，文案以用户审核过的极简版为准。
void main() {
  group('describeLoginFailure', () {
    test('「请输入用户名！」是通用失败提示，翻成一句结论且不透传原文', () {
      expect(describeLoginFailure('请输入用户名！'), '校园卡号或密码不正确');
    });

    test('半角感叹号 / 无标点的变体同样识别', () {
      for (final raw in ['请输入用户名!', '请输入用户名', ' 请输入用户名！ ']) {
        expect(
          describeLoginFailure(raw),
          isNot(contains('请输入用户名')),
          reason: '原文「$raw」被透传了',
        );
      }
    });

    test('用户不存在类文案也归到凭据问题', () {
      expect(describeLoginFailure('用户不存在'), '校园卡号或密码不正确');
    });

    test('页面没有 alert 文案时给出通用兜底，而不是空串', () {
      expect(describeLoginFailure(''), '登录失败，请稍后重试');
    });

    test('已知的其他业务提示保持原文，不被误改', () {
      expect(describeLoginFailure('该用户已被锁定'), '该用户已被锁定');
    });
  });
}
