import 'dart:convert';
import 'dart:async';

import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

import '../models/course_outline.dart';
import 'app_user_agent.dart';
import 'demo_data.dart';
import 'demo_session.dart';
import 'diagnostic_http_client.dart';
import 'diagnostic_log.dart';

/// 课程大纲镜像的读取与缓存。
class CourseOutlineService {
  CourseOutlineService({
    http.Client? client,
    String baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 10),
    DiagnosticLog? diagnostics,
    DemoSession? demoSession,
  }) : _client = client,
       _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
       _diagnostics = diagnostics,
       _demoSession = demoSession;

  static const String defaultBaseUrl = 'https://kcdg.njust.store';

  /// 未接入 AppScope 的独立组件（如测试或预览）使用这一份缓存。
  static final CourseOutlineService shared = CourseOutlineService();

  final http.Client? _client;
  final String _baseUrl;
  final Duration timeout;
  final DiagnosticLog? _diagnostics;
  final DemoSession? _demoSession;

  final Map<String, Future<CourseOutlineData>> _outlineCache = {};

  Uri outlineUri(String code) {
    return Uri.parse('$_baseUrl/json/${Uri.encodeComponent(code.trim())}.json');
  }

  Uri htmlUri(String slugOrCode) {
    return Uri.parse(
      '$_baseUrl/html/${Uri.encodeComponent(slugOrCode.trim())}.html',
    );
  }

  /// 按课程编号读取单课数据。成功结果在实例内缓存，失败不会污染缓存。
  Future<CourseOutlineData> fetch(String rawCode) {
    final code = rawCode.trim();
    if (code.isEmpty) {
      return Future<CourseOutlineData>.error(
        const CourseOutlineException('缺少课程编号，暂时无法查看课程大纲。'),
      );
    }
    if (_demoSession?.active ?? false) {
      return Future.value(DemoData.courseOutline(code, isOfficial: false));
    }
    final cached = _outlineCache[code];
    if (cached != null) return cached;

    final request = _fetch(code);
    _outlineCache[code] = request;
    unawaited(
      request.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_outlineCache[code], request)) {
            _outlineCache.remove(code);
          }
        },
      ),
    );
    return request;
  }

  Future<CourseOutlineData> _fetch(String code) async {
    final uri = outlineUri(code);
    try {
      final response = await _get(uri, timeout: timeout);
      if (response.statusCode == 404) {
        throw CourseOutlineException('课程大纲库中没有找到课程编号 $code。');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CourseOutlineException(
          '课程大纲服务暂时不可用（HTTP ${response.statusCode}），请稍后重试。',
        );
      }
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (body.trim().isEmpty) {
        throw const CourseOutlineException('课程大纲服务返回了空内容，请稍后重试。');
      }
      final payload = jsonDecode(body);
      final outline = CourseOutlineData.fromJson(payload);
      _log('课程大纲读取成功', '$code  ${outline.displayName}');
      return outline;
    } on CourseOutlineException {
      rethrow;
    } on FormatException catch (error) {
      _log('课程大纲解析失败', '$code  $error');
      throw const CourseOutlineException('课程大纲数据格式异常，请稍后重试。');
    } catch (error) {
      _log('课程大纲获取失败', '$code  $error');
      throw const CourseOutlineException('无法连接课程大纲服务，请检查网络后重试。');
    }
  }

  Future<http.Response> _get(Uri uri, {required Duration timeout}) async {
    final client =
        _client ??
        managedHttpClient(
          lane: 'content',
          label: '课程大纲',
          inner: DiagnosticHttpClient(sink: _diagnostics, label: '课程大纲镜像'),
        );
    final ownsClient = _client == null;
    try {
      return await client
          .get(uri, headers: {'User-Agent': AppUserAgent.client})
          .timeout(timeout);
    } finally {
      if (ownsClient) client.close();
    }
  }

  void _log(String step, String detail) {
    _diagnostics?.add(step: step, detail: detail);
  }
}

class CourseOutlineException implements Exception {
  const CourseOutlineException(this.message);

  final String message;

  @override
  String toString() => message;
}
