import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic/body_summary.dart';
import 'package:njust_schedule/services/diagnostic/redactor.dart';

List<int> utf8Bytes(String text) => utf8.encode(text);

const String sampleHtml = '''
<html><body>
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
      expect(summary.sample, isEmpty);
      expect(summary.sha256, sha256Hex(''));
    });

    test('sha256 与字节数正确', () {
      final summary = summarizeBody(utf8Bytes('abc'));
      expect(
        summary.sha256,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(summary.byteLength, 3);
    });

    test('样本超长时截断并标记', () {
      final summary = summarizeBody(utf8Bytes('x' * 5000), sampleChars: 100);
      expect(summary.sampleTruncated, isTrue);
      expect(summary.sample.length, 100);
      expect(summary.byteLength, 5000);
    });
  });

  group('HTML 摘要：只记结构，不记取值', () {
    test('表格数量、行列数与表头', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      expect(summary.kind, 'html');
      expect(summary.fields['tables'], 1);
      final shapes = summary.fields['table_shapes'] as List;
      expect(shapes.first['rows'], 3);
      expect(shapes.first['columns'], 2);
      expect(shapes.first['headers'], ['课程名称', '周次']);
    });

    test('表单只记字段名与类型，不记取值', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      final forms = summary.fields['forms'] as List;
      final first = forms.first as Map;
      expect(first['method'], 'POST');
      final fields = first['fields'] as List;
      expect(
        fields.map((field) => (field as Map)['name']),
        ['password', 'xnxqid'],
      );
      expect(fields.first['type'], 'password');
      expect(fields.first['has_value'], isTrue);
    });

    test('结构化摘要里不出现单元格取值与表单取值', () {
      final summary = summarizeBody(utf8Bytes(sampleHtml));
      final text = summary.fields.toString();
      expect(text, isNot(contains('高等数学')));
      expect(text, isNot(contains('大学物理')));
      expect(text, isNot(contains('secret123')));
      // 表单 action 里的 token 也要脱敏
      expect(text, isNot(contains('tok_123456')));
    });

    test('结构哈希可比较：结构相同则一致，结构变化则不同', () {
      final a = summarizeBody(utf8Bytes('<html><body><table><tr><th>a</th></tr></table></body></html>'));
      final b = summarizeBody(utf8Bytes('<html><body><table><tr><th>b</th></tr></table></body></html>'));
      final c = summarizeBody(utf8Bytes('<html><body><div><table><tr><th>a</th></tr></table></div></body></html>'));
      expect(a.fields['dom_sha256'], b.fields['dom_sha256']);
      expect(a.fields['dom_sha256'], isNot(c.fields['dom_sha256']));
    });
  });

  group('JSON 摘要', () {
    test('对象：键名与类型，不含取值', () {
      final summary = summarizeBody(
        utf8Bytes('{"errno":0,"message":"ok","data":[1,2,3]}'),
      );
      expect(summary.kind, 'json');
      expect(summary.fields['type'], 'object');
      expect(summary.fields['length'], 3);
      final keys = summary.fields['keys'] as List;
      expect(keys.map((item) => (item as Map)['key']), [
        'errno',
        'message',
        'data',
      ]);
      expect(keys.map((item) => (item as Map)['type']), [
        'number',
        'string',
        'array',
      ]);
      expect(summary.fields.toString(), isNot(contains('ok')));
    });

    test('数组：长度与元素类型', () {
      final summary = summarizeBody(utf8Bytes('[1,2,3,4]'));
      expect(summary.fields['type'], 'array');
      expect(summary.fields['length'], 4);
      expect(summary.fields['item_type'], 'number');
    });
  });

  group('样本仍要脱敏', () {
    test('JSON 中的密码在样本里被替换', () {
      final summary = summarizeBody(utf8Bytes('{"password":"secret123"}'));
      expect(summary.sample, contains('<redacted>'));
      expect(summary.sample, isNot(contains('secret123')));
    });

    test('样本不会因为截断而漏掉敏感内容', () {
      final summary = summarizeBody(
        utf8Bytes('${"a" * 200}password=secret123&other=1'),
        sampleChars: 2048,
      );
      expect(summary.sample, isNot(contains('secret123')));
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
      expect(restored.sampleTruncated, summary.sampleTruncated);
      expect(restored.fields['tables'], summary.fields['tables']);
    });
  });
}
