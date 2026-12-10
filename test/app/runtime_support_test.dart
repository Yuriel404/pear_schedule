import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/runtime_support.dart';

/// 能力的判断依据必须是「插件在目标平台有没有实现」。
///
/// 这一组测试把各能力在各平台上的取值钉死。改动 `pubspec.yaml` 里的插件、
/// 或者在桌面端接上新的原生实现时，这些断言会先失败，提醒回来同步这里。
///
/// 测试跑在 VM 上，`kIsWeb` 恒为 false，所以只覆盖原生平台。
void main() {
  group('Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('六项能力齐全', () {
      expect(RuntimeSupport.supportsBackgroundSync, isTrue);
      expect(RuntimeSupport.supportsBleAdvertise, isTrue);
      expect(RuntimeSupport.supportsBleScan, isTrue);
      expect(RuntimeSupport.supportsVideoBackground, isTrue);
      expect(RuntimeSupport.supportsSelfUpdate, isTrue);
      expect(RuntimeSupport.supportsFileOpen, isTrue);
      expect(RuntimeSupport.supportsTelemetry, isTrue);
    });
  });

  group('iOS', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('没有应用内安装 APK 的能力', () {
      expect(RuntimeSupport.supportsSelfUpdate, isFalse);
      expect(RuntimeSupport.supportsBackgroundSync, isTrue);
      expect(RuntimeSupport.supportsVideoBackground, isTrue);
      expect(RuntimeSupport.supportsBleAdvertise, isTrue);
      expect(RuntimeSupport.supportsBleScan, isTrue);
    });
  });

  group('macOS', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.macOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('没有后台周期同步，其余原生能力都在', () {
      // 桌面进程退出后没有可挂靠的后台服务。
      expect(RuntimeSupport.supportsBackgroundSync, isFalse);
      expect(RuntimeSupport.supportsSelfUpdate, isFalse);
      expect(RuntimeSupport.supportsBleAdvertise, isTrue);
      expect(RuntimeSupport.supportsBleScan, isTrue);
      expect(RuntimeSupport.supportsVideoBackground, isTrue);
      expect(RuntimeSupport.supportsFileOpen, isTrue);
    });
  });

  group('Windows', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('只能当蓝牙接收端，其余桌面能力全无', () {
      // flutter_ble_peripheral 有 Windows 实现，flutter_blue_plus 没有。
      expect(RuntimeSupport.supportsBleAdvertise, isTrue);
      expect(RuntimeSupport.supportsBleScan, isFalse);
      expect(RuntimeSupport.supportsBackgroundSync, isFalse);
      expect(RuntimeSupport.supportsVideoBackground, isFalse);
      expect(RuntimeSupport.supportsSelfUpdate, isFalse);
      expect(RuntimeSupport.supportsFileOpen, isFalse);
      expect(RuntimeSupport.supportsTelemetry, isFalse);
    });
  });

  group('Linux', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('只能当蓝牙发送端', () {
      // flutter_blue_plus 有 Linux 实现，flutter_ble_peripheral 没有。
      expect(RuntimeSupport.supportsBleScan, isTrue);
      expect(RuntimeSupport.supportsBleAdvertise, isFalse);
      expect(RuntimeSupport.supportsBackgroundSync, isFalse);
      expect(RuntimeSupport.supportsVideoBackground, isFalse);
    });
  });
}
