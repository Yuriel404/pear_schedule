import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/baidu_oauth_link_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('读取原生层暂存的百度网盘 OAuth 回调', () async {
    const channel = MethodChannel('test/baidu_oauth');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takeInitial');
      return 'likecheng://oauth/baidu?code=code&state=state';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final service = BaiduOAuthLinkService(channel: channel);
    final received = service.links.first;
    await service.start();
    await service.consumeInitial();
    final uri = await received;

    expect(uri.queryParameters['code'], 'code');
    expect(uri.queryParameters['state'], 'state');
    service.dispose();
  });
}
