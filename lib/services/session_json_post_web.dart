import 'package:http/http.dart' as http;

import 'njust_session.dart';

/// 发送 JSON 请求体（Web）。
///
/// Web 端不提供该能力：ehall2 卡片接口是校内系统，浏览器直连会被跨域策略
/// 拦掉，因此相关功能（个人数据卡片）在 Web 端整体不展示，这里只作为编译期
/// 占位，保证同一个调用点能在两个平台上编译通过。
Future<http.Response> postJson(
  NjustSession session,
  Uri uri, {
  required Map<String, String> headers,
  required String body,
  bool followRedirects = false,
  String label = '',
}) {
  throw UnsupportedError('Web 端不支持直连学校 JSON 接口（跨域限制）');
}
