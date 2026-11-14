import 'dart:convert';
import 'dart:async';

import 'package:http/http.dart' as http;

import '../models/course_category_catalog.dart';
import '../models/course_outline.dart';
import 'app_user_agent.dart';
import 'diagnostic_log.dart';

/// 课程大纲镜像的读取、缓存与课程名反查。
///
/// 单课接口只接受课程编号。部分教务查询结果没有编号，因此这里额外提供
/// `index.json` 的按名反查；只有“同名课程在镜像里唯一对应一个编号”时才返回，
/// 不替用户在多门同名课程中猜一个。
class CourseOutlineService {
  CourseOutlineService({
    http.Client? client,
    String baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 10),
    this.indexTimeout = const Duration(seconds: 20),
    DiagnosticLog? diagnostics,
  }) : _client = client,
       _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
       _diagnostics = diagnostics;

  static const String defaultBaseUrl = 'https://kcdg.njust.store';

  /// 未接入 AppScope 的独立组件（如测试或预览）使用这一份缓存。
  static final CourseOutlineService shared = CourseOutlineService();

  final http.Client? _client;
  final String _baseUrl;
  final Duration timeout;
  final Duration indexTimeout;
  final DiagnosticLog? _diagnostics;

  final Map<String, Future<CourseOutlineData>> _outlineCache = {};
  Future<Map<String, Set<String>>>? _nameIndexCache;

  Uri outlineUri(String code) {
    return Uri.parse('$_baseUrl/json/${Uri.encodeComponent(code.trim())}.json');
  }

  Uri htmlUri(String slugOrCode) {
    return Uri.parse(
      '$_baseUrl/html/${Uri.encodeComponent(slugOrCode.trim())}.html',
    );
  }

  Uri get indexUri => Uri.parse('$_baseUrl/index.json');

  /// 按课程编号读取单课数据。成功结果在实例内缓存，失败不会污染缓存。
  Future<CourseOutlineData> fetch(String rawCode) {
    final code = rawCode.trim();
    if (code.isEmpty) {
      return Future<CourseOutlineData>.error(
        const CourseOutlineException('缺少课程编号，暂时无法查看课程大纲。'),
      );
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
      _log('课程大纲读取成功', '$code · ${outline.displayName}');
      return outline;
    } on CourseOutlineException {
      rethrow;
    } on FormatException catch (error) {
      _log('课程大纲解析失败', '$code · $error');
      throw const CourseOutlineException('课程大纲数据格式异常，请稍后重试。');
    } catch (error) {
      _log('课程大纲获取失败', '$code · $error');
      throw const CourseOutlineException('无法连接课程大纲服务，请检查网络后重试。');
    }
  }

  /// 按规范化课程名反查唯一编号；查不到或同名课程有多个编号时返回 null。
  Future<String?> codeForName(String courseName) async {
    final normalized = normalizeCourseName(courseName);
    if (normalized.isEmpty) return null;
    final index = await _loadNameIndex();
    final codes = index[normalized];
    if (codes == null || codes.length != 1) return null;
    return codes.single;
  }

  Future<Map<String, Set<String>>> _loadNameIndex() {
    final cached = _nameIndexCache;
    if (cached != null) return cached;

    final request = _fetchNameIndex();
    _nameIndexCache = request;
    unawaited(
      request.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_nameIndexCache, request)) {
            _nameIndexCache = null;
          }
        },
      ),
    );
    return request;
  }

  Future<Map<String, Set<String>>> _fetchNameIndex() async {
    try {
      final response = await _get(indexUri, timeout: indexTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CourseOutlineException(
          '课程库目录暂时不可用（HTTP ${response.statusCode}）。',
        );
      }
      final payload = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (payload is! List) {
        throw const CourseOutlineException('课程库目录格式异常。');
      }
      final index = <String, Set<String>>{};
      for (final item in payload) {
        if (item is! Map) continue;
        final code = item['code']?.toString().trim() ?? '';
        final normalized = normalizeCourseName(item['name']?.toString() ?? '');
        if (code.isEmpty || normalized.isEmpty) continue;
        index.putIfAbsent(normalized, () => <String>{}).add(code);
      }
      _log('课程库目录读取成功', '${index.length} 个课程名');
      return index;
    } on CourseOutlineException {
      rethrow;
    } catch (error) {
      _log('课程库目录获取失败', error.toString());
      throw const CourseOutlineException('无法按课程名查询课程编号。');
    }
  }

  Future<http.Response> _get(Uri uri, {required Duration timeout}) async {
    final client = _client ?? http.Client();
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
