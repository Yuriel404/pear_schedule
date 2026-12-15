import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'diagnostic_http_client.dart';
import 'remote_endpoints.dart';

/// 远端版本指针（`package_info.json`）里我们关心的字段。
class RemoteVersionInfo {
  const RemoteVersionInfo({
    required this.version,
    this.versionCode,
    this.sha256,
    this.downloadUrl,
  });

  /// 版本名，例如 `1.1.8`。
  final String version;

  /// 构建号 / Android versionCode；远端没提供时为 null。
  final int? versionCode;

  /// 安装包 SHA-256（小写十六进制）；远端没提供时为 null。
  final String? sha256;

  /// 远端指定的安装包下载地址；没有则为 null（回退内置模板拼接）。
  final String? downloadUrl;
}

class AppMetadataService {
  /// 远端版本指针；与 [RemoteContentService.updateUri] 指向同一份文件。
  static final Uri _packageInfoUri = Uri.parse(RemoteEndpoints.packageInfoUrl);

  Future<String> localVersion() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}-${info.buildNumber}';
  }

  /// 本机构建号（Android versionCode）；拿不到时返回 null。
  Future<int?> localBuildNumber() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return int.tryParse(info.buildNumber.trim());
    } catch (_) {
      return null;
    }
  }

  /// 读取远端版本指针（版本名 + 可选 versionCode）。
  Future<RemoteVersionInfo> remoteInfo() async {
    final client = DiagnosticHttpClient(label: '版本信息');
    final http.Response response;
    try {
      response = await client
          .get(_packageInfoUri)
          .timeout(const Duration(seconds: 20));
    } finally {
      client.close();
    }
    if (response.statusCode != 200) {
      throw Exception('版本信息获取失败 (${response.statusCode})');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final version = data['version']?.toString().trim() ?? '';
    if (version.isEmpty) throw Exception('远程版本信息缺少 version 字段');
    return RemoteVersionInfo(
      version: version,
      versionCode: _asInt(data['versionCode'] ?? data['version_code']),
      sha256: _asSha256(data['sha256'] ?? data['sha'] ?? data['hash']),
      downloadUrl: _asUrl(
        data['downloadUrl'] ??
            data['download_url'] ??
            data['apkUrl'] ??
            data['apk_url'],
      ),
    );
  }

  Future<String> remoteVersion() async => (await remoteInfo()).version;

  static int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  /// SHA-256 字段：规整为小写十六进制；长度不是 64 位就当作没写。
  static String? _asSha256(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');
    return normalized.length == 64 ? normalized : null;
  }

  /// URL 字段：字符串、去空白后非空才采纳。
  static String? _asUrl(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
