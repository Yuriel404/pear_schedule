import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/dev_mode_service.dart';

const _key = 'baiduNetdisk';

void main() {
  test('默认没有任何覆盖：所有功能跟随云端', () {
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    expect(devMode.hasOverrides, isFalse);
    expect(devMode.overrideFor(_key), isNull);
  });

  test('开启 / 关闭覆盖都会生效并通知监听者', () {
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    var notified = 0;
    devMode.addListener(() => notified++);

    devMode.setOverride(_key, true);
    expect(devMode.overrideFor(_key), isTrue);
    expect(devMode.overrides, {_key: true});
    expect(notified, 1);

    devMode.setOverride(_key, false);
    expect(devMode.overrideFor(_key), isFalse);
    expect(notified, 2);
  });

  test('传 null 恢复跟随云端', () {
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    devMode.setOverride(_key, false);
    expect(devMode.hasOverrides, isTrue);

    devMode.setOverride(_key, null);
    expect(devMode.overrideFor(_key), isNull);
    expect(devMode.hasOverrides, isFalse);
  });

  test('重复设置相同值 / 清除不存在的覆盖都不触发通知', () {
    final devMode = DevModeService();
    addTearDown(devMode.dispose);
    var notified = 0;
    devMode.addListener(() => notified++);

    devMode.setOverride(_key, null);
    expect(notified, 0);

    devMode.setOverride(_key, true);
    devMode.setOverride(_key, true);
    expect(notified, 1);
  });
}
