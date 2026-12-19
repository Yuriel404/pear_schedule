import 'dart:async';
import 'dart:convert';

import '../models/employment_info.dart';
import '../services/employment_service.dart';
import '../services/preferences_service.dart';

/// 就业信息仓储。
///
/// - 进程内缓存已取到的所有页与详情，同一关键词切回栏目不重复请求；
/// - 每个栏目的第一页（无搜索词）额外落盘，有效期 [cacheTtl]：列表随时可能
///   新增或撤回，详情图片地址带约 15 分钟签名，因此只做短时缓存；
/// - 支持预取指定栏目第一页，供页面在打开或滑动时提前准备好相邻栏目。
class EmploymentRepository {
  EmploymentRepository({
    EmploymentService? service,
    PreferencesService? preferences,
    DateTime Function()? now,
    this.cacheTtl = const Duration(minutes: 10),
  }) : _service = service ?? EmploymentService(),
       _preferences = preferences,
       _now = now ?? DateTime.now;

  static const String cachePrefix = 'employment_info_first_page_v1_';
  static const int _cacheSchema = 1;

  final EmploymentService _service;
  final PreferencesService? _preferences;
  final DateTime Function() _now;
  final Duration cacheTtl;
  final Map<String, EmploymentPage> _pages = {};
  final Map<String, EmploymentDetail> _details = {};
  final Map<String, EmploymentPage> _persistedPages = {};
  final Map<String, Future<EmploymentPage>> _inflight = {};

  String _pageKey(EmploymentColumn column, int page, String keyword) =>
      '${column.id}|$page|${keyword.trim()}';

  String _cacheKey(EmploymentColumn column) => cachePrefix + column.id;

  /// 某栏目第一页的缓存（先内存后本地）。搜索词非空或非第一页时不使用。
  EmploymentPage? cachedPage(EmploymentColumn column, {String keyword = ''}) {
    if (keyword.trim().isNotEmpty) return null;
    final memory = _pages[_pageKey(column, 1, '')];
    if (memory != null) return memory;
    final persisted = _persistedPages[column.id];
    if (persisted != null) return persisted;
    final raw = _preferences?.getString(_cacheKey(column));
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('cache is not an object');
      }
      if ((decoded['schema'] as num?)?.toInt() != _cacheSchema) {
        throw const FormatException('unknown cache schema');
      }
      final savedAt = (decoded['saved_at'] as num?)?.toInt() ?? 0;
      final age = _now().millisecondsSinceEpoch - savedAt;
      if (age > cacheTtl.inMilliseconds) {
        unawaited(_preferences?.remove(_cacheKey(column)));
        return null;
      }
      final rawPage = decoded['page'];
      if (rawPage is! Map) throw const FormatException('missing page');
      final page = EmploymentPage.fromStoredJson(
        column,
        Map<String, dynamic>.from(rawPage),
      );
      _persistedPages[column.id] = page;
      return page;
    } catch (_) {
      // 缓存损坏只当缓存未命中，下一次网络请求会覆盖它。
      return null;
    }
  }

  Future<EmploymentPage> loadPage(
    EmploymentColumn column, {
    required int page,
    String keyword = '',
  }) async {
    final normalizedKeyword = keyword.trim();
    final key = _pageKey(column, page, normalizedKeyword);
    final cached = _pages[key];
    if (cached != null) return cached;
    final running = _inflight[key];
    if (running != null) return running;
    final future = _fetchAndStore(column, page, normalizedKeyword, key);
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }
  }

  Future<EmploymentPage> _fetchAndStore(
    EmploymentColumn column,
    int page,
    String keyword,
    String key,
  ) async {
    final result = await _service.fetchPage(
      column,
      page: page,
      keyword: keyword,
    );
    _pages[key] = result;
    if (page == 1 && keyword.isEmpty) {
      _persistedPages[column.id] = result;
      await _persistPage(column, result);
    }
    return result;
  }

  /// 预取若干栏目的第一页（无搜索词）。已有缓存或正在请求的栏目跳过，
  /// 失败静默——预取只是优化，不应该影响当前页。
  Future<void> preloadColumns(Iterable<EmploymentColumn> columns) async {
    final pending = <Future<void>>[];
    for (final column in columns) {
      if (cachedPage(column) != null) continue;
      pending.add(() async {
        try {
          await loadPage(column, page: 1);
        } catch (_) {
          // 预加载失败不影响当前栏目。
        }
      }());
    }
    if (pending.isNotEmpty) await Future.wait(pending);
  }

  Future<EmploymentDetail> loadDetail(
    EmploymentColumn column,
    String id,
  ) async {
    final key = '${column.id}|$id';
    final cached = _details[key];
    if (cached != null) return cached;
    final result = await _service.fetchDetail(column, id);
    _details[key] = result;
    return result;
  }

  Future<void> _persistPage(
    EmploymentColumn column,
    EmploymentPage page,
  ) async {
    final preferences = _preferences;
    if (preferences == null) return;
    try {
      await preferences.setString(
        _cacheKey(column),
        jsonEncode({
          'schema': _cacheSchema,
          'saved_at': _now().millisecondsSinceEpoch,
          'page': page.toJson(),
        }),
      );
    } catch (_) {
      // 写缓存失败不影响本次网络结果。
    }
  }

  void clearCache() {
    _pages.clear();
    _details.clear();
    final persistedKeys = {
      for (final column in EmploymentColumn.values) column.id,
      ..._persistedPages.keys,
    };
    _persistedPages.clear();
    final preferences = _preferences;
    if (preferences != null) {
      for (final id in persistedKeys) {
        unawaited(preferences.remove('$cachePrefix$id'));
      }
    }
  }
}
