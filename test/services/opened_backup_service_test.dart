import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/opened_backup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('从原生通道读取并解析备份文件', () async {
    const channel = MethodChannel('test/opened_backup');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takeInitial');
      return <String, Object?>{
        'name': '我的备份.likecheng',
        'bytes': Uint8List.fromList([1, 2, 3, 4]),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final service = OpenedBackupService(channel: channel);
    await service.start();
    final file = await service.consumeInitial();

    expect(file?.name, '我的备份.likecheng');
    expect(file?.bytes, [1, 2, 3, 4]);
    service.dispose();
  });
}
