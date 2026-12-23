import 'dart:convert';

import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

import '../models/course_category_catalog.dart';
import '../models/course_category_version.dart';
import 'app_user_agent.dart';
import 'demo_data.dart';
import 'demo_session.dart';
import 'diagnostic_http_client.dart';
import 'diagnostic_log.dart';
import 'remote_endpoints.dart';

/// 选修课分类表（`xxk.json`）的下载与解析。
///
/// 与 [RemoteContentService] 同一套「随时可能失效」的假设：地址变更、站点
/// 掉线、返回半截 JSON 都算正常情况。任何失败都只返回 null 并写一条诊断，
/// 不弹提示——分类表拉不到时页面把所有选修课归入「未分类」，功能仍可用。
class CourseCategoryService {
  CourseCategoryService({
    http.Client? client,
    this.timeout = const Duration(seconds: 8),
    DiagnosticLog? diagnostics,
    DemoSession? demoSession,
  }) : _client = client,
       _diagnostics = diagnostics,
       _demoSession = demoSession;

  /// 2026 版分类表地址（保持旧构建参数 `COURSE_CATEGORY_URL` 兼容）。
  static final Uri catalogUri = catalogUriFor(CourseCategoryVersion.fallback);

  /// 指定口径版本的分类表地址。
  static Uri catalogUriFor(CourseCategoryVersion version) => switch (version) {
    CourseCategoryVersion.v2022 => Uri.parse(
      RemoteEndpoints.courseCategory2022Url,
    ),
    CourseCategoryVersion.v2026 => Uri.parse(RemoteEndpoints.courseCategoryUrl),
  };

  final http.Client? _client;
  final Duration timeout;
  final DiagnosticLog? _diagnostics;
  final DemoSession? _demoSession;

  /// 拉取并解析指定版本的分类表；失败返回 null。
  Future<CourseCategoryCatalog?> fetchCatalog({
    CourseCategoryVersion version = CourseCategoryVersion.fallback,
  }) async {
    if (_demoSession?.active ?? false) {
      return DemoData.courseCategories;
    }
    final catalogUri = catalogUriFor(version);
    final client =
        _client ??
        managedHttpClient(
          lane: 'content',
          label: '课程分类',
          inner: DiagnosticHttpClient(sink: _diagnostics, label: '选修课分类表'),
        );
    final ownsClient = _client == null;
    try {
      final response = await client
          .get(catalogUri, headers: {'User-Agent': AppUserAgent.client})
          .timeout(timeout);
      if (response.statusCode != 200) {
        _log('选修课分类表获取失败', 'HTTP ${response.statusCode}  $catalogUri');
        return null;
      }
      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        _log('选修课分类表响应为空', '$catalogUri');
        return null;
      }
      final payload = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      final catalog = CourseCategoryCatalog.tryParse(payload);
      if (catalog == null) {
        _log('选修课分类表解析失败', 'JSON 结构不符合预期');
        return null;
      }
      _log('选修课分类表', '${catalog.length} 条有效记录');
      return catalog;
    } catch (error) {
      _log('选修课分类表获取失败', error.toString());
      return null;
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  void _log(String step, String detail) {
    _diagnostics?.add(step: step, detail: detail);
  }
}
