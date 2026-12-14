import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'managed_http_client.dart';
import 'package:path_provider/path_provider.dart';

import 'app_user_agent.dart';
import 'image_cache_key.dart';

/// 服务端未提供 ETag / Last-Modified 时的兜底有效期。
///
/// 正常情况下不会走到这里：只要响应头带校验信息，每次加载都会主动校验。
const defaultImageCacheMaxAge = Duration(days: 7);

/// 两次校验之间的最小间隔。
///
/// 刚校验完又立刻重新加载（例如在页面间来回切换）时跳过网络，避免重复请求；
/// 超过这个间隔再打开页面就会重新校验一次。
const defaultRevalidateAfter = Duration(seconds: 30);

/// 单次校验请求的超时上限。超时按校验失败处理，退回磁盘缓存。
const _validationTimeout = Duration(seconds: 5);

const _cacheDirectoryName = 'image_cache';

/// 读取远程图片字节。
///
/// 命中磁盘缓存后仍会主动向服务端确认内容是否已更新：
///
/// - 服务端返回 304：复用磁盘内容，流量约 0 字节；
/// - 服务端返回 200：替换本地缓存与校验信息；
/// - 请求失败或超时：退回磁盘缓存，保证离线可看。
///
/// 只有当服务端既不返回 ETag 也不返回 Last-Modified 时，才退化为按
/// [maxAge] 判断的粗粒度缓存。
Future<Uint8List> loadCachedImageBytes(
  String url, {
  Duration maxAge = defaultImageCacheMaxAge,
  Duration revalidateAfter = defaultRevalidateAfter,
  bool forceRefresh = false,
  http.Client? client,
  Directory? cacheDirectory,
}) async {
  final directory = cacheDirectory ?? await _resolveCacheDirectory();
  final fileName = imageCacheFileName(url);
  final file = File('${directory.path}${Platform.pathSeparator}$fileName');
  final metaFile = File(
    '${directory.path}${Platform.pathSeparator}${imageCacheMetaFileName(url)}',
  );

  final cached = await _readIfExists(file);
  final meta = await _readMeta(metaFile);

  final ownsClient = client == null;
  final httpClient =
      client ?? managedHttpClient(lane: 'content', label: '图片缓存');
  try {
    if (!forceRefresh && cached != null) {
      if (_validatedWithin(meta, revalidateAfter)) {
        debugPrint('[image-cache] 命中磁盘缓存 $fileName');
        return cached;
      }

      if (meta != null && meta.supportsRevalidation) {
        return await _revalidateWithServer(
          httpClient,
          url: url,
          fileName: fileName,
          file: file,
          metaFile: metaFile,
          cached: cached,
          meta: meta,
        );
      }

      if (!await _isExpired(meta, file, maxAge)) {
        debugPrint('[image-cache] 命中磁盘缓存（服务端无校验信息）$fileName');
        return cached;
      }
    }

    return await _download(
      httpClient,
      url: url,
      fileName: fileName,
      file: file,
      metaFile: metaFile,
      directory: directory,
      fallback: cached,
    );
  } finally {
    if (ownsClient) {
      httpClient.close();
    }
  }
}

/// 带校验信息的条件请求：确认服务端内容是否变化。
Future<Uint8List> _revalidateWithServer(
  http.Client client, {
  required String url,
  required String fileName,
  required File file,
  required File metaFile,
  required Uint8List cached,
  required _CacheMeta meta,
}) async {
  try {
    final response = await client
        .get(
          Uri.parse(url),
          headers: {
            ...meta.conditionalHeaders,
            'User-Agent': AppUserAgent.client,
          },
        )
        .timeout(_validationTimeout);

    if (response.statusCode == HttpStatus.notModified) {
      debugPrint('[image-cache] 服务端 304，复用缓存 $fileName');
      await _writeMeta(metaFile, meta.revalidatedAt(DateTime.now()));
      return cached;
    }

    if (response.statusCode == HttpStatus.ok) {
      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        throw HttpException('图片下载内容为空：$url');
      }
      debugPrint('[image-cache] 检测到内容更新，重新下载 $fileName ${bytes.length} 字节');
      await _store(
        file,
        metaFile,
        bytes,
        _CacheMeta.fromResponse(response, DateTime.now()),
      );
      return bytes;
    }

    throw HttpException('图片校验失败 (${response.statusCode})：$url');
  } catch (error) {
    // 网络异常、超时、状态码异常都退回已有缓存，避免界面拿不到内容。
    debugPrint('[image-cache] 校验失败，复用磁盘缓存 $fileName：$error');
    return cached;
  }
}

Future<Uint8List> _download(
  http.Client client, {
  required String url,
  required String fileName,
  required File file,
  required File metaFile,
  required Directory directory,
  required Uint8List? fallback,
}) async {
  try {
    final response = await client.get(
      Uri.parse(url),
      headers: {'User-Agent': AppUserAgent.client},
    );
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('图片下载失败 (${response.statusCode})：$url');
    }
    final bytes = response.bodyBytes;
    if (bytes.isEmpty) {
      throw HttpException('图片下载内容为空：$url');
    }
    debugPrint('[image-cache] 下载 $fileName ${bytes.length} 字节');
    await directory.create(recursive: true);
    await _store(
      file,
      metaFile,
      bytes,
      _CacheMeta.fromResponse(response, DateTime.now()),
    );
    return bytes;
  } catch (error) {
    if (fallback != null) {
      debugPrint('[image-cache] 下载失败，退回磁盘缓存 $fileName：$error');
      return fallback;
    }
    rethrow;
  }
}

Future<void> _store(
  File file,
  File metaFile,
  Uint8List bytes,
  _CacheMeta meta,
) async {
  await file.writeAsBytes(bytes, flush: true);
  await _writeMeta(metaFile, meta);
}

/// 图片缓存目录当前的占用字节数；目录不存在或读取失败时返回 0。
///
/// [cacheDirectory] 用于测试注入临时目录。
Future<int> cachedImagesBytes({Directory? cacheDirectory}) async {
  final directory = cacheDirectory ?? await _resolveCacheDirectory();
  if (!await directory.exists()) return 0;
  var total = 0;
  try {
    await for (final entity in directory.list(recursive: true)) {
      if (entity is! File) continue;
      try {
        total += await entity.length();
      } on FileSystemException {
        // 单个文件读不到就当它不存在，不影响统计其余条目。
      }
    }
  } on FileSystemException {
    return total;
  }
  return total;
}

/// 清空图片缓存（校历与校园地图），返回本次释放的字节数。
///
/// 清除后下次查看会重新下载——这是用户主动发起的操作，界面要回显结果。
/// 退出登录不会调用它：换号不该让学生重新下载校历与地图。
Future<int> clearCachedImages({Directory? cacheDirectory}) async {
  final directory = cacheDirectory ?? await _resolveCacheDirectory();
  final freed = await cachedImagesBytes(cacheDirectory: directory);
  try {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  } on FileSystemException catch (error) {
    debugPrint('[image-cache] 清除缓存失败：$error');
    return 0;
  }
  return freed;
}

/// 图片（校历 / 地图）缓存的落盘目录。
///
/// 刻意放在“应用支持目录”而非临时目录：临时目录会被系统在存储紧张时回收，
/// 导致用户下次打开又要重新下载校历与地图。该目录不会被退出登录清理，也不
/// 随远程课表缓存一起失效。
Future<Directory> _resolveCacheDirectory() async {
  final base = await getApplicationSupportDirectory();
  return Directory('${base.path}${Platform.pathSeparator}$_cacheDirectoryName');
}

bool _validatedWithin(_CacheMeta? meta, Duration revalidateAfter) {
  if (meta == null) {
    return false;
  }
  return DateTime.now().difference(meta.validatedAt) < revalidateAfter;
}

Future<bool> _isExpired(_CacheMeta? meta, File file, Duration maxAge) async {
  final validatedAt = meta?.validatedAt;
  if (validatedAt != null) {
    return DateTime.now().difference(validatedAt) > maxAge;
  }
  try {
    if (!await file.exists()) {
      return true;
    }
    return DateTime.now().difference((await file.stat()).modified) > maxAge;
  } on FileSystemException {
    return true;
  }
}

Future<Uint8List?> _readIfExists(File file) async {
  try {
    if (!await file.exists()) {
      return null;
    }
    final bytes = await file.readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } on FileSystemException {
    return null;
  }
}

Future<_CacheMeta?> _readMeta(File file) async {
  try {
    if (!await file.exists()) {
      return null;
    }
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) {
      return null;
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      return null;
    }
    return _CacheMeta.fromJson(Map<String, Object?>.from(decoded));
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}

Future<void> _writeMeta(File file, _CacheMeta meta) async {
  try {
    await file.writeAsString(jsonEncode(meta.toJson()), flush: true);
  } on FileSystemException catch (error) {
    debugPrint('[image-cache] 写入校验信息失败：$error');
  }
}

/// 缓存条目的校验信息。
@immutable
class _CacheMeta {
  const _CacheMeta({this.etag, this.lastModified, required this.validatedAt});

  final String? etag;
  final String? lastModified;

  /// 上次与服务端确认内容一致的时间。
  final DateTime validatedAt;

  bool get supportsRevalidation {
    return _hasValue(etag) || _hasValue(lastModified);
  }

  /// 优先用 ETag 校验；服务端只给 Last-Modified 时退化为时间校验。
  Map<String, String> get conditionalHeaders {
    if (_hasValue(etag)) {
      return {'If-None-Match': etag!};
    }
    if (_hasValue(lastModified)) {
      return {'If-Modified-Since': lastModified!};
    }
    return const {};
  }

  _CacheMeta revalidatedAt(DateTime moment) {
    return _CacheMeta(
      etag: etag,
      lastModified: lastModified,
      validatedAt: moment,
    );
  }

  factory _CacheMeta.fromResponse(http.Response response, DateTime moment) {
    return _CacheMeta(
      etag: response.headers['etag'],
      lastModified: response.headers['last-modified'],
      validatedAt: moment,
    );
  }

  static _CacheMeta? fromJson(Map<String, Object?> json) {
    final validatedAt = json['validatedAt'];
    if (validatedAt is! int) {
      return null;
    }
    return _CacheMeta(
      etag: json['etag'] as String?,
      lastModified: json['lastModified'] as String?,
      validatedAt: DateTime.fromMillisecondsSinceEpoch(validatedAt),
    );
  }

  Map<String, Object?> toJson() {
    return {
      'etag': etag,
      'lastModified': lastModified,
      'validatedAt': validatedAt.millisecondsSinceEpoch,
    };
  }

  static bool _hasValue(String? value) =>
      value != null && value.trim().isNotEmpty;
}
