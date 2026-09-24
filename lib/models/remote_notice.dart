/// 远端更新信息：版本号 + 更新内容。
///
/// 解析一律走 [tryParse]，**任何字段异常都返回 null**，不抛异常。远端 JSON 的
/// 格式不由本应用控制，字段改名、类型写错、返回半截内容都是常态；"解析不出来"
/// 在这里等价于"没有更新"，交给调用方静默跳过即可。
class RemoteUpdate {
  const RemoteUpdate({
    required this.version,
    required this.notes,
    this.url,
    this.force = false,
  });

  /// 远端版本号，例如 `1.1.6-10107`。
  final String version;

  /// 更新内容，纯文本、可多行；没写则为空串。
  final String notes;

  /// 更新详情页；没有则为 null。
  final String? url;

  /// 是否强制更新。
  final bool force;

  /// 解析一条更新信息；不是对象、缺 `version`、或版本号不像版本号时返回 null。
  static RemoteUpdate? tryParse(Object? raw) {
    if (raw is! Map) return null;
    // 用宽松读取 + 版本号形状校验：写错成数字的 `"version": 1.1` 也能接受，
    // 但 `""`、`"最新版"`、`false` 这类仍然会被挡掉。
    final version = _readText(raw['version']);
    if (version == null || !_looksLikeVersion(version)) return null;
    return RemoteUpdate(
      version: version,
      // 更新内容的键名先按 `notes`，再兼容 `changelog` / `content`。
      notes:
          _readText(raw['notes']) ??
          _readText(raw['changelog']) ??
          _readText(raw['content']) ??
          '',
      url: _readNonEmpty(raw['url']),
      force: raw['force'] == true || raw['mandatory'] == true,
    );
  }
}

/// 一条公告。
class RemoteNotice {
  const RemoteNotice({
    required this.id,
    required this.title,
    required this.body,
    this.url,
    this.warning = false,
  });

  /// 稳定标识，用于"这条看过了"的去重。缺 `id` 时退化为标题。
  final String id;

  /// 公告标题。
  final String title;

  /// 公告正文，纯文本、可多行；没写则为空串。
  final String body;

  /// 「查看详情」链接；没有则为 null。
  final String? url;

  /// 是否为需要强调的公告（例如停服维护）。
  final bool warning;

  /// 解析一条公告；缺标题这类核心字段时返回 null。
  static RemoteNotice? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final title = _readNonEmpty(raw['title']);
    if (title == null) return null;
    return RemoteNotice(
      // 没有 id 时用标题兜底，保证去重仍然有效。
      id: _readNonEmpty(raw['id']) ?? title,
      title: title,
      body: _readText(raw['body']) ?? _readText(raw['content']) ?? '',
      url: _readNonEmpty(raw['url']),
      warning: raw['level'] == 'warning' || raw['level'] == 'warn',
    );
  }

  /// 解析公告列表。
  ///
  /// 接受 `{"items": [...]}`、`{"notices": [...]}`、`{"data": [...]}`，
  /// 也接受裸数组；单个条目解析失败只跳过它，不影响其余条目。
  static List<RemoteNotice> tryParseList(Object? raw) {
    final Object? source = raw is Map
        ? raw['items'] ?? raw['notices'] ?? raw['data']
        : raw;
    if (source is! List) return const [];
    return [for (final item in source) ?tryParse(item)];
  }
}

/// 版本号长相：可选的 `v` + 数字段，允许 `-` / `+` 后缀（如 `1.1.6-10107`）。
final RegExp _versionPattern = RegExp(
  r'^v?\d+(\.\d+)*([-+][0-9A-Za-z.\-]+)?$',
  caseSensitive: false,
);

bool _looksLikeVersion(String value) => _versionPattern.hasMatch(value.trim());

/// 非空字符串；其他类型或空串返回 null。
String? _readNonEmpty(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// 文本：字符串取原值（保留首尾空白以外的原样），数字转字符串；其余返回 null。
String? _readText(Object? raw) {
  if (raw is String) return raw.trim();
  if (raw is num || raw is bool) return raw.toString();
  return null;
}
