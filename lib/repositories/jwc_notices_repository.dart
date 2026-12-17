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
/// 除了转发列表/详情请求，还负责在本地记住「已知通知 ID」与「未读的新通知
/// ID」，用于列表里的“新”标志、页面横幅和应用中心角标。状态以 JSON 存入
/// [PreferencesService]；没有登录态依赖，教务通知是公开数据。
class JwcNoticesRepository extends ChangeNotifier {
  JwcNoticesRepository({
    required PreferencesService preferences,
    JwcNoticesService? service,
  }) : _preferences = preferences,
       _service = service ?? JwcNoticesService() {
    _restoreNewState();
  }

  static const String stateKey = 'jwc_notices_new_state_v1';
  static const int _maxKnownIds = 1000;
  static const int _maxUnreadIds = 500;

  final PreferencesService _preferences;
  final JwcNoticesService _service;
  final Map<String, JwcNoticeDetail> _detailCache = {};

  LinkedHashSet<String> _knownIds = LinkedHashSet<String>();
  LinkedHashSet<String> _unreadIds = LinkedHashSet<String>();
  bool _initialized = false;
  DateTime? _lastAutomaticCheckAt;
  String _version = '';

  String get baseUrl => _service.baseUrl;

  /// 当前数据快照版本（服务端 `generated_at`），用于列表/详情请求的 `v` 参数。
  String get version => _version;

  int get unreadCount => _unreadIds.length;

  bool isUnread(String id) => _unreadIds.contains(id);

  /// 拉取目录并要求最新版本：源目录请求带 `_t` 缓存击穿参数，拿到新的
  /// `generated_at` 后，后续列表/详情请求使用该版本作为 `v` 参数。
  Future<JwcNoticesSource> fetchSource() async {
    final source = await _service.fetchSource(
      cacheBuster: '${DateTime.now().millisecondsSinceEpoch}',
    );
    final generatedAt = source.generatedAt.trim();
    if (generatedAt.isNotEmpty) _version = generatedAt;
    return source;
  }

  Future<JwcNoticePage> loadPage({
    String group = '',
    String query = '',
    int limit = 20,
    int offset = 0,
  }) {
    return _service.fetchItems(
      group: group,
      query: query,
      limit: limit,
      offset: offset,
      version: _version,
    );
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
}
