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

  group('百度网盘推广位（默认展示 / fail-open）', () {
    test('默认展示，只有明确 false 才隐藏', () {
      expect(const RemoteFeatureFlags().baiduPromoEnabled, isTrue);
      expect(RemoteFeatureFlags.tryParse(null).baiduPromoEnabled, isTrue);
      expect(RemoteFeatureFlags.tryParse({}).baiduPromoEnabled, isTrue);
      expect(
        RemoteFeatureFlags.tryParse({'baiduPromo': false}).baiduPromoEnabled,
        isFalse,
      );
      expect(
        RemoteFeatureFlags.tryParse({'baiduPromo': true}).baiduPromoEnabled,
        isTrue,
      );
      // 非布尔值不当成关闭。
      expect(
        RemoteFeatureFlags.tryParse({'baiduPromo': 'false'}).baiduPromoEnabled,
        isTrue,
      );
    });

    test('文案与链接缺省用内置值，空串 / 非字符串忽略', () {
      const fallbackText = RemoteFeatureFlags.defaultBaiduPromoText;
      const fallbackUrl = RemoteFeatureFlags.defaultBaiduPromoUrl;
      expect(RemoteFeatureFlags.tryParse({}).baiduPromoText, fallbackText);
      expect(RemoteFeatureFlags.tryParse({}).baiduPromoUrl, fallbackUrl);
      final parsed = RemoteFeatureFlags.tryParse({
        'baiduPromoText': ' 新文案 ',
        'baiduPromoUrl': ' https://example.com/promo ',
      });
      expect(parsed.baiduPromoText, '新文案');
      expect(parsed.baiduPromoUrl, 'https://example.com/promo');
      expect(
        RemoteFeatureFlags.tryParse({'baiduPromoText': 123}).baiduPromoText,
        fallbackText,
      );
    });

    test('features 包一层也能解析推广位', () {
      final parsed = RemoteFeatureFlags.tryParse({
        'features': {'baiduPromo': false, 'baiduPromoText': '学SVIP'},
      });
      expect(parsed.baiduPromoEnabled, isFalse);
      expect(parsed.baiduPromoText, '学SVIP');
    });

    test('开发模式覆盖推广位且不影响文案 / 链接', () {
      const cloud = RemoteFeatureFlags(
        baiduPromoEnabled: true,
        baiduPromoText: 'A',
        baiduPromoUrl: 'https://a.example',
      );
      final hidden = cloud.withOverrides({
        RemoteFeatureFlags.baiduPromoKey: false,
      });
      expect(hidden.baiduPromoEnabled, isFalse);
      expect(hidden.baiduPromoText, 'A');
      expect(hidden.baiduPromoUrl, 'https://a.example');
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
