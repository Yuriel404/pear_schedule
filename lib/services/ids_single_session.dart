import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// IDS「单处登录提示」页上的「踢出以上会话并继续登录」表单。
///
/// CAS 在账号已有活跃会话时不会直接 302，而是返回一个 200 的 HTML 页面，
/// 要求客户端提交 `_eventId=continue` 才继续登录。这个页面不能当成登录失败，
/// 否则用户输入正确密码也会看到「请检查账号、密码或验证码」。
class IdsSingleSessionForm {
  const IdsSingleSessionForm({
    required this.action,
    required this.fields,
    this.description,
    this.sessions = const [],
  });

  /// 表单的 action；空串表示提交到当前 URL（IDS 实际返回的页面就是空 action）。
  final String action;

  /// 表单里的全部具名 input（含 `execution` / `_eventId`）。
  final Map<String, String> fields;

  /// 页面上的提示正文（「当前存在其他用户使用同一账号登录……」）。
  final String? description;

  /// 页面表格里列出的活跃会话（IP / 浏览器 / 登录时间 / 认证类型）。
  final List<IdsSingleSessionEntry> sessions;
}

/// 「单处登录提示」页表格里的一行活跃会话。
class IdsSingleSessionEntry {
  const IdsSingleSessionEntry({
    required this.ip,
    required this.browser,
    required this.loginTime,
    required this.authType,
  });

  final String ip;
  final String browser;
  final String loginTime;
  final String authType;
}

/// 从 IDS 返回的 HTML 里解析「单处登录提示」的继续登录表单。
///
/// 只在页面里确实存在 `_eventId=continue` 的表单时返回结果；普通登录页、
/// 验证码错误页、IP 冻结页都返回 null。
IdsSingleSessionForm? parseIdsSingleSessionForm(String html) {
  if (html.trim().isEmpty) return null;
  final document = html_parser.parse(html);
  for (final form in document.querySelectorAll('form')) {
    if (_inputValue(form, '_eventId') != 'continue') continue;
    final fields = <String, String>{};
    for (final input in form.querySelectorAll('input')) {
      final name = input.attributes['name'];
      if (name == null || name.isEmpty) continue;
      fields[name] = input.attributes['value'] ?? '';
    }
    // 防止页面上的其它字段把继续登录事件覆盖成 submit/cancel。
    fields['_eventId'] = 'continue';
    return IdsSingleSessionForm(
      action: (form.attributes['action'] ?? '').trim(),
      fields: fields,
      description: document.querySelector('.tip-desc1')?.text.trim(),
      sessions: _parseSessions(document),
    );
  }
  return null;
}

List<IdsSingleSessionEntry> _parseSessions(dom.Document document) {
  dom.Element? table;
  for (final candidate in document.querySelectorAll('table')) {
    if (candidate.classes.contains('kick_table') ||
        candidate.text.contains('IP地址')) {
      table = candidate;
      break;
    }
  }
  if (table == null) return const [];

  final sessions = <IdsSingleSessionEntry>[];
  for (final row in table.querySelectorAll('tr')) {
    final cells = row.querySelectorAll('td');
    if (cells.length < 4) continue;
    String text(int index) => cells[index].text.trim();
    final title = cells[1].attributes['title']?.trim();
    final entry = IdsSingleSessionEntry(
      ip: text(0),
      browser: title == null || title.isEmpty ? text(1) : title,
      loginTime: text(2),
      authType: text(3),
    );
    if (entry.ip.isEmpty && entry.browser.isEmpty && entry.loginTime.isEmpty) {
      continue;
    }
    sessions.add(entry);
  }
  return sessions;
}

/// 表格第一列是否看起来是 IP 地址（IPv4 / IPv6）。
///
/// 页面改版时这一列可能换成别的内容：只有像 IP 的文本才会被送去查属地，
/// 也才会被脱敏展示，避免把任意文本当成地址显示给用户。
bool isIpAddressLike(String value) {
  final text = value.trim();
  if (RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$').hasMatch(text)) return true;
  return text.contains(':') &&
      text.length >= 3 &&
      RegExp(r'^[0-9A-Fa-f:]+$').hasMatch(text);
}

/// 脱敏 IP：IPv4 / IPv6 都只保留前两段，后段用 `*` 代替。
///
/// 保留网段是为了让用户大致分辨会话来源，同时不暴露完整的转发服务器地址；
/// 非 IP 文本返回空串，界面退回「IP 属地未知」。
String maskIpAddress(String value) {
  final text = value.trim();
  if (!isIpAddressLike(text)) return '';
  final isIpv4 = text.contains('.');
  final separator = isIpv4 ? '.' : ':';
  final parts = text.split(separator);
  if (parts.length < (isIpv4 ? 4 : 2)) return '';
  return '${parts[0]}$separator${parts[1]}$separator*$separator*';
}

/// 页面是否是「单处登录提示」页。
///
/// 比 [parseIdsSingleSessionForm] 宽松：即使学校调整了表单结构、找不到
/// `_eventId=continue`，只要页面标题/正文还在，也应当给出明确提示，
/// 而不是退化成「账号密码错误」。
bool isIdsSingleSessionPage(String html) =>
    html.contains('单处登录提示') || parseIdsSingleSessionForm(html) != null;

/// 登录时遇到 CAS「单处登录提示」，需要用户决定是否踢出其他会话。
///
/// 抛这个异常而不是直接提交 continue，是为了避免静默注销用户在其他设备上的
/// 会话；上层据此展示「关闭单处登录 / 继续登录」两个选项。
class IdsSingleSessionRequiredException implements Exception {
  const IdsSingleSessionRequiredException(this.form);

  /// 可提交的 continue 表单；null 表示页面结构变化，当前无法自动继续。
  final IdsSingleSessionForm? form;

  /// toString 直接面向用户：这个异常会经 catch-all 进入 `_lastError`
  /// （如验证码状态查询、静默重登日志），不能把类名暴露给学生。
  @override
  String toString() => '账号已在其他设备登录，请先处理单处登录提示';
}

String? _inputValue(dom.Element form, String name) {
  for (final input in form.querySelectorAll('input')) {
    if (input.attributes['name'] == name) {
      return input.attributes['value'] ?? '';
    }
  }
  return null;
}
