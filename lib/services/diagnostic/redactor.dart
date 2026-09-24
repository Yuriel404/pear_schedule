import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 脱敏规则版本号。
///
/// 规则一旦变化必须递增：事件与导出包都会带上它，便于判断某份历史日志是用哪一版
/// 规则处理过的（旧版本可能漏掉过某些字段）。
const int redactorVersion = 1;

/// 整值删除时使用的统一占位符。
const String kRedacted = '<redacted>';

/// 需要整值删除的请求/响应头（按小写比较）。
const Set<String> _secretHeaders = {
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'x-auth-token',
  'x-xsrf-token',
  'x-csrf-token',
  'x-token',
};

/// 会出现在 URL query 或表单体里、必须整值删除的键（按小写比较）。
///
/// 刻意不包含 IDS 的 `service` 参数：它只是回调地址、并非凭证，
/// 脱掉会让登录问题无法定位。
const Set<String> _secretParams = {
  'password',
  'passwd',
  'pwd',
  'yzm',
  'captcha',
  'token',
  'session',
  'sessionid',
  'jsessionid',
  'ticket',
  'tgc',
  'tgt',
  'castgc',
  'signature',
};

/// 敏感键的匹配分支，供多处正则复用。
const String _secretKeys =
    'password|passwd|pwd|yzm|captcha|token|session|'
    'sessionid|jsessionid|ticket|tgc|tgt|castgc|signature';

/// 兜底规则：`敏感键 = 值`，允许键与值各自被引号包着（JSON 形如 `"password":"x"`）。
///
/// 分组：1 键、2 键后引号、3 分隔符、4 值前引号、5 值、6 值后引号；
/// 替换时保留 1/2/3/4/6，只把 5 换成占位符，从而不破坏 JSON / urlencoded 的形状。
final RegExp _inlineSecret = RegExp(
  '($_secretKeys)'
  r'''(["']?)'''
  r'(\s{0,4}[:=]\s{0,4})'
  r'''(["']?)'''
  r'''([^\s&;"']+)'''
  r'''(["']?)''',
  caseSensitive: false,
);

/// 学号：12 位数字。
final RegExp _studentId = RegExp(r'\b\d{12}\b');

/// 导出前自检用：还剩「敏感键 = 长随机值」即视为脱敏有漏网。
///
/// 负向断言排除已经替换过的 `<redacted>`，否则会把正常结果判成泄漏。
final RegExp _credentialLeak = RegExp(
  '($_secretKeys)'
  r'''(["']?)'''
  r'(\s{0,4}[:=]\s{0,4})'
  r'''(["']?)'''
  // 占位符在 URL 里会被百分号编码，两种形态都要排除。
  '(?!${RegExp.escape(kRedacted)}'
  r'|%3Credacted%3E)'
  r'[A-Za-z0-9%+/=_\-\.]{6,}',
  caseSensitive: false,
);

String sha256Hex(String input) => sha256.convert(utf8.encode(input)).toString();

String sha256HexOfBytes(List<int> bytes) => sha256.convert(bytes).toString();

/// 学号：保留前 7 位、隐藏后 5 位，例如 `2023123*****`。
String redactStudentId(String raw) {
  final value = raw.trim();
  if (value.length <= 5) return '*' * value.length;
  return '${value.substring(0, value.length - 5)}${'*' * 5}';
}

/// 姓名：只保留第一位，其余用 `*` 替代。`张三 -> 张*`、`欧阳娜娜 -> 欧***`。
String redactPersonName(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return value;
  final runes = value.runes.toList();
  return '${String.fromCharCode(runes.first)}${'*' * (runes.length - 1)}';
}

/// 单个 Cookie 值：**不保留任何原文**，只留 sha256 指纹。
///
/// 指纹用于回答"两次请求是不是同一个会话"，已经足够；保留前几位则会让令牌片段
/// 长期留在日志里。明确不采用"只隐藏后五位"的做法——那等于把大部分令牌留下。
String redactCookieValue(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return kRedacted;
  return '$kRedacted[sha256:${sha256Hex(trimmed).substring(0, 8)}]';
}

/// `Cookie` / `Set-Cookie` 整行：只脱各条的值，属性原样保留。
///
/// [onlyFirstPair] 用于 `Set-Cookie`：`;` 之后是 `Path` / `Expires` / `HttpOnly`
/// 这类属性，不是凭证，脱掉反而丢失定位信息。
String redactCookieHeader(String raw, {bool onlyFirstPair = false}) {
  if (raw.trim().isEmpty) return raw;
  final parts = raw.split(';');
  return [
    for (var index = 0; index < parts.length; index++)
      if (onlyFirstPair && index > 0)
        parts[index]
      else
        _redactCookiePair(parts[index]),
  ].join(';');
}

String _redactCookiePair(String part) {
  final index = part.indexOf('=');
  if (index <= 0) return part;
  final name = part.substring(0, index);
  final value = part.substring(index + 1);
  if (value.trim().isEmpty) return part;
  return '$name=${redactCookieValue(value)}';
}

/// 请求/响应头整体脱敏。
Map<String, String> redactHeaders(Map<String, String> headers) => {
  for (final entry in headers.entries)
    entry.key: redactHeaderValue(entry.key, entry.value),
};

String redactHeaderValue(String name, String value) {
  final key = name.toLowerCase();
  if (key == 'set-cookie') {
    return redactCookieHeader(value, onlyFirstPair: true);
  }
  if (key == 'cookie') return redactCookieHeader(value);
  if (_secretHeaders.contains(key)) return kRedacted;
  // 这几类头里可能夹着带参 URL，需要按 URL 规则再走一遍。
  if (key == 'referer' || key == 'origin' || key == 'location') {
    return redactUrl(value);
  }
  return redactText(value);
}

/// URL：逐键脱敏 query，其余原样保留。
String redactUrl(String raw) {
  final uri = Uri.tryParse(raw);
  if (uri == null || !uri.hasQuery) return redactText(raw);
  var changed = false;
  final query = <String, String>{};
  uri.queryParameters.forEach((key, value) {
    if (_secretParams.contains(key.toLowerCase())) {
      query[key] = kRedacted;
      changed = true;
    } else {
      query[key] = value;
    }
  });
  if (!changed) return raw;
  return uri.replace(queryParameters: query).toString();
}

/// urlencoded 表单体：按 `&`、`=` 切分，只脱敏感键的值。
String redactFormBody(String body) {
  if (body.isEmpty) return body;
  return body
      .split('&')
      .map((pair) {
        final index = pair.indexOf('=');
        if (index <= 0) return pair;
        final key = pair.substring(0, index);
        if (!_secretParams.contains(key.toLowerCase())) return pair;
        return '$key=$kRedacted';
      })
      .join('&');
}

/// 文本兜底：先打掉 `敏感键=值`，再把学号打码。
String redactText(String raw) {
  if (raw.isEmpty) return raw;
  final masked = raw.replaceAllMapped(
    _inlineSecret,
    (match) =>
        '${match[1] ?? ''}${match[2] ?? ''}${match[3] ?? ''}'
        '${match[4] ?? ''}$kRedacted${match[6] ?? ''}',
  );
  return masked.replaceAllMapped(
    _studentId,
    (match) => redactStudentId(match[0]!),
  );
}

/// 导出前的二次自检：命中即说明仍有凭证样式内容，应拒绝导出并记 ERROR。
bool hasCredentialLeak(String text) => _credentialLeak.hasMatch(text);

/// HTML 专用：在通用规则之上，再打掉**敏感表单字段的取值**。
///
/// `<input name="password" value="明文">` 里那个值的键名是 `value`，通用规则
/// 按"敏感键名"匹配，抓不到它；但这类字段的取值恰恰经常带凭据。属性顺序可能
/// 反过来，所以实现是"先取出整个 <input> 标签、看它的 name，再决定脱不脱 value"。
///
/// 非敏感字段的取值必须保留——排查"页面是不是改版"时，正需要看隐藏字段、下拉框
/// 的取值。
String redactHtml(String html) {
  if (html.isEmpty) return html;
  return redactHtmlFormValues(redactText(html));
}

final RegExp _inputTag = RegExp(r'<input\b[^>]*>', caseSensitive: false);
final RegExp _nameAttribute = RegExp(
  r'''\bname\s*=\s*["']?([\w\-\[\]]+)''',
  caseSensitive: false,
);
final RegExp _valueAttribute = RegExp(
  r'''(\bvalue\s*=\s*)(["']?)([^"'>]*)(\2)''',
  caseSensitive: false,
);

/// 只脱「敏感 name 的 input」的 value，其余原样保留。
String redactHtmlFormValues(String html) {
  if (html.isEmpty) return html;
  return html.replaceAllMapped(_inputTag, (tagMatch) {
    final tag = tagMatch[0]!;
    final name = _nameAttribute.firstMatch(tag)?.group(1)?.toLowerCase();
    if (name == null || !_secretParams.contains(name)) return tag;
    return tag.replaceAllMapped(
      _valueAttribute,
      (valueMatch) =>
          '${valueMatch[1]}${valueMatch[2]}$kRedacted${valueMatch[2]}',
    );
  });
}
