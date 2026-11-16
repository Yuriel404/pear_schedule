import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/remote_feature_flags.dart';
import 'package:njust_schedule/repositories/feature_flag_repository.dart';
import 'package:njust_schedule/services/dev_mode_service.dart';
import 'package:njust_schedule/services/remote_content_service.dart';

/// 云端开关固定返回指定值的仓储；不触发真实网络。
({FeatureFlagRepository repo, DevModeService devMode}) _repository({
  required bool cloudEnabled,
}) {
  final devMode = DevModeService();
  return (
    repo: FeatureFlagRepository(
      RemoteContentService(
        client: MockClient(
          (request) async => http.Response.bytes(
            utf8.encode(jsonEncode({'baiduNetdisk': cloudEnabled})),
            200,
          ),
        ),
      ),
      devMode: devMode,
    ),
    devMode: devMode,
  );
}

void main() {
  test('云端关闭时默认不给入口（fail-closed）', () async {
    final (:repo, :devMode) = _repository(cloudEnabled: false);
    addTearDown(devMode.dispose);
    final flags = await repo.load();
    expect(flags.baiduNetdiskEnabled, isFalse);
  });

  test('开发模式覆盖为开启时，无视云端关闭', () async {
    final (:repo, :devMode) = _repository(cloudEnabled: false);
    addTearDown(devMode.dispose);
    expect((await repo.load()).baiduNetdiskEnabled, isFalse);

    devMode.setOverride(RemoteFeatureFlags.baiduNetdiskKey, true);
    expect((await repo.load()).baiduNetdiskEnabled, isTrue);
  });

  test('开发模式覆盖为关闭时，无视云端开启', () async {
    final (:repo, :devMode) = _repository(cloudEnabled: true);
    addTearDown(devMode.dispose);
    expect((await repo.load()).baiduNetdiskEnabled, isTrue);

    devMode.setOverride(RemoteFeatureFlags.baiduNetdiskKey, false);
    expect((await repo.load()).baiduNetdiskEnabled, isFalse);
  });

  test('恢复「跟随云端」后回落到云端值', () async {
    final (:repo, :devMode) = _repository(cloudEnabled: false);
    addTearDown(devMode.dispose);
    devMode.setOverride(RemoteFeatureFlags.baiduNetdiskKey, true);
    expect((await repo.load()).baiduNetdiskEnabled, isTrue);

    devMode.setOverride(RemoteFeatureFlags.baiduNetdiskKey, null);
    expect((await repo.load()).baiduNetdiskEnabled, isFalse);
  });

  test('loadCloud 拿到的始终是云端原值，不受覆盖影响', () async {
    final (:repo, :devMode) = _repository(cloudEnabled: false);
    addTearDown(devMode.dispose);
    devMode.setOverride(RemoteFeatureFlags.baiduNetdiskKey, true);

    expect((await repo.load()).baiduNetdiskEnabled, isTrue);
    expect((await repo.loadCloud()).baiduNetdiskEnabled, isFalse);
  });
}
