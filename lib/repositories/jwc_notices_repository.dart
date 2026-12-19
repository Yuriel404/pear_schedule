import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/jwc_notice.dart';
import '../services/jwc_notices_service.dart';
import '../services/preferences_service.dart';

/// 一次新通知检查的结果。
class JwcNoticesCheckResult {
  const JwcNoticesCheckResult({
    required this.newCount,
    required this.unreadCount,
    required this.baseline,
  });

  /// 本次检查新发现的通知数量（首次建立基线时为 0）。
  final int newCount;

  /// 当前仍未读的新通知数量。
  final int unreadCount;

  /// 是否首次建立已知通知基线；为 true 时不会把已有通知全部标成新通知。
  final bool baseline;

  bool get hasNew => newCount > 0;
}

/// 教务通知仓储。
///
/// 除了转发列表/详情请求，还负责：
/// - 在本地记住「已知通知 ID」与「未读的新通知 ID」，用于列表里的“新”标志、
///   页面横幅和应用中心角标；
/// - 把目录与各栏目第一页写入本地缓存，冷启动时先展示缓存，再静默刷新；
/// - 为相邻栏目预取第一页，左右滑动切换栏目时直接命中内存缓存。
///
/// 缓存以 JSON 存入 [PreferencesService]，损坏时静默忽略并回退到网络。
/// 教务通知是公开数据，不依赖登录态，换号也不需要清理。
class JwcNoticesRepository extends ChangeNotifier {
  JwcNoticesRepository({
    required PreferencesService preferences,
    JwcNoticesService? service,
  }) : _preferences = preferences,
       _service = service ?? JwcNoticesService() {
    _restoreNewState();
    _restoreCache();
  }

  static const String stateKey = 'jwc_notices_new_state_v1';
  static const String sourceCacheKey = 'jwc_notices_source_cache_v1';
  static const String pageCachePrefix = 'jwc_notices_page_cache_v1_';
  static const int _maxKnownIds = 1000;
  static const int _maxUnreadIds = 500;

  final PreferencesService _preferences;
  final JwcNoticesService _service;
  final Map<String, JwcNoticeDetail> _detailCache = {};

  /// 本次进程内已取到的列表页（含预取），按版本隔离。
  final Map<String, JwcNoticePage> _freshPages = {};

  /// 从本地恢复的各栏目第一页（无搜索词），按栏目键存放。
  final Map<String, JwcNoticePage> _persistedPages = {};
  final Map<String, Future<JwcNoticePage>> _inflight = {};

  JwcNoticesSource? _cachedSource;
  LinkedHashSet<String> _knownIds = LinkedHashSet<String>();
  LinkedHashSet<String> _unreadIds = LinkedHashSet<String>();
  bool _initialized = false;
  DateTime? _lastAutomaticCheckAt;
  String _version = '';

  String get baseUrl => _service.baseUrl;

  /// 当前数据快照版本（服务端 `generated_at`），用于列表/详情请求的 `v` 参数。
  String get version => _version;

  /// 上次持久化或拉取到的数据源目录，供页面冷启动先搭出栏目栏。
  JwcNoticesSource? get cachedSource => _cachedSource;

  int get unreadCount => _unreadIds.length;

  bool isUnread(String id) => _unreadIds.contains(id);

  static String _groupKey(String group) {
    final trimmed = group.trim();
    return trimmed.isEmpty ? 'all' : trimmed;
  }

  String _freshKey({
    required String version,
    required String group,
    required String query,
    required int limit,
    required int offset,
  }) => '$version|${group.trim()}|${query.trim()}|$limit|$offset';

  /// 读取某栏目第一页的本地/内存缓存；搜索词非空或非第一页时不走缓存。
  JwcNoticePage? cachedPage({
    String group = '',
    String query = '',
    int limit = 20,
    int offset = 0,
  }) {
    if (query.trim().isNotEmpty || offset != 0) return null;
    final key = _freshKey(
      version: _version,
      group: group,
      query: '',
      limit: limit,
      offset: 0,
    );
    return _freshPages[key] ?? _persistedPages[_groupKey(group)];
  }

  /// 拉取目录并要求最新版本：源目录请求带 `_t` 缓存击穿参数，拿到新的
  /// `generated_at` 后，后续列表/详情请求使用该版本作为 `v` 参数。
  ///
  /// 新版本到达时旧版本的列表缓存立即作废，避免把旧快照当新数据展示。
  Future<JwcNoticesSource> fetchSource() async {
    final source = await _service.fetchSource(
      cacheBuster: '${DateTime.now().millisecondsSinceEpoch}',
    );
    final generatedAt = source.generatedAt.trim();
    if (generatedAt.isNotEmpty) {
      final previous = _version;
      _version = generatedAt;
      if (previous.isNotEmpty && previous != generatedAt) {
        await _dropPageCache();
      }
    }
    _cachedSource = source;
    await _persistSourceCache(source);
    return source;
  }

  Future<JwcNoticePage> loadPage({
    String group = '',
    String query = '',
    int limit = 20,
    int offset = 0,
    bool forceRefresh = false,
  }) async {
    final normalizedGroup = group.trim();
    final normalizedQuery = query.trim();
    final requestVersion = _version;
    final key = _freshKey(
      version: requestVersion,
      group: normalizedGroup,
      query: normalizedQuery,
      limit: limit,
      offset: offset,
    );
    if (!forceRefresh) {
      final fresh = _freshPages[key];
      if (fresh != null) return fresh;
    }
    final running = _inflight[key];
    if (running != null) return running;
    final future = _service
        .fetchItems(
          group: normalizedGroup,
          query: normalizedQuery,
          limit: limit,
          offset: offset,
          version: requestVersion,
        )
        .then((page) async {
          // 请求期间版本变了：这份结果只返回给本次调用，不写入当前版本缓存。
          if (_version == requestVersion) {
            _freshPages[key] = page;
            if (offset == 0 && normalizedQuery.isEmpty) {
              _persistedPages[_groupKey(normalizedGroup)] = page;
              await _persistPage(normalizedGroup, page, requestVersion);
            }
          }
          return page;
        });
    _inflight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }
  }

  /// 预取栏目第一页；已有缓存或已在请求中时直接返回，失败静默。
  Future<void> preloadFirstPage({String group = '', int limit = 20}) async {
    if (cachedPage(group: group, limit: limit) != null) return;
    try {
      await loadPage(group: group, limit: limit, offset: 0);
    } catch (_) {
      // 预加载失败不影响当前栏目，用户切过去时会正常展示错误与重试。
    }
  }

  /// 详情在本次进程内只取一次；缓存 key 带版本，数据更新后不会读到旧详情。
  Future<JwcNoticeDetail> loadDetail(String id) async {
    final key = '$_version|$id';
    final cached = _detailCache[key];
    if (cached != null) return cached;
    final detail = await _service.fetchDetail(id, version: _version);
    _detailCache[key] = detail;
    return detail;
  }

  String attachmentUrl(JwcNoticeAttachment attachment) =>
      _service.attachmentUrl(attachment);

  /// 应用中心展示角标时的后台检查：成功或失败都做节流，避免每次进入应用中心
  /// 都请求接口；失败静默忽略，打开教务通知页时仍会主动重试。
  Future<JwcNoticesCheckResult?> checkForNewIfStale({
    Duration maxAge = const Duration(minutes: 10),
  }) async {
    final now = DateTime.now();
    final last = _lastAutomaticCheckAt;
    if (last != null && now.difference(last) < maxAge) return null;
    _lastAutomaticCheckAt = now;
    try {
      return await checkForNew();
    } catch (_) {
      return null;
    }
  }

  /// 检查最近的通知列表，找出上次检查之后新增的文章。
  ///
  /// 新通知会加入未读集合，并持久化到本地；第一次检查只建立已知 ID 基线，
  /// 不把归档中已有的全部文章都标成“新”。
  Future<JwcNoticesCheckResult> checkForNew({bool refreshSource = true}) async {
    if (refreshSource || _version.isEmpty) {
      await fetchSource();
    }
    final page = await _service.fetchItems(
      limit: 100,
      offset: 0,
      version: _version,
    );
    final ids = [
      for (final item in page.items)
        if (item.id.isNotEmpty) item.id,
    ];
    final wasInitialized = _initialized;
    var newCount = 0;

    if (_initialized) {
      for (final id in ids) {
        if (_knownIds.contains(id)) continue;
        if (_unreadIds.add(id)) newCount += 1;
      }
    } else {
      _initialized = true;
    }

    final mergedKnown = <String>{...ids, ..._knownIds};
    _knownIds = LinkedHashSet<String>.from(mergedKnown.take(_maxKnownIds));
    _trimUnread();

    await _persistNewState();
    notifyListeners();
    return JwcNoticesCheckResult(
      newCount: newCount,
      unreadCount: _unreadIds.length,
      baseline: !wasInitialized,
    );
  }

  /// 用户打开某条通知后，把它从未读新通知中移除。
  Future<bool> markRead(String id) async {
    final removed = _unreadIds.remove(id);
    if (!removed) return false;
    await _persistNewState();
    notifyListeners();
    return true;
  }

  /// 清空全部未读新通知；返回清掉的条数。
  Future<int> markAllRead() async {
    final count = _unreadIds.length;
    if (count == 0) return 0;
    _unreadIds = LinkedHashSet<String>();
    await _persistNewState();
    notifyListeners();
    return count;
  }

  void _trimUnread() {
    if (_unreadIds.length <= _maxUnreadIds) return;
    final ids = _unreadIds.toList(growable: false);
    _unreadIds = LinkedHashSet<String>.from(
      ids.skip(ids.length - _maxUnreadIds),
    );
  }

  void _restoreNewState() {
    final raw = _preferences.getString(stateKey);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('state is not an object');
      }
      final known = decoded['known_ids'];
      final unread = decoded['unread_ids'];
      _initialized = decoded['initialized'] == true;
      _knownIds = LinkedHashSet<String>.from(
        known is List ? known.whereType<String>() : const <String>[],
      );
      _unreadIds = LinkedHashSet<String>.from(
        unread is List ? unread.whereType<String>() : const <String>[],
      );
      _trimUnread();
    } catch (_) {
      // 本地状态损坏时退回到首次使用的基线逻辑，不影响通知页面加载。
      _initialized = false;
      _knownIds = LinkedHashSet<String>();
      _unreadIds = LinkedHashSet<String>();
    }
  }

  Future<void> _persistNewState() async {
    final payload = jsonEncode({
      'version': 1,
      'initialized': _initialized,
      'known_ids': _knownIds.toList(growable: false),
      'unread_ids': _unreadIds.toList(growable: false),
    });
    await _preferences.setString(stateKey, payload);
  }

  void _restoreCache() {
    final rawSource = _preferences.getString(sourceCacheKey);
    if (rawSource != null && rawSource.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSource);
        if (decoded is Map) {
          final source = JwcNoticesSource.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          _cachedSource = source;
          final generatedAt = source.generatedAt.trim();
          if (generatedAt.isNotEmpty) _version = generatedAt;
        }
      } catch (_) {
        _cachedSource = null;
      }
    }

    final groups = <String>{
      '',
      for (final group in _cachedSource?.groups ?? const <JwcNoticeGroup>[])
        group.key,
      ...jwcNoticeGroupNames.keys,
    };
    for (final group in groups) {
      final key = _groupKey(group);
      final raw = _preferences.getString('$pageCachePrefix$key');
      if (raw == null || raw.trim().isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final savedVersion = decoded['generated_at']?.toString().trim() ?? '';
        if (_version.isNotEmpty &&
            savedVersion.isNotEmpty &&
            savedVersion != _version) {
          continue;
        }
        final rawPage = decoded['page'];
        if (rawPage is! Map) continue;
        _persistedPages[key] = JwcNoticePage.fromJson(
          Map<String, dynamic>.from(rawPage),
        );
      } catch (_) {
        // 单个栏目的缓存损坏只丢弃该栏目，其余栏目仍可离线展示。
      }
    }
  }

  Future<void> _persistSourceCache(JwcNoticesSource source) async {
    await _preferences.setString(sourceCacheKey, jsonEncode(source.toJson()));
  }

  Future<void> _persistPage(
    String group,
    JwcNoticePage page,
    String version,
  ) async {
    final payload = jsonEncode({
      'version': 1,
      'generated_at': version,
      'saved_at': DateTime.now().millisecondsSinceEpoch,
      'page': page.toJson(),
    });
    await _preferences.setString(
      '$pageCachePrefix${_groupKey(group)}',
      payload,
    );
  }

  Future<void> _dropPageCache() async {
    final persistedKeys = _persistedPages.keys.toList(growable: false);
    _freshPages.clear();
    _persistedPages.clear();
    for (final key in persistedKeys) {
      await _preferences.remove('$pageCachePrefix$key');
    }
  }
}
