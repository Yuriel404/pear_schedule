import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late List<MethodCall> calls;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return switch (call.method) {
            'initialize' => true,
            'areNotificationsEnabled' => false,
            'requestNotificationsPermission' => true,
            _ => null,
          };
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('后台通知只检查权限，不主动申请', () async {
    final service = AppNotificationService(requestPermissionWhenNeeded: false);

    final delivered = await service.notifyBackgroundSyncTrace(
      succeeded: true,
      detail: 'Worker executed',
    );

    expect(delivered, isFalse);
    expect(
      calls.map((call) => call.method),
      containsAll(['initialize', 'areNotificationsEnabled']),
    );
    expect(
      calls.map((call) => call.method),
      isNot(contains('requestNotificationsPermission')),
    );
  });

  test('前台通知在权限未开启时仍会主动申请', () async {
    final service = AppNotificationService();

    final delivered = await service.notifyBackgroundSyncTrace(
      succeeded: true,
      detail: 'Foreground check',
    );

    expect(delivered, isTrue);
    expect(
      calls.map((call) => call.method),
      containsAll([
        'initialize',
        'areNotificationsEnabled',
        'requestNotificationsPermission',
        'show',
      ]),
    );
  });
}
