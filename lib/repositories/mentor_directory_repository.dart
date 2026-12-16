import 'dart:convert';

import '../models/mentor_directory.dart';
import '../services/mentor_mirror_service.dart';
import '../services/preferences_service.dart';

/// 导师总索引的本地存档与缓存策略。
///
/// 分工：[MentorDirectoryRepository] 只管「存多久、要不要重取」，
/// [MentorMirrorService] 只管「怎么取、怎么判定取到的是真数据」。取数失败不吞
/// 异常，由页面决定是回落到旧存档还是显示错误——这两件事的取舍属于界面。
///
/// 缓存有效期六小时：镜像本身每周日更新一次，边缘缓存七天，所以内容不会比这更
/// 新；六小时的意义是让「换了一周之后再进来」能拿到新数据，又不至于每次开页面
/// 都下一遍 155 KB（gzip 后）。条件请求命中 304 时只有几百字节。
class MentorDirectoryRepository {
  MentorDirectoryRepository(
    this._preferences,
    this._service, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// 存档键。**不要改**：改了等于让所有已装用户的缓存失效并多下一次索引。
  static const String cacheKey = 'mentor_index_v2';

  /// 条件请求用的 `ETag`，与存档分开存，换存档格式时不受影响。
  static const String etagKey = 'mentor_index_etag_v2';

  /// 缓存有效期。
  static const Duration cacheTtl = Duration(hours: 6);

  /// 抓取时代的旧键。数据通路换成镜像后它们再也不会被读到，首次读存档时清掉，
  /// 免得几十 KB 的解析结果长住磁盘。
  static const List<String> legacyKeys = [
    'mentor_directory_v1',
    'mentor_profile_index_v1',
  ];

  final PreferencesService _preferences;
  final MentorMirrorService _service;
  final DateTime Function() _now;

  MentorDirectory? _cached;
  bool _legacyCleared = false;

  /// 进程内已有的一份最新数据；页面来回切换时直接复用，不重读磁盘。
  MentorDirectory? get cached => _cached;

  /// 读存档：内存优先，其次磁盘。没有任何可用存档返回 null。
  ///
  /// 存档损坏（JSON 坏了、字段缺了、学院列表空了）一律当作没有缓存，由上层触发
  /// 一次重取，不把坏数据渲染给用户。
  Future<MentorDirectory?> restore() async {
    await _clearLegacyKeys();
    final memory = _cached;
    if (memory != null) return memory;

    final raw = _preferences.getString(cacheKey);
    if (raw == null || raw.isEmpty) return null;

    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      await _preferences.remove(cacheKey);
      return null;
    }

    final directory = MentorDirectory.fromJson(decoded);
    if (directory == null) {
      await _preferences.remove(cacheKey);
      return null;
    }
    _cached = directory;
    return directory;
  }

  /// 这份数据是否还在有效期内。
  ///
  /// 取数时间晚于当前时间（设备时钟被回拨）按「新鲜」处理：否则用户会被永久卡在
  /// 旧数据上，每进一次页面都重取。
  bool isFresh(MentorDirectory directory) =>
      _now().difference(directory.cachedAt) < cacheTtl;

  /// 重新取索引并写盘。
  ///
  /// 带上次响应的 `ETag` 做条件请求，304 时沿用本地数据、只把取数时间前移，
  /// 让缓存重新计六小时。
  Future<MentorDirectory> refresh() async {
    final previous = _cached ?? await restore();
    final payload = await _service.fetchIndex(
      etag: previous == null ? null : _preferences.getString(etagKey),
    );

    if (payload.notModified) {
      if (previous == null) {
        // 理论上不会发生：304 只有在发过 ETag 时才会出现。
        throw const MentorMirrorException('导师数据没有更新，本地也没有缓存');
      }
      final touched = MentorDirectory(
        colleges: previous.colleges,
        people: previous.people,
        generatedAt: previous.generatedAt,
        cachedAt: _now(),
      );
      _cached = touched;
      await _persist(touched);
      return touched;
    }

    final json = payload.json;
    if (json == null) {
      throw const MentorMirrorException('导师数据暂时取不到');
    }
    // 镜像只有 generatedAt（生成时刻），本地取数时间单独记，追加进去再解析。
    final merged = <String, Object?>{
      ...json,
      'cachedAt': _now().toIso8601String(),
    };
    final directory = MentorDirectory.fromJson(merged);
    if (directory == null) {
      throw const MentorMirrorException('导师数据的结构不认识');
    }
    _cached = directory;
    await _persist(directory, etag: payload.etag);
    return directory;
  }

  Future<void> _persist(MentorDirectory directory, {String? etag}) async {
    try {
      await _preferences.setString(cacheKey, jsonEncode(directory.toJson()));
      if (etag != null) {
        await _preferences.setString(etagKey, etag);
      }
    } catch (_) {
      // 写盘失败只影响下次冷启动能否命中缓存，本次数据照常展示。
    }
  }

  /// 清掉抓取时代的旧键。每个进程只做一次。
  Future<void> _clearLegacyKeys() async {
    if (_legacyCleared) return;
    _legacyCleared = true;
    try {
      // 旧存档里有一份档案键索引，索引里列出的档案缓存一并清掉。
      final index = _preferences.getString('mentor_profile_index_v1');
      if (index != null && index.isNotEmpty) {
        final decoded = jsonDecode(index);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is String && item.isNotEmpty) {
              await _preferences.remove(item);
            }
          }
        }
      }
    } catch (_) {
      // 旧键清理失败不影响新通路。
    }
    for (final key in legacyKeys) {
      await _preferences.remove(key);
    }
  }
}
