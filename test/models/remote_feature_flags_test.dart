import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/remote_feature_flags.dart';
import 'package:njust_schedule/services/remote_content_service.dart';

http.Response jsonResponse(Object? payload) => http.Response.bytes(
  utf8.encode(jsonEncode(payload)),
  200,
);

void main() {
  group('功能开关解析（默认关闭）', () {
    test('缺失 / 错误类型 / 顶层非法都按关闭处理', () {
      expect(RemoteFeatureFlags.tryParse(null).baiduNetdiskEnabled, isFalse);
      expect(
        RemoteFeatureFlags.tryParse('not a map').baiduNetdiskEnabled,
        isFalse,
      );
      expect(
        RemoteFeatureFlags.tryParse({}).baiduNetdiskEnabled,
        isFalse,
      );
      expect(
        RemoteFeatureFlags.tryParse({'baiduNetdisk': false}).baiduNetdiskEnabled,
        isFalse,
      );
      expect(
        RemoteFeatureFlags.tryParse({'baiduNetdisk': 'true'})
            .baiduNetdiskEnabled,
        isFalse,
      );
    });

    test('顶层与 features 包一层的 true 都能开启', () {
      expect(
        RemoteFeatureFlags.tryParse({'baiduNetdisk': true}).baiduNetdiskEnabled,
        isTrue,
      );
      expect(
        RemoteFeatureFlags.tryParse({'features': {'baiduNetdisk': true}})
            .baiduNetdiskEnabled,
        isTrue,
      );
    });
  });

  group('开发模式覆盖', () {
    test('覆盖优先于云端值', () {
      const cloud = RemoteFeatureFlags(baiduNetdiskEnabled: false);
      expect(
        cloud
            .withOverrides({RemoteFeatureFlags.baiduNetdiskKey: true})
            .baiduNetdiskEnabled,
        isTrue,
      );
      expect(
        const RemoteFeatureFlags(baiduNetdiskEnabled: true)
            .withOverrides({RemoteFeatureFlags.baiduNetdiskKey: false})
            .baiduNetdiskEnabled,
        isFalse,
      );
    });

    test('没有对应键时保持云端值', () {
      const cloud = RemoteFeatureFlags(baiduNetdiskEnabled: true);
      expect(cloud.withOverrides(const {}).baiduNetdiskEnabled, isTrue);
      expect(
        cloud.withOverrides(const {'otherFeature': false}).baiduNetdiskEnabled,
        isTrue,
      );
    });
  });

  group('远端拉取（静默失败、fail-closed）', () {
    test('明确 true 时开启', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => jsonResponse({'baiduNetdisk': true}),
        ),
      );
      final flags = await service.fetchFeatureFlags();
      expect(flags.baiduNetdiskEnabled, isTrue);
    });

    test('404 / 非法 JSON 时维持关闭且不抛异常', () async {
      final notFound = RemoteContentService(
        client: MockClient((request) async => http.Response('nope', 404)),
      );
      expect((await notFound.fetchFeatureFlags()).baiduNetdiskEnabled, isFalse);

      final malformed = RemoteContentService(
        client: MockClient(
          (request) async => http.Response('<html>劫持</html>', 200),
        ),
      );
      expect(
        (await malformed.fetchFeatureFlags()).baiduNetdiskEnabled,
        isFalse,
      );
    });
  });
}
