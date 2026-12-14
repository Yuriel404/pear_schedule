import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'managed_http_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'credential_obfuscation.dart';

/// WebDAV 连接参数。
///
/// [directoryUrl] 是备份文件存放的**目录**（不是单个文件）：上传时把文件名
/// 拼在它后面，列表时对这个目录发 PROPFIND。结尾斜杠统一由服务层补齐，
/// 用户从各家网盘抄来的地址有没有斜杠都能用。
class WebDavConfig {
  const WebDavConfig({
    required this.directoryUrl,
    required this.username,
    required this.password,
  });

  final String directoryUrl;
  final String username;
  final String password;

  bool get isConfigured =>
      directoryUrl.trim().isNotEmpty && username.trim().isNotEmpty;

  /// 统一成「协议://主机/路径/」的形式。
  String get normalizedUrl {
    final trimmed = directoryUrl.trim();
    return trimmed.endsWith('/') ? trimmed : '$trimmed/';
  }

  /// 主机部分，用来把 PROPFIND 返回的相对 href 拼成可下载的地址。
  String get origin {
    final uri = Uri.tryParse(normalizedUrl);
    if (uri == null) return '';
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  Map<String, String> get authHeaders {
    final raw = '${username.trim()}:$password';
    return {'Authorization': 'Basic ${base64Encode(utf8.encode(raw))}'};
  }
}

/// 服务器上的一份备份文件。
class WebDavBackupEntry {
  const WebDavBackupEntry({
    required this.url,
    required this.name,
    required this.size,
    this.modified,
  });

  /// 可直接 GET 的完整地址。
  final String url;
  final String name;
  final int size;
  final DateTime? modified;

  String get sizeLabel {
    if (size <= 0) return '';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

/// WebDAV 备份服务。
///
/// 走标准 WebDAV（坚果云、Nextcloud、群晖、alist 等都兼容），只用三个动作：
/// PROPFIND 列目录、PUT 上传、GET 下载。不引入 dav 客户端库——为了这三个
/// 请求拖一个依赖进来，收益不如自己写清楚一点。
class WebDavBackupService {
  WebDavBackupService({http.Client? client})
    : _client =
          client ?? managedHttpClient(lane: 'transfer', label: 'WebDAV 备份');

  final http.Client _client;

  static const String _urlKey = 'webdav_backup_directory';
  static const String _userKey = 'webdav_backup_username';
  static const String _passwordKey = 'webdav_backup_password';

  /// 列目录用的请求体：只取文件名、大小、修改时间，字段越少越好。
  static const String _propfindBody = '''<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:">
  <d:prop>
    <d:displayname/>
    <d:getcontentlength/>
    <d:getlastmodified/>
  </d:prop>
</d:propfind>''';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<WebDavConfig?> loadConfig() async {
    final prefs = await _prefs;
    final url = prefs.getString(_urlKey) ?? '';
    if (url.trim().isEmpty) return null;
    return WebDavConfig(
      directoryUrl: url,
      username: prefs.getString(_userKey) ?? '',
      password: deobfuscateCredential(prefs.getString(_passwordKey)) ?? '',
    );
  }

  Future<void> saveConfig(WebDavConfig config) async {
    final prefs = await _prefs;
    await prefs.setString(_urlKey, config.directoryUrl.trim());
    await prefs.setString(_userKey, config.username.trim());
    await prefs.setString(_passwordKey, obfuscateCredential(config.password));
  }

  Future<void> clearConfig() async {
    final prefs = await _prefs;
    await prefs.remove(_urlKey);
    await prefs.remove(_userKey);
    await prefs.remove(_passwordKey);
  }

  /// 只验证「地址能访问、认证能过」，不做写入。
  ///
  /// 用 PROPFIND 而不是 HEAD：不少 WebDAV 服务对目录的 HEAD 会返回 405，
  /// 而 PROPFIND 是所有实现都必须支持的。
  Future<void> testConnection(WebDavConfig config) async {
    await listBackups(config);
  }

  /// 列出目录下的备份文件（按修改时间倒序）。
  Future<List<WebDavBackupEntry>> listBackups(WebDavConfig config) async {
    final response = await _send(
      'PROPFIND',
      config.normalizedUrl,
      config,
      headers: {'Depth': '1', 'Content-Type': 'application/xml; charset=utf-8'},
      body: _propfindBody,
    );
    if (response.statusCode == 401) {
      throw Exception('账号或密码不对（服务器返回 401）');
    }
    if (response.statusCode == 404) {
      throw Exception('目录不存在，请先在网盘里建好这个文件夹');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('列目录失败：HTTP ${response.statusCode}');
    }
    final entries = _parseEntries(
      utf8.decode(response.bodyBytes, allowMalformed: true),
      config,
    );
    entries.sort((left, right) {
      final a = left.modified;
      final b = right.modified;
      if (a == null && b == null) return left.name.compareTo(right.name);
      if (a == null) return 1;
      if (b == null) return -1;
      return b.compareTo(a);
    });
    return entries;
  }

  Future<void> upload(
    WebDavConfig config,
    String fileName,
    Uint8List bytes,
  ) async {
    final target = '${config.normalizedUrl}${Uri.encodeComponent(fileName)}';
    final response = await _send(
      'PUT',
      target,
      config,
      headers: {'Content-Type': 'application/octet-stream'},
      bodyBytes: bytes,
    );
    if (response.statusCode == 401) {
      throw Exception('账号或密码不对（服务器返回 401）');
    }
    if (response.statusCode == 507) {
      throw Exception('网盘空间不足');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('上传失败：HTTP ${response.statusCode}');
    }
  }

  Future<Uint8List> download(
    WebDavConfig config,
    WebDavBackupEntry entry,
  ) async {
    final response = await _send('GET', entry.url, config);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('下载失败：HTTP ${response.statusCode}');
    }
    return response.bodyBytes;
  }

  Future<void> delete(WebDavConfig config, WebDavBackupEntry entry) async {
    final response = await _send('DELETE', entry.url, config);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('删除失败：HTTP ${response.statusCode}');
    }
  }

  /// `http` 包没有公开的任意方法入口，PROPFIND 只能走 `Request` 自己拼。
  Future<http.Response> _send(
    String method,
    String url,
    WebDavConfig config, {
    Map<String, String> headers = const {},
    String? body,
    Uint8List? bodyBytes,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw Exception('服务器地址不合法');
    }
    final request = http.StreamedRequest(method, uri)
      ..followRedirects = true
      ..headers.addAll(config.authHeaders)
      ..headers.addAll(headers);
    if (bodyBytes != null) {
      request.contentLength = bodyBytes.length;
      request.sink.add(bodyBytes);
    } else if (body != null) {
      final encoded = utf8.encode(body);
      request.contentLength = encoded.length;
      request.sink.add(encoded);
    }
    unawaited(request.sink.close());
    final streamed = await _client
        .send(request)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: () => throw Exception('连接超时，请检查地址和网络'),
        );
    return http.Response.fromStream(streamed).timeout(
      const Duration(seconds: 30),
      onTimeout: () => throw Exception('读取服务器响应超时'),
    );
  }

  /// 解析 PROPFIND 的 XML。
  ///
  /// 手写而不用 XML 库：这里只要 href、大小、时间三个字段，各家服务的前缀
  /// （`d:` / `D:` / 无前缀）又各不相同，用宽松正则反而比补一个依赖更稳。
  List<WebDavBackupEntry> _parseEntries(String xml, WebDavConfig config) {
    final result = <WebDavBackupEntry>[];
    final blocks = RegExp(
      r'<(?:[A-Za-z0-9]+:)?response\b[^>]*>([\s\S]*?)</(?:[A-Za-z0-9]+:)?response>',
      caseSensitive: false,
    ).allMatches(xml);
    for (final block in blocks) {
      final body = block.group(1) ?? '';
      final href = _tagValue(body, 'href');
      if (href == null || href.isEmpty) continue;
      final decoded = _decodeHref(href);
      // 目录项以 / 结尾，跳过；根目录自身也以 / 结尾，一并跳过。
      if (decoded.endsWith('/')) continue;
      final name = decoded.split('/').where((part) => part.isNotEmpty).last;
      if (!name.toLowerCase().endsWith('.likecheng')) continue;
      final size = int.tryParse(_tagValue(body, 'getcontentlength') ?? '') ?? 0;
      final modified = parseWebDavDate(
        _tagValue(body, 'getlastmodified') ?? '',
      );
      result.add(
        WebDavBackupEntry(
          url: _absoluteUrl(href, config),
          name: name,
          size: size,
          modified: modified,
        ),
      );
    }
    return result;
  }

  String? _tagValue(String xml, String tag) {
    final match = RegExp(
      '<(?:[A-Za-z0-9]+:)?$tag\\b[^>]*>([\\s\\S]*?)</(?:[A-Za-z0-9]+:)?$tag>',
      caseSensitive: false,
    ).firstMatch(xml);
    return match?.group(1)?.trim();
  }

  /// href 里的百分号编码只解文件名部分，路径分隔符要保留下来给 Uri 用。
  String _decodeHref(String href) {
    try {
      return Uri.decodeFull(href);
    } catch (_) {
      return href;
    }
  }

  String _absoluteUrl(String href, WebDavConfig config) {
    final base = Uri.tryParse(config.normalizedUrl);
    if (base == null) return href;
    return base.resolve(href).toString();
  }
}

/// 解析 WebDAV 返回的 `getlastmodified`。
///
/// 标准 WebDAV 服务（坚果云、Nextcloud、群晖、Apache mod_dav）按 HTTP 规范返回
/// RFC1123（`Mon, 16 Nov 2026 02:00:00 GMT`），而 `DateTime.parse` 只认 ISO 8601，
/// 对这种格式一律返回 null——列表因此会退化成按文件名排序，看起来「能用」，
/// 实际按时间倒序的逻辑从未生效。
///
/// 这里先试 ISO（本项目的本地测试服务就返回这种），再按 HTTP 规范补上
/// RFC1123 / RFC850 / asctime 三种历史格式。返回值一律是 UTC，展示时自行
/// `toLocal()`；解析不出来返回 null，调用方按「无时间」处理即可。
DateTime? parseWebDavDate(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  final iso = DateTime.tryParse(text);
  if (iso != null) return iso;

  // RFC1123：Mon, 16 Nov 2026 02:00:00 GMT
  // 星期与时区都按可选处理，兼容只写 `16 Nov 2026 02:00:00` 的服务端。
  final rfc1123 = RegExp(
    r'^(?:[A-Za-z]{3,9},?\s+)?(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4})\s+'
    r'(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([A-Za-z]{1,5}|[+-]\d{2}:?\d{2})?$',
  ).firstMatch(text);
  if (rfc1123 != null) {
    return _httpDateTime(
      year: int.parse(rfc1123.group(3)!),
      month: _monthNumber(rfc1123.group(2)!),
      day: int.parse(rfc1123.group(1)!),
      hour: int.parse(rfc1123.group(4)!),
      minute: int.parse(rfc1123.group(5)!),
      second: int.tryParse(rfc1123.group(6) ?? '') ?? 0,
      zone: rfc1123.group(7) ?? '',
    );
  }

  // RFC850（旧服务器偶尔还在用）：Sunday, 06-Nov-94 08:49:37 GMT
  final rfc850 = RegExp(
    r'^[A-Za-z]{3,9},\s+(\d{1,2})-([A-Za-z]{3,9})-(\d{2,4})\s+'
    r'(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([A-Za-z]{1,5}|[+-]\d{2}:?\d{2})?$',
  ).firstMatch(text);
  if (rfc850 != null) {
    final rawYear = int.parse(rfc850.group(3)!);
    return _httpDateTime(
      // HTTP 规范：两位年份落在 0–69 视为 20xx，70–99 视为 19xx。
      year: rfc850.group(3)!.length == 2
          ? (rawYear < 70 ? 2000 + rawYear : 1900 + rawYear)
          : rawYear,
      month: _monthNumber(rfc850.group(2)!),
      day: int.parse(rfc850.group(1)!),
      hour: int.parse(rfc850.group(4)!),
      minute: int.parse(rfc850.group(5)!),
      second: int.tryParse(rfc850.group(6) ?? '') ?? 0,
      zone: rfc850.group(7) ?? '',
    );
  }

  // asctime：Sun Nov  6 08:49:37 1994（日期后只有一位时前面是双空格）
  final asctime = RegExp(
    r'^[A-Za-z]{3,9}\s+([A-Za-z]{3,9})\s+(\d{1,2})\s+'
    r'(\d{1,2}):(\d{2}):(\d{2})\s+(\d{4})$',
  ).firstMatch(text);
  if (asctime != null) {
    return _httpDateTime(
      year: int.parse(asctime.group(6)!),
      month: _monthNumber(asctime.group(1)!),
      day: int.parse(asctime.group(2)!),
      hour: int.parse(asctime.group(3)!),
      minute: int.parse(asctime.group(4)!),
      second: int.parse(asctime.group(5)!),
      zone: '',
    );
  }

  return null;
}

/// 组装 UTC 时间并套用偏移；月日越界时返回 null（不做顺延，免得脏数据变成有效时间）。
DateTime? _httpDateTime({
  required int year,
  required int month,
  required int day,
  required int hour,
  required int minute,
  required int second,
  required String zone,
}) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour > 23 || minute > 59 || second > 60) return null;
  final base = DateTime.utc(year, month, day, hour, minute, second);
  // DateTime 会把 2 月 30 日之类顺延到下个月，这里复查一次。
  if (base.day != day || base.hour != hour) return null;
  return base.subtract(_zoneOffset(zone));
}

/// 把 `GMT` / `UTC` / `Z` / `+0800` / `+08:00` 换算成偏移量。
Duration _zoneOffset(String zone) {
  final text = zone.trim().toUpperCase();
  if (text.isEmpty || text == 'GMT' || text == 'UTC' || text == 'Z') {
    return Duration.zero;
  }
  final match = RegExp(r'^([+-])(\d{2}):?(\d{2})$').firstMatch(text);
  if (match == null) return Duration.zero;
  final sign = match.group(1) == '-' ? -1 : 1;
  return Duration(
    hours: sign * int.parse(match.group(2)!),
    minutes: sign * int.parse(match.group(3)!),
  );
}

/// 英文月份缩写转数字；认不出来返回 0，交给 [_httpDateTime] 判为非法。
int _monthNumber(String name) {
  const months = <String, int>{
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final key = name.trim().toLowerCase();
  if (key.length < 3) return 0;
  return months[key.substring(0, 3)] ?? 0;
}
