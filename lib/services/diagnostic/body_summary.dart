import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'redactor.dart';

/// 完整保留的正文字符上限（不是字节）。
///
/// 诊断日志默认关闭，用户是为了排查问题才打开；这种场景下"看得见页面长什么样"
/// 比"省几 KB"重要得多，所以默认保留完整正文，只用这个上限挡住异常巨大的响应。
const int defaultBodyLimit = 256 * 1024;

/// 标题最多保留的字符数。
const int _titleLimit = 200;

/// 摘要里最多列出的条目数。
const int _maxItems = 20;

/// 响应体摘要。
///
/// 同时提供三层信息，回答不同的问题：
/// - [body] 原始正文（已脱敏）：**页面到底长什么样**、"是不是改版了"；
/// - [title] / [charset]：**这是哪个页面**，以及为什么中文是乱码；
/// - [fields] 结构指纹（表格形状、表单字段、[domSha256]）：**结构有没有变**，
///   比人眼比对整页更快、更准。
class BodySummary {
  const BodySummary({
    required this.kind,
    required this.sha256,
    required this.byteLength,
    required this.textLength,
    required this.title,
    required this.charset,
    required this.encodingSuspect,
    required this.fields,
    required this.body,
    required this.bodyTruncated,
  });

  /// `html` / `json` / `text` / `empty`。
  final String kind;
  final String sha256;

  /// 原始字节数（压缩前的实际接收量）。
  final int byteLength;

  /// 按 UTF-8 解码后的字符数。
  final int textLength;

  /// `<title>` 文本，已脱敏并截断。
  final String title;

  /// 声明或推断出的字符集，例如 `GBK`；无法判断时为 `unknown`。
  final String charset;

  /// 解码结果里出现了替换字符（U+FFFD）。
  ///
  /// 学校旧版教务页是 GBK，按 UTF-8 解码后中文会整段乱码——**这是解码问题，
  /// 不是页面改版**。必须显式标出来，否则排查时会把乱码误判成"页面变了"。
  /// 标签名、id、class 等 ASCII 内容在 GBK 下仍然可读，结构指纹依然可信。
  final bool encodingSuspect;

  /// 结构摘要：只有键名、类型、数量、表头等，不含取值。
  final Map<String, Object?> fields;

  /// 原始正文（已脱敏）。默认保留全文，超过 [defaultBodyLimit] 才截断。
  final String body;
  final bool bodyTruncated;

  /// 结构指纹，便于直接比对两次请求的结构是否一致。
  String get domSha256 => fields['dom_sha256']?.toString() ?? '';

  Map<String, Object?> toJson() => {
    'kind': kind,
    'sha256': sha256,
    'byteLength': byteLength,
    'textLength': textLength,
    if (title.isNotEmpty) 'title': title,
    'charset': charset,
    'encodingSuspect': encodingSuspect,
    'bodyTruncated': bodyTruncated,
    if (fields.isNotEmpty) 'fields': fields,
    if (body.isNotEmpty) 'body': body,
  };

  /// 旧日志里的完整响应体 → 摘要。仅用于读取历史段落。
  ///
  /// 目的是让"曾经落过盘的全文明文"在再次读写时至少过一遍脱敏规则。
  static BodySummary? fromLegacyBody(String body, int byteLength) {
    if (body.isEmpty && byteLength == 0) return null;
    final truncated = body.length > defaultBodyLimit;
    return BodySummary(
      kind: 'text',
      sha256: sha256Hex(body),
      byteLength: byteLength > 0 ? byteLength : body.length,
      textLength: body.length,
      title: '',
      charset: 'unknown',
      encodingSuspect: false,
      fields: const {'legacy_body_redacted': true},
      body: redactHtml(truncated ? body.substring(0, defaultBodyLimit) : body),
      bodyTruncated: truncated,
    );
  }

  static BodySummary fromJson(Map<String, Object?> json) => BodySummary(
    kind: json['kind']?.toString() ?? 'text',
    sha256: json['sha256']?.toString() ?? '',
    byteLength: (json['byteLength'] as num?)?.toInt() ?? 0,
    textLength: (json['textLength'] as num?)?.toInt() ?? 0,
    title: json['title']?.toString() ?? '',
    charset: json['charset']?.toString() ?? 'unknown',
    encodingSuspect: json['encodingSuspect'] == true,
    fields: json['fields'] is Map
        ? Map<String, Object?>.from(json['fields']! as Map)
        : const {},
    body: json['body']?.toString() ?? json['sample']?.toString() ?? '',
    bodyTruncated: json['bodyTruncated'] == true,
  );
}

/// 对响应体做摘要。
///
/// [contentType] 只用于挑选摘要器；真正的类型判定以内容为准（教务常把 HTML
/// 标成 text/html 却内容为空，或标错类型）。
BodySummary summarizeBody(
  List<int> bytes, {
  String? contentType,
  int bodyLimit = defaultBodyLimit,
}) {
  final byteLength = bytes.length;
  final digest = sha256HexOfBytes(bytes);
  if (byteLength == 0) {
    return BodySummary(
      kind: 'empty',
      sha256: digest,
      byteLength: 0,
      textLength: 0,
      title: '',
      charset: _charsetFromContentType(contentType) ?? 'unknown',
      encodingSuspect: false,
      fields: const {},
      body: '',
      bodyTruncated: false,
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

  final truncated = text.length > bodyLimit;
  // 先截断再脱敏，避免超长令牌被从中间截断后反而躲过规则。
  // HTML 用更严格的 redactHtml：它额外打掉敏感表单字段的取值。
  final rawBody = truncated ? text.substring(0, bodyLimit) : text;
  final body = kind == 'html' ? redactHtml(rawBody) : redactText(rawBody);

  return BodySummary(
    kind: kind,
    sha256: digest,
    byteLength: byteLength,
    textLength: text.length,
    title: redactText(_extractTitle(text)),
    charset:
        _charsetFromContentType(contentType) ??
        _charsetFromMeta(text) ??
        'unknown',
    encodingSuspect: text.contains('\uFFFD'),
    fields: fields,
    body: body,
    bodyTruncated: truncated,
  );
}

/// HTML 里的 `<title>`；找不到或非 HTML 时返回空串。
String _extractTitle(String text) {
  final match = RegExp(
    r'<title[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return '';
  final raw = match.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  return raw.length <= _titleLimit ? raw : raw.substring(0, _titleLimit);
}

String? _charsetFromContentType(String? contentType) {
  if (contentType == null) return null;
  final match = RegExp(
    r'charset\s*=\s*["'
    "'"
    r']?([\w-]+)',
    caseSensitive: false,
  ).firstMatch(contentType);
  return match?.group(1)?.toUpperCase();
}

String? _charsetFromMeta(String text) {
  final head = text.length > 4096 ? text.substring(0, 4096) : text;
  final match = RegExp(
    r'<meta[^>]*charset\s*=\s*["'
    "'"
    r']?([\w-]+)',
    caseSensitive: false,
  ).firstMatch(head);
  return match?.group(1)?.toUpperCase();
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
/// 刻意不记录单元格取值——正文已经在 [BodySummary.body] 里，摘要只负责结构。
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
    // 摘要失败不能影响元数据落盘：正文与哈希照常写入，这里只留原因。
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

/// JSON：键路径、类型、数组长度；正文仍在 [BodySummary.body] 里。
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
