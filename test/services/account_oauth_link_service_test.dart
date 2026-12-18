import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/account_oauth_link_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('读取原生层暂存的账号中心 OAuth 回调', () async {
    const channel = MethodChannel('test/account_oauth');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takeInitial');
      return 'likecheng://oauth/account?code=code&state=state';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final service = AccountOAuthLinkService(channel: channel);
    final received = service.links.first;
    await service.start();
    await service.consumeInitial();
    final uri = await received;

    expect(uri.queryParameters['code'], 'code');
    expect(uri.queryParameters['state'], 'state');
    service.dispose();
  });
}
