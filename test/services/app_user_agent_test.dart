import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/app_user_agent.dart';

void main() {
  const base =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

  /// 点号化规则：非 `[A-Za-z0-9.]` 折成点，连续点合并，去掉首尾点。
  String dotted(String value) => value
      .replaceAll(RegExp(r'[^A-Za-z0-9.]+'), '.')
      .replaceAll(RegExp(r'\.{2,}'), '.')
      .replaceAll(RegExp(r'^\.+|\.+$'), '');

  test('UA 以桌面 Chrome 为基础，末尾追加 LikeCheng 产品令牌', () {
    expect(AppUserAgent.desktop, startsWith('$base '));
    expect(
      AppUserAgent.desktop,
      matches(RegExp(r'^.{1,} LikeCheng(/[A-Za-z0-9.]+)?$')),
    );
  });

  test('版本段只用字母、数字与点号：不含 + - 与空格', () {
    final token = AppUserAgent.desktop.substring(base.length + 1);
    expect(token, startsWith('LikeCheng'));
    expect(token, isNot(contains('+')));
    expect(token, isNot(contains('-')));
    expect(token, isNot(contains(' ')));
    expect(token, isNot(contains('..')));
    expect(token, isNot(endsWith('.')));
    expect(token, isNot(endsWith('LikeCheng/')));
  });

  test('编译期版本号按点号原样对齐', () {
    // `flutter test` 与 `flutter run/build` 都注入 dart-define：
    // 注入时版本必须出现在 UA 里，未注入时只带产品名。
    final name = dotted(AppUserAgent.buildName);
    final number = dotted(AppUserAgent.buildNumber);
    if (name.isEmpty) {
      expect(AppUserAgent.desktop, endsWith(' LikeCheng'));
      return;
    }
    expect(AppUserAgent.desktop, contains(name));
    if (number.isNotEmpty) {
      expect(AppUserAgent.desktop, endsWith('LikeCheng/$name.$number'));
    }
  });

  test('产品标识固定为大驼峰', () {
    expect(AppUserAgent.productName, 'LikeCheng');
  });

  test('自有服务请求用客户端 UA：产品令牌 + (Flutter)，不伪装成浏览器', () {
    expect(AppUserAgent.client, startsWith('LikeCheng'));
    expect(AppUserAgent.client, endsWith(' (Flutter)'));
    expect(AppUserAgent.client, isNot(contains('Mozilla/')));
    expect(AppUserAgent.client, isNot(contains('+')));
  });
}
