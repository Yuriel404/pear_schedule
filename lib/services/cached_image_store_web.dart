import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'app_user_agent.dart';

/// 与原生侧保持同名的参数占位。Web 端不使用该值。
const defaultImageCacheMaxAge = Duration(days: 7);

/// Web 端不使用该值：浏览器的 HTTP 缓存自行决定何时复用。
const defaultRevalidateAfter = Duration(seconds: 30);

/// 读取远程图片字节。
///
/// Web 端没有文件系统，缓存与再校验都由浏览器按响应头处理：CDN 返回
/// `Cache-Control: max-age=3600` 与 `ETag`，浏览器在该窗口内直接复用本地副本，
/// 过期后会带 `If-None-Match` 自动校验。因此 Web 端无需（也无法）手工控制，
/// 这里只负责取回字节。
///
/// 需要注意：Web 端的更新延迟因此由 CDN 的 `max-age` 决定（当前 1 小时），
/// 比原生端的「每次加载都校验」要粗。
/// Web 端没有落盘缓存：图片由浏览器按响应头管理，占用恒为 0。
Future<int> cachedImagesBytes({Object? cacheDirectory}) async => 0;

/// Web 端无需清理（也清理不到浏览器的 HTTP 缓存）：空操作。
Future<int> clearCachedImages({Object? cacheDirectory}) async => 0;

Future<Uint8List> loadCachedImageBytes(
  String url, {
  Duration maxAge = defaultImageCacheMaxAge,
  Duration revalidateAfter = defaultRevalidateAfter,
  bool forceRefresh = false,
}) async {
  // User-Agent 属于浏览器禁止脚本设置的请求头，这一行在 Web 上会被忽略，
  // 保留是为了与原生端共用同一份取值逻辑。
  final response = await http.get(
    Uri.parse(url),
    headers: {'User-Agent': AppUserAgent.client},
  );
  if (response.statusCode != 200) {
    throw Exception('图片下载失败 (${response.statusCode})：$url');
  }
  if (response.bodyBytes.isEmpty) {
    throw Exception('图片下载内容为空：$url');
  }
  return response.bodyBytes;
}
