import 'dart:convert';

import 'package:http/http.dart' as http;

import 'njust_session.dart';

/// 发送 JSON 请求体（桌面 / 移动端）。
///
/// ehall2 的卡片接口要求 `Content-Type: application/json` + JSON body，
/// 既有的 `postForm` 只支持表单编码，因此单独走 `sendBytes` 原生字节通道。
Future<http.Response> postJson(
  NjustSession session,
  Uri uri, {
  required Map<String, String> headers,
  required String body,
  bool followRedirects = false,
  String label = '',
}) {
  return session.sendBytes(
    'POST',
    uri,
    headers: headers,
    bodyBytes: utf8.encode(body),
    followRedirects: followRedirects,
    label: label,
  );
}
