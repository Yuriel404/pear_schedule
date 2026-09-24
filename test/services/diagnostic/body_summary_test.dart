import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic/body_summary.dart';
import 'package:njust_schedule/services/diagnostic/redactor.dart';

List<int> utf8Bytes(String text) => utf8.encode(text);

const String sampleHtml = '''
<html><head><title>学生个人中心</title><meta charset="UTF-8"></head>
<body>
<table>
  <tr><th>课程名称</th><th>周次</th></tr>
  <tr><td>高等数学</td><td>1-16</td></tr>
  <tr><td>大学物理</td><td>1-8</td></tr>
</table>
<form action="/njlgdx/xskb/xskb_list.do?token=tok_123456" method="post">
  <input name="password" type="password" value="secret123">
  <input name="xnxqid">
</form>
</body></html>
''';

void main() {
  group('基础元数据：任何情况下都必须拿到', () {
    test('空响应体', () {
      final summary = summarizeBody(const []);
      expect(summary.kind, 'empty');
      expect(summary.byteLength, 0);
      expect(summary.body, isEmpty);
      expect(summary.sha256, sha256Hex(''));
    });

    test('sha256、字节数与字符数', () {
      final summary = summarizeBody(utf8Bytes('abc'));
      expect(
        summary.sha256,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(summary.byteLength, 3);
      expect(summary.textLength, 3);
    });
  });

  group('正文：默认整页保留，能直接判断是否改版', () {
    test('普通页面完整保留正文，不截断', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      expect(summary.bodyTruncated, isFalse);
      // textLength 是脱敏前的原始长度，不受占位符替换影响
      expect(summary.textLength, sampleHtml.length);
      // 单元格内容必须能看到——这正是判断页面长什么样的依据
      expect(summary.body, contains('高等数学'));
      expect(summary.body, contains('学生个人中心'));
      expect(summary.body.length, greaterThan(sampleHtml.length ~/ 2));
    });

    test('超出上限才截断并标记', () {
      final huge = '<html><body>${'x' * 5000}</body></html>';
      final summary = summarizeBody(utf8Bytes(huge), bodyLimit: 100);
      expect(summary.bodyTruncated, isTrue);
      expect(summary.body.length, 100);
      // 原始长度仍然完整记录，便于知道"一共多大"
      expect(summary.byteLength, huge.length);
      expect(summary.textLength, huge.length);
    });
  });

  group('标题与字符集：回答"这是哪个页面"', () {
    test('提取 <title>', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      expect(summary.title, '学生个人中心');
    });

    test('没有 title 时为空串', () {
      final summary = summarizeBody(utf8Bytes('<html><body>x</body></html>'));
      expect(summary.title, isEmpty);
    });

    test('charset 优先取响应头', () {
      final summary = summarizeBody(
        utf8Bytes('<html><meta charset="utf-8"></html>'),
        contentType: 'text/html;charset=GBK',
      );
      expect(summary.charset, 'GBK');
    });

    test('响应头没有时从 meta 推断', () {
      final summary = summarizeBody(
        utf8Bytes('<html><head><meta charset="gb2312"></head></html>'),
      );
      expect(summary.charset, 'GB2312');
    });
  });

  group('乱码提示：GBK 页面不能被误判成改版', () {
    test('GBK 字节按 UTF-8 解码会被标记 encodingSuspect', () {
      final gbk = <int>[
        ...utf8Bytes('<html><head><title>'),
        0xD6, 0xD0, // '中' 的 GBK 编码
        0xCE, 0xC4, // '文' 的 GBK 编码
        ...utf8Bytes(
          '</title></head><body><table><tr><th>a</th></tr></table></body></html>',
        ),
      ];
      final summary = summarizeBody(gbk);
      expect(summary.encodingSuspect, isTrue);
      // 标签与结构是 ASCII，GBK 下依然可读，结构指纹仍可信
      expect(summary.kind, 'html');
      expect(summary.fields['tables'], 1);
      expect(summary.title, contains('\uFFFD'));
    });

    test('正常 UTF-8 不会被误标', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      expect(summary.encodingSuspect, isFalse);
    });
  });

  group('HTML 结构指纹：用于判断"结构有没有变"', () {
    test('表格数量、行列数与表头', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      expect(summary.kind, 'html');
      expect(summary.fields['tables'], 1);
      final shapes = summary.fields['table_shapes'] as List;
      expect(shapes.first['rows'], 3);
      expect(shapes.first['columns'], 2);
      expect(shapes.first['headers'], ['课程名称', '周次']);
    });

    test('表单只记字段名与类型', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      final forms = summary.fields['forms'] as List;
      final first = forms.first as Map;
      expect(first['method'], 'POST');
      final fields = first['fields'] as List;
      expect(fields.map((field) => (field as Map)['name']), [
        'password',
        'xnxqid',
      ]);
      expect(fields.first['type'], 'password');
      expect(fields.first['has_value'], isTrue);
    });

    test('表单 action 里的 token 已脱敏', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      expect(summary.fields.toString(), isNot(contains('tok_123456')));
    });

    test('结构相同哈希一致，结构变化哈希不同', () {
      final a = summarizeBody(
        utf8Bytes(
          '<html><body><table><tr><th>a</th></tr></table></body></html>',
        ),
      );
      final b = summarizeBody(
        utf8Bytes(
          '<html><body><table><tr><th>b</th></tr></table></body></html>',
        ),
      );
      final c = summarizeBody(
        utf8Bytes(
          '<html><body><div><table><tr><th>a</th></tr></table></div></body></html>',
        ),
      );
      expect(a.domSha256, b.domSha256);
      expect(a.domSha256, isNot(c.domSha256));
    });
  });

  group('JSON 摘要', () {
    test('对象：键名与类型', () {
      final summary = summarizeBody(
        utf8Bytes('{"errno":0,"message":"ok","data":[1,2,3]}'),
      );
      expect(summary.kind, 'json');
      expect(summary.fields['type'], 'object');
      final keys = summary.fields['keys'] as List;
      expect(keys.map((item) => (item as Map)['key']), [
        'errno',
        'message',
        'data',
      ]);
      // 正文仍完整保留，取值看得见
      expect(summary.body, contains('ok'));
    });
  });

  group('正文仍要脱敏', () {
    test('正文里的密码被替换', () {
      final summary = summarizeBody(utf8Bytes('{"password":"secret123"}'));
      expect(summary.body, contains('<redacted>'));
      expect(summary.body, isNot(contains('secret123')));
    });

    test('截断不会漏掉敏感内容', () {
      final summary = summarizeBody(
        utf8Bytes('${'a' * 200}password=secret123&other=1'),
      );
      expect(summary.body, isNot(contains('secret123')));
    });

    test('整条摘要序列化后不含明文凭证', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      final json = jsonEncode(summary.toJson());
      expect(json, isNot(contains('secret123')));
      expect(json, isNot(contains('tok_123456')));
    });
  });

  group('序列化', () {
    test('toJson / fromJson 往返一致', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      final restored = BodySummary.fromJson(
        Map<String, Object?>.from(summary.toJson()),
      );
      expect(restored.kind, summary.kind);
      expect(restored.sha256, summary.sha256);
      expect(restored.byteLength, summary.byteLength);
      expect(restored.textLength, summary.textLength);
      expect(restored.title, summary.title);
      expect(restored.charset, summary.charset);
      expect(restored.encodingSuspect, summary.encodingSuspect);
      expect(restored.body, summary.body);
      expect(restored.bodyTruncated, summary.bodyTruncated);
      expect(restored.domSha256, summary.domSha256);
    });

    test('能从旧的 sample 字段读回正文', () {
      final restored = BodySummary.fromJson({'kind': 'html', 'sample': '老数据'});
      expect(restored.body, '老数据');
    });
  });
}
