import 'app_version.dart';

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
    this.test = false,
    this.versionCode,
    this.sha256,
    this.downloadUrl,
  });

  /// 远端版本号，例如 `1.1.6-10107`。
  final String version;

  /// 更新内容，纯文本、可多行；没写则为空串。
  final String notes;

  /// 更新详情页；没有则为 null。
  final String? url;

  /// 是否强制更新。
  final bool force;

  /// 是否为测试版（灰度）更新。
  ///
  /// 为 true 时，只有开启了「同时接收测试版」的客户端才会看到这条更新提示；
  /// 其余客户端当作没有更新。正式版（该字段为 false）对所有客户端可见。
  final bool test;

  /// 远端构建号 / Android versionCode；远端没提供时为 null。
  ///
  /// 提供时按它判断「有没有更新」比按版本名更精确（尤其同一版本名下的
  /// 多次构建）；缺失时回退到版本名比较。
  final int? versionCode;

  /// 远端给出的安装包 SHA-256（小写十六进制，64 位）；没有则为 null。
  ///
  /// 下载完成后据此校验安装包完整性；缺失时跳过校验。
  final String? sha256;

  /// 安装包下载地址；提供时直接从这里下载，不再按版本名拼固定地址模板。
  ///
  /// 可含 `{new_version}` 占位符（会被替换成版本号）；不含则原样使用。
  /// 缺失时回退到内置的 CDN 地址模板（按版本名拼接）。
  final String? downloadUrl;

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
      test: raw['test'] == true || raw['beta'] == true,
      versionCode: _readInt(raw['versionCode'] ?? raw['version_code']),
      sha256: _readSha256(raw['sha256'] ?? raw['sha'] ?? raw['hash']),
      downloadUrl: _readNonEmpty(
        raw['downloadUrl'] ??
            raw['download_url'] ??
            raw['apkUrl'] ??
            raw['apk_url'],
      ),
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
    this.minVersion,
    this.maxVersion,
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

  /// 只对**不低于**该版本的客户端展示；null 表示不限（默认）。
  ///
  /// 用于给「下一版才生效」的公告分版本投放，例如只让 1.1.8 及以后的用户看到。
  final String? minVersion;

  /// 只对**不高于**该版本的客户端展示；null 表示不限（默认）。
  ///
  /// 与 [minVersion] 搭配即构成「只对某个版本区间投放」。
  final String? maxVersion;

  /// 这条公告是否适用于 [localVersion] 这个客户端。
  ///
  /// 比较只取版本名部分：本机 `1.1.7-10109` 按 `1.1.7` 参与比较，因此
  /// `maxVersion: "1.1.7"` 能覆盖同一版本下的补丁包（10108 / 10109…），与用户心里
  /// 「我是 1.1.7」的认知一致。公告只按版本名投放，不精确到构建号。
  ///
  /// [localVersion] 为空（拿不到本机版本）时一律返回 true：宁可多展示一条，也不要
  /// 因为读不到版本号而让所有公告对所有人消失。
  bool appliesToVersion(String? localVersion) {
    if (minVersion == null && maxVersion == null) return true;
    final local = _versionName(localVersion);
    if (local == null) return true;
    if (minVersion case final String min when compareAppVersions(local, min) < 0) {
      return false;
    }
    if (maxVersion case final String max when compareAppVersions(local, max) > 0) {
      return false;
    }
    return true;
  }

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
      minVersion: _readVersion(raw['minVersion']),
      maxVersion: _readVersion(raw['maxVersion']),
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

/// 版本边界字段：值必须像版本号才采纳，并去掉前导 `v`；否则当作没写。
///
/// 宁可不过滤、也不要因为一个写错的字段让整条公告对所有人消失。
String? _readVersion(Object? raw) {
  final text = _readNonEmpty(raw);
  if (text == null || !_looksLikeVersion(text)) return null;
  return normalizeAppVersion(text);
}

/// 整数字段（构建号）：数字、或能解析成数字的字符串才采纳，否则当作没写。
int? _readInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

/// SHA-256 字段：规整为小写十六进制；长度不是 64 位就当作没写（避免拿写错的
/// 值去校验，反而把好包判坏）。
String? _readSha256(Object? raw) {
  final text = _readNonEmpty(raw);
  if (text == null) return null;
  final normalized = text.toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');
  return normalized.length == 64 ? normalized : null;
}

/// 从 `1.1.7-10109` / `1.1.7+10109` / `v1.1.7` 里取出 `1.1.7` 这样的版本名部分；
/// 取不到（空串、非版本号）返回 null。
String? _versionName(String? version) {
  if (version == null) return null;
  final match = RegExp(r'^v?(\d+(?:\.\d+)*)').firstMatch(version.trim());
  return match?.group(1);
}
