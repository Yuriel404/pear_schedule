import 'dart:convert';

/// 默认正文字符上限（不是字节）。
///
/// 诊断日志默认关闭，用户是为了排查问题才打开；这种场景下"看得见页面长什么样"
/// 比"省几 KB"重要得多。默认 **0 表示不限制**：响应正文原样整份保留，不再
/// 因为体积被截断，否则页面后半段 / 解析出错的表格段在日志里根本看不到。
///
/// 调用方仍可显式传入正数上限（测试或特殊场景）；0 / 负数都按不限制处理。
const int defaultBodyLimit = 0;

/// 一次 HTTP 响应的正文。
///
/// 只保存响应里本来就有的东西：正文全文、字节数，以及响应自带的 [title]。
///
/// **不脱敏**：日志由用户自己产生、也由用户决定要不要发出去。写盘时就改写内容，
/// 等于交给用户一份对不上真实请求的记录——改过的表单再也复现不出问题。
///
/// **不摘要**：表格形状、表单字段、结构哈希都能从正文里直接读出来。多存一份
/// 既没有新信息，又会在页面改版时把人引到错误的方向。
class ResponseBody {
  const ResponseBody({
    required this.kind,
    required this.byteLength,
    required this.title,
    required this.body,
    required this.bodyTruncated,
  });

  factory ResponseBody.fromJson(Map<String, Object?> json) => ResponseBody(
    kind: json['kind']?.toString() ?? 'text',
    byteLength: (json['byteLength'] as num?)?.toInt() ?? 0,
    title: json['title']?.toString() ?? '',
    body: json['body']?.toString() ?? json['sample']?.toString() ?? '',
    bodyTruncated: json['bodyTruncated'] == true,
  );

  /// 空响应体。
  const ResponseBody.empty()
    : kind = 'empty',
      byteLength = 0,
      title = '',
      body = '',
      bodyTruncated = false;

  /// 更早的日志把正文存在 `responseBody` 键里，内容同样是完整原文，
  /// 因此读回来时照原样接收，不截断也不改写。
  static ResponseBody? fromLegacyText(String body, int byteLength) {
    if (body.isEmpty && byteLength == 0) return null;
    return ResponseBody(
      kind: detectKind(body, null),
      byteLength: byteLength > 0 ? byteLength : body.length,
      title: extractTitle(body),
      body: body,
      bodyTruncated: false,
    );
  }

  /// `html` / `json` / `text` / `empty`。
  final String kind;

  /// 响应正文的字节数。
  final int byteLength;

  /// 响应自带的标题（`<title>` 文本）；没有则为空串。
  final String title;

  /// 原始正文全文。默认不做任何截断或改写。
  final String body;

  /// 正文是否因为超过上限而被截断。
  final bool bodyTruncated;

  bool get isEmpty => kind == 'empty';

  Map<String, Object?> toJson() => {
    'kind': kind,
    'byteLength': byteLength,
    if (title.isNotEmpty) 'title': title,
    if (body.isNotEmpty) 'body': body,
    'bodyTruncated': bodyTruncated,
  };
}

/// 读一次响应正文：按 UTF-8 解码后整页保留，不脱敏、不摘要。
///
/// [contentType] 只用来判断响应类型；真正的判定以内容为准——教务常把 HTML
/// 标成 text/html 却返回空，或者干脆标错类型。
ResponseBody readResponseBody(
  List<int> bytes, {
  String? contentType,
  int bodyLimit = defaultBodyLimit,
}) {
  if (bytes.isEmpty) return const ResponseBody.empty();
  // 解得出中文最好；解不出就用替换字符保留，绝不因为"读不通"而丢掉字节。
  final text = utf8.decode(bytes, allowMalformed: true);
  // bodyLimit <= 0（默认）表示不限制，正文整份保留。
  final truncated = bodyLimit > 0 && text.length > bodyLimit;
  return ResponseBody(
    kind: detectKind(text, contentType),
    byteLength: bytes.length,
    title: extractTitle(text),
    body: truncated ? text.substring(0, bodyLimit) : text,
    bodyTruncated: truncated,
  );
}

/// HTML 里的 `<title>` 文本；找不到或非 HTML 时返回空串。
///
/// 标题是响应自己带着的、用来回答"这是哪个页面"的信息，因此完整保留、不做改写。
String extractTitle(String text) {
  final match = RegExp(
    r'<title[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return '';
  return match.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
}

/// 依据内容与 Content-Type 判断响应类型。
String detectKind(String text, String? contentType) {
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
