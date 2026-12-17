import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../app/runtime_support.dart';

const MethodChannel _attachmentChannel = MethodChannel(
  'njust_schedule/attachment_opener',
);

/// 下载教务通知附件到临时目录，再交给系统默认程序打开。
///
/// 返回值表示是否成功调起系统应用。失败由调用页面提供“浏览器打开”的兜底。
Future<bool> openJwcAttachmentNatively({
  required String url,
  required String fileName,
  void Function(double? progress)? onProgress,
}) async {
  if (!RuntimeSupport.supportsFileOpen) return false;
  final uri = Uri.tryParse(url.trim());
  if (uri == null ||
      (uri.scheme.toLowerCase() != 'http' &&
          uri.scheme.toLowerCase() != 'https')) {
    return false;
  }

  const maxBytes = 100 * 1024 * 1024;
  final client = http.Client();
  File? file;
  IOSink? sink;
  try {
    final temp = await getTemporaryDirectory();
    final dir = Directory('${temp.path}${Platform.pathSeparator}jwc_notices');
    await dir.create(recursive: true);
    final name = _sanitizeFileName(fileName, uri);
    file = File('${dir.path}${Platform.pathSeparator}$name');

    final request = http.Request('GET', uri);
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return false;
    final contentLength = response.contentLength;
    if (contentLength != null && contentLength > maxBytes) return false;
    final hasKnownLength = contentLength != null && contentLength > 0;
    onProgress?.call(hasKnownLength ? 0 : null);

    sink = file.openWrite();
    var received = 0;
    await for (final chunk in response.stream) {
      received += chunk.length;
      if (received > maxBytes) return false;
      sink.add(chunk);
      if (hasKnownLength) {
        onProgress?.call((received / contentLength).clamp(0.0, 1.0));
      }
    }
    await sink.close();
    sink = null;
    onProgress?.call(1);

    if (Platform.isAndroid) {
      try {
        final opened = await _attachmentChannel.invokeMethod<bool>(
          'openWithChooser',
          {'path': file.path},
        );
        if (opened == true) return true;
      } on MissingPluginException {
        // 旧平台实现没有该通道时退回 open_filex。
      } catch (_) {
        // 选择器调用失败时继续尝试系统默认打开方式。
      }
    }
    final result = await OpenFilex.open(file.path);
    return result.type == ResultType.done;
  } catch (_) {
    return false;
  } finally {
    try {
      await sink?.close();
    } catch (_) {}
    client.close();
  }
}

String _sanitizeFileName(String fileName, Uri uri) {
  var base = fileName.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  if (base.isEmpty) {
    base = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last.trim();
  }
  if (base.isEmpty) base = 'attachment';
  if (!base.contains('.')) {
    final ext = _extensionFromPath(uri.path);
    if (ext.isNotEmpty) base = '$base$ext';
  }
  if (base.startsWith('.')) base = '_$base';
  if (base.length > 120) {
    final dot = base.lastIndexOf('.');
    if (dot > 0 && base.length - dot <= 12) {
      base =
          '${base.substring(0, 120 - (base.length - dot))}${base.substring(dot)}';
    } else {
      base = base.substring(0, 120);
    }
  }
  return base;
}

String _extensionFromPath(String path) {
  final last = path.split('/').last;
  final dot = last.lastIndexOf('.');
  if (dot <= 0 || dot == last.length - 1) return '';
  final ext = last.substring(dot);
  return RegExp(r'^\.[A-Za-z0-9]{1,10}$').hasMatch(ext) ? ext : '';
}
