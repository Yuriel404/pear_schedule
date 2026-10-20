import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/ids_login_failure_hint.dart';

void main() {
  group('IdsLoginFailureHint.matches', () {
    test('命中 IDS 服务端的「密码错误」类文案', () {
      expect(IdsLoginFailureHint.matches('账号或密码错误'), isTrue);
      expect(IdsLoginFailureHint.matches('密码错误'), isTrue);
      expect(IdsLoginFailureHint.matches('用户不存在或密码错误'), isTrue);
    });

    test('命中「账户未激活」类文案', () {
      expect(IdsLoginFailureHint.matches('账户未激活'), isTrue);
      expect(IdsLoginFailureHint.matches('账号未激活，请先激活'), isTrue);
      expect(IdsLoginFailureHint.matches('该账户未激活'), isTrue);
    });

    test('验证码 / 兜底 / 会话类错误不命中，避免打扰', () {
      expect(
        IdsLoginFailureHint.matches('登录失败，请检查账号、密码或验证码'),
        isFalse,
      );
      expect(IdsLoginFailureHint.matches('统一身份认证需要验证码'), isFalse);
      expect(IdsLoginFailureHint.matches('验证码状态查询失败，请稍后重试'), isFalse);
      expect(IdsLoginFailureHint.matches('统一身份认证登录页解析失败'), isFalse);
      expect(IdsLoginFailureHint.matches('本科教务系统登录未完成，请重新登录'), isFalse);
      expect(IdsLoginFailureHint.matches('网络连接失败，请稍后重试'), isFalse);
      expect(IdsLoginFailureHint.matches('请输入学号和密码'), isFalse);
    });

    test('空文案与 null 不命中', () {
      expect(IdsLoginFailureHint.matches(null), isFalse);
      expect(IdsLoginFailureHint.matches(''), isFalse);
    });
  });

  group('IdsLoginFailureHint 文案与链接', () {
    test('提醒共两条：账户状态 + 单浏览器登录偏好', () {
      expect(IdsLoginFailureHint.reminders, hasLength(2));
      expect(IdsLoginFailureHint.reminders.first, contains('ids.njust.edu.cn'));
      expect(IdsLoginFailureHint.reminders.first, contains('账户是否可用'));
      expect(IdsLoginFailureHint.reminders.last, contains('只能在一个浏览器上登录'));
      expect(IdsLoginFailureHint.reminders.last, contains('取消勾选'));
    });

    test('链接地址指向 IDS 主页与偏好设置页', () {
      expect(IdsLoginFailureHint.idsHomeUrl, 'https://ids.njust.edu.cn');
      expect(
        IdsLoginFailureHint.preferencesUrl,
        'https://ids.njust.edu.cn/personalInfo/personCenter/index.html'
        '#/preferences',
      );
    });
  });
}
