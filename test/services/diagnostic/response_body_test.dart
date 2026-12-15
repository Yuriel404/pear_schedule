import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic/response_body.dart';

List<int> utf8Bytes(String text) => utf8.encode(text);

const String sampleHtml = '''
<html><head><title>学生个人中心</title><meta charset="UTF-8"></head>
<body>
<table>
  <tr><th>课程名称</th><th>周次</th></tr>
  <tr><td>高等数学</td><td>1-16</td></tr>
</table>
<form action="/njlgdx/xskb/xskb_list.do?token=tok_123456" method="post">
  <input name="password" type="password" value="secret123">
</form>
</body></html>
''';

void main() {
  group('正文：原样保留', () {
    test('空响应体', () {
      final body = readResponseBody(const []);
      expect(body.kind, 'empty');
      expect(body.byteLength, 0);
      expect(body.body, isEmpty);
      expect(body.isEmpty, isTrue);
    });

    test('整页保留，且与原文逐字符相同', () {
      final body = readResponseBody(utf8Bytes(sampleHtml));
      expect(body.kind, 'html');
      expect(body.byteLength, utf8Bytes(sampleHtml).length);
      expect(body.bodyTruncated, isFalse);
      expect(body.body, sampleHtml);
    });

    test('密码、令牌等原样保留，否则无法复现', () {
      final body = readResponseBody(utf8Bytes(sampleHtml));
      expect(body.body, contains('secret123'));
      expect(body.body, contains('tok_123456'));
    });

    test('超出上限才截断，原始字节数照常记录', () {
      final huge = '<html><body>${'x' * 5000}</body></html>';
      final body = readResponseBody(utf8Bytes(huge), bodyLimit: 100);
      expect(body.bodyTruncated, isTrue);
      expect(body.body.length, 100);
      expect(body.byteLength, utf8Bytes(huge).length);
    });

    test('默认不截断，巨大的响应正文也完整保留', () {
      final huge = '<html><body>${'x' * (defaultBodyLimit + 5000)}</body></html>';
      final body = readResponseBody(utf8Bytes(huge));
      expect(body.bodyTruncated, isFalse);
      expect(body.body, huge);
      expect(body.byteLength, utf8Bytes(huge).length);
    });

    test('解不出的字节不会丢，结构信息照样能读', () {
      final gbk = <int>[
        ...utf8Bytes('<html><head><title>'),
        0xD6, 0xD0, // '中' 的 GBK 编码
        0xCE, 0xC4, // '文' 的 GBK 编码
        ...utf8Bytes('</title></head><body>x</body></html>'),
      ];
      final body = readResponseBody(gbk);
      expect(body.byteLength, gbk.length);
      expect(body.body, contains('<body>'));
      expect(body.body, contains('</html>'));
    });
  });

  group('标题：从响应里摘出来，完整保留', () {
    test('提取 <title>', () {
      expect(readResponseBody(utf8Bytes(sampleHtml)).title, '学生个人中心');
    });

    test('没有 title 时为空串', () {
      final body = readResponseBody(utf8Bytes('<html><body>x</body></html>'));
      expect(body.title, isEmpty);
    });

    test('长标题不截断', () {
      final long = '标' * 300;
      final body = readResponseBody(
        utf8Bytes('<html><title>$long</title></html>'),
      );
      expect(body.title, long);
    });
  });

  group('类型判定', () {
    test('json', () {
      expect(readResponseBody(utf8Bytes('{"a":1}')).kind, 'json');
    });

    test('纯文本', () {
      expect(readResponseBody(utf8Bytes('hello')).kind, 'text');
    });

    test('内容与 Content-Type 冲突时以内容为准', () {
      // 教务常把 JSON 接口标成 text/html，这里不能信声明。
      expect(
        readResponseBody(utf8Bytes('{"a":1}'), contentType: 'text/html').kind,
        'json',
      );
    });
  });

  group('序列化', () {
    test('往返一致', () {
      final body = readResponseBody(utf8Bytes(sampleHtml));
      final restored = ResponseBody.fromJson(
        Map<String, Object?>.from(body.toJson()),
      );
      expect(restored.kind, body.kind);
      expect(restored.byteLength, body.byteLength);
      expect(restored.title, body.title);
      expect(restored.body, body.body);
      expect(restored.bodyTruncated, body.bodyTruncated);
    });

    test('落盘只有原始信息，没有任何派生字段', () {
      final json = readResponseBody(utf8Bytes(sampleHtml)).toJson();
      expect(json.keys.toSet(), {
        'kind',
        'byteLength',
        'title',
        'body',
        'bodyTruncated',
      });
    });

    test('能从旧的 sample 字段读回正文', () {
      final restored = ResponseBody.fromJson({'kind': 'html', 'sample': '老数据'});
      expect(restored.body, '老数据');
    });

    test('旧段落以 responseBody 存放的正文原样读回', () {
      final restored = ResponseBody.fromLegacyText('<html>x</html>', 14);
      expect(restored, isNotNull);
      expect(restored!.body, '<html>x</html>');
      expect(restored.byteLength, 14);
      expect(restored.bodyTruncated, isFalse);
    });

    test('旧段落正文不再被二次截断', () {
      final huge = '<html>${'z' * (defaultBodyLimit + 100)}</html>';
      final restored = ResponseBody.fromLegacyText(huge, huge.length);
      expect(restored!.body.length, huge.length);
      expect(restored.bodyTruncated, isFalse);
    });
  });
}
