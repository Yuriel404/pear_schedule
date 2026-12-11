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

    test('八项能力齐全', () {
      expect(RuntimeSupport.supportsBackgroundSync, isTrue);
      expect(RuntimeSupport.supportsBleAdvertise, isTrue);
      expect(RuntimeSupport.supportsBleScan, isTrue);
      expect(RuntimeSupport.supportsVideoBackground, isTrue);
      expect(RuntimeSupport.supportsSelfUpdate, isTrue);
      expect(RuntimeSupport.supportsFileOpen, isTrue);
      expect(RuntimeSupport.supportsTelemetry, isTrue);
      expect(RuntimeSupport.supportsHomeWidget, isTrue);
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
      // 小组件走的是 home_widget 推数值这套，只有 Android 接上了。
      expect(RuntimeSupport.supportsHomeWidget, isFalse);
    });
  });

  group('macOS', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.macOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('没有后台周期同步与蓝牙互传，其余原生能力都在', () {
      // 桌面进程退出后没有可挂靠的后台服务。
      expect(RuntimeSupport.supportsBackgroundSync, isFalse);
      expect(RuntimeSupport.supportsSelfUpdate, isFalse);
      // 两个 BLE 插件都有 macOS 实现，但互传要先过一次权限申请，
      // permission_handler 没有 macOS 实现，点下去必然停在「未获得蓝牙权限」。
      expect(RuntimeSupport.supportsBleAdvertise, isFalse);
      expect(RuntimeSupport.supportsBleScan, isFalse);
      // video_player 与 image_picker 在 macOS 上都有实现。
      expect(RuntimeSupport.supportsVideoBackground, isTrue);
      expect(RuntimeSupport.supportsFileOpen, isTrue);
      expect(RuntimeSupport.supportsHomeWidget, isFalse);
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
      expect(RuntimeSupport.supportsHomeWidget, isFalse);
    });
  });

  group('Linux', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('蓝牙两个方向都不可用', () {
      // flutter_blue_plus 有 Linux 实现，但互传要先过权限申请，
      // permission_handler 没有 Linux 实现，按钮点下去走不通。
      expect(RuntimeSupport.supportsBleScan, isFalse);
      expect(RuntimeSupport.supportsBleAdvertise, isFalse);
      expect(RuntimeSupport.supportsBackgroundSync, isFalse);
      expect(RuntimeSupport.supportsVideoBackground, isFalse);
      expect(RuntimeSupport.supportsHomeWidget, isFalse);
    });
  });
}
