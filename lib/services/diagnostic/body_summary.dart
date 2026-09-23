import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'redactor.dart';

/// 默认保留的样本字符数。摘要模式下只留"够判断页面长什么样"的一小段。
const int defaultSampleChars = 2048;

/// 摘要里最多列出的条目数，避免摘要本身变成新的"全文"。
const int _maxItems = 20;

/// 响应体摘要：只描述结构，不记录敏感值。
///
/// 设计取向是"先证据后摘要"：即使结构化解析失败，[sha256] / [byteLength] /
/// [sample] 这三样也一定拿得到，足以判断"内容变没变、大概是什么"。
///
/// 注意 [sample] 是"截断 + 脱敏后的原文片段"：凭证类内容已被规则清除，
/// 但仍可能包含课程名、教师名等业务信息。导出诊断包时必须带着这条提示，
/// 不能宣称"样本完全无隐私"。
class BodySummary {
  const BodySummary({
    required this.kind,
    required this.sha256,
    required this.byteLength,
    required this.fields,
    required this.sample,
    required this.sampleTruncated,
  });

  /// `html` / `json` / `text` / `empty`。
  final String kind;
  final String sha256;
  final int byteLength;

  /// 结构化摘要：只有键名、类型、数量、表头等，不含取值。
  final Map<String, Object?> fields;

  /// 截断后的样本，已脱敏。
  final String sample;
  final bool sampleTruncated;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'sha256': sha256,
    'byteLength': byteLength,
    'sampleTruncated': sampleTruncated,
    if (fields.isNotEmpty) 'fields': fields,
    if (sample.isNotEmpty) 'sample': sample,
  };

  /// 旧日志里的完整响应体 → 摘要。仅用于读取历史段落。
  ///
  /// 目的是让"曾经落过盘的全文明文"在再次读写时降级掉，而不是继续被保留或导出。
  static BodySummary? fromLegacyBody(String body, int byteLength) {
    if (body.isEmpty && byteLength == 0) return null;
    final truncated = body.length > defaultSampleChars;
    return BodySummary(
      kind: 'text',
      sha256: sha256Hex(body),
      byteLength: byteLength > 0 ? byteLength : body.length,
      fields: const {'legacy_full_body_dropped': true},
      sample: redactText(
        truncated ? body.substring(0, defaultSampleChars) : body,
      ),
      sampleTruncated: truncated,
    );
  }

  static BodySummary fromJson(Map<String, Object?> json) => BodySummary(
    kind: json['kind']?.toString() ?? 'text',
    sha256: json['sha256']?.toString() ?? '',
    byteLength: (json['byteLength'] as num?)?.toInt() ?? 0,
    fields: json['fields'] is Map
        ? Map<String, Object?>.from(json['fields']! as Map)
        : const {},
    sample: json['sample']?.toString() ?? '',
    sampleTruncated: json['sampleTruncated'] == true,
  );
}

/// 对响应体做摘要。
///
/// [contentType] 只用于挑选摘要器；真正的类型判定以内容为准（教务常把 HTML
/// 标成 text/html 却内容为空，或标错类型）。
BodySummary summarizeBody(
  List<int> bytes, {
  String? contentType,
  int sampleChars = defaultSampleChars,
}) {
  final byteLength = bytes.length;
  final digest = sha256HexOfBytes(bytes);
  if (byteLength == 0) {
    return BodySummary(
      kind: 'empty',
      sha256: digest,
      byteLength: 0,
      fields: const {},
      sample: '',
      sampleTruncated: false,
    );
  }

  final text = utf8.decode(bytes, allowMalformed: true);
  final kind = _detectKind(text, contentType);

  Map<String, Object?> fields = const {};
  if (kind == 'html') {
    fields = _summarizeHtml(text);
  } else if (kind == 'json') {
    fields = _summarizeJson(text);
  }

  final truncated = text.length > sampleChars;
  // 样本先截断再脱敏：避免把一个超长令牌从中间截断后反而躲过规则。
  final sample = redactText(truncated ? text.substring(0, sampleChars) : text);

  return BodySummary(
    kind: kind,
    sha256: digest,
    byteLength: byteLength,
    fields: fields,
    sample: sample,
    sampleTruncated: truncated,
  );
}

String _detectKind(String text, String? contentType) {
  final lower = (contentType ?? '').toLowerCase();
  final head = text.trimLeft();
  if (lower.contains('json') || head.startsWith('{') || head.startsWith('[')) {
    // 再确认一次能否解析，避免把普通文本误判成 JSON。
    if (_tryDecodeJson(text) != null) return 'json';
  }
  if (lower.contains('html') ||
      head.startsWith('<!') ||
      head.toLowerCase().startsWith('<html')) {
    return 'html';
  }
  return 'text';
}

Object? _tryDecodeJson(String text) {
  try {
    return jsonDecode(text);
  } catch (_) {
    return null;
  }
}

/// HTML：表格数量、表头、行列数、表单字段名与类型，以及结构哈希。
///
/// 刻意不记录单元格取值——那正是最可能夹带隐私的部分。
Map<String, Object?> _summarizeHtml(String html) {
  final fields = <String, Object?>{};
  try {
    final document = html_parser.parse(html);
    final tables = document.querySelectorAll('table');
    fields['tables'] = tables.length;

    final tableSummaries = <Map<String, Object?>>[];
    for (final table in tables.take(_maxItems)) {
      final rows = table.querySelectorAll('tr');
      final headerCells = rows.isEmpty
          ? const <dom.Element>[]
          : rows.first.querySelectorAll('th');
      final firstRowCells = rows.isEmpty
          ? const <dom.Element>[]
          : rows.first.children;
      tableSummaries.add({
        'rows': rows.length,
        'columns': firstRowCells.length,
        if (headerCells.isNotEmpty)
          'headers': headerCells
              .take(_maxItems)
              .map((cell) => cell.text.trim())
              .toList(),
      });
    }
    if (tableSummaries.isNotEmpty) fields['table_shapes'] = tableSummaries;

    final forms = <Map<String, Object?>>[];
    for (final form in document.querySelectorAll('form').take(_maxItems)) {
      final inputs = form.querySelectorAll('input, select, textarea');
      forms.add({
        'action': redactUrl(form.attributes['action'] ?? ''),
        'method': (form.attributes['method'] ?? '').toUpperCase(),
        // 只记字段名与类型，不记取值。
        'fields': inputs
            .take(_maxItems)
            .map(
              (input) => {
                'name': input.attributes['name'] ?? '',
                'type': input.attributes['type'] ?? input.localName ?? 'text',
                'has_value': (input.attributes['value'] ?? '').isNotEmpty,
              },
            )
            .toList(),
      });
    }
    if (forms.isNotEmpty) fields['forms'] = forms;

    fields['dom_sha256'] = sha256Hex(_structureSignature(document));
  } catch (error) {
    // 摘要失败不能影响元数据落盘：留下原因即可。
    fields['summary_error'] = error.toString();
  }
  return fields;
}

/// 结构签名：只保留标签名与层级，忽略文本内容，用于判断"页面结构变没变"。
String _structureSignature(dom.Document document) {
  final buffer = StringBuffer();
  void walk(dom.Element element, int depth) {
    if (depth > 12) return;
    buffer.write('${element.localName}>');
    for (final child in element.children) {
      walk(child, depth + 1);
    }
    buffer.write('<');
  }

  for (final child in document.children) {
    walk(child, 0);
  }
  return buffer.toString();
}

/// JSON：键路径、类型、数组长度；不记录取值。
Map<String, Object?> _summarizeJson(String text) {
  final fields = <String, Object?>{};
  final decoded = _tryDecodeJson(text);
  if (decoded == null) {
    fields['summary_error'] = 'json_decode_failed';
    return fields;
  }
  if (decoded is List) {
    fields['type'] = 'array';
    fields['length'] = decoded.length;
    if (decoded.isNotEmpty) {
      fields['item_type'] = _describeType(decoded.first);
    }
    return fields;
  }
  if (decoded is Map) {
    fields['type'] = 'object';
    fields['length'] = decoded.length;
    fields['keys'] = decoded.keys
        .take(_maxItems)
        .map(
          (key) => {'key': key.toString(), 'type': _describeType(decoded[key])},
        )
        .toList();
    return fields;
  }
  fields['type'] = _describeType(decoded);
  return fields;
}

String _describeType(Object? value) {
  if (value == null) return 'null';
  if (value is Map) return 'object';
  if (value is List) return 'array';
  if (value is bool) return 'bool';
  if (value is num) return 'number';
  return 'string';
}
