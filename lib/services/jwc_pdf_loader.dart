import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

/// 教务通知 PDF 预览的加载异常。
class JwcPdfLoadException implements Exception {
  const JwcPdfLoadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 下载教务通知正文内嵌或附件 PDF 的字节，供 App 内 PDF 渲染组件使用。
///
/// 不依赖源站的 pdf.js/WebView；支持原站 PDF 地址和镜像附件下载地址。
Future<Uint8List> loadJwcPdfBytes(String rawUrl) async {
  final url = rawUrl.trim();
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme.toLowerCase() != 'http' &&
          uri.scheme.toLowerCase() != 'https')) {
    throw const JwcPdfLoadException('PDF 地址不可用');
  }

  final client = managedHttpClient(lane: 'content', label: '教务通知 PDF');
  try {
    final response = await client
        .get(uri, headers: const {'Accept': 'application/pdf,*/*'})
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw JwcPdfLoadException('PDF 下载失败：HTTP ${response.statusCode}');
    }
    if (response.bodyBytes.isEmpty) {
      throw const JwcPdfLoadException('PDF 文件为空');
    }
    if (response.bodyBytes.length > 100 * 1024 * 1024) {
      throw const JwcPdfLoadException('PDF 文件过大，无法在应用内预览');
    }
    return response.bodyBytes;
  } on JwcPdfLoadException {
    rethrow;
  } on http.ClientException catch (error) {
    throw JwcPdfLoadException('无法下载 PDF：${error.message}');
  } catch (_) {
    throw const JwcPdfLoadException('PDF 下载失败，请稍后重试');
  } finally {
    client.close();
  }
}
