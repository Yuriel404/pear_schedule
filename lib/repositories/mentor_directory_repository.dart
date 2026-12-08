import 'dart:convert';

import '../models/mentor_directory.dart';
import '../services/mentor_directory_service.dart';
import '../services/preferences_service.dart';

/// 导师目录的本地存档与七天缓存策略。
///
/// 分工：[MentorDirectoryRepository] 只管「存了多久、要不要重抓」，
/// [MentorDirectoryService] 只管「怎么抓、怎么解析」。抓取失败不吞异常，
/// 由页面决定是回落到旧存档还是显示错误——这两件事的取舍属于界面。
///
/// 七天的依据：学院目录一年只变动几次（学院合并、更名、新增），七天足够
/// 及时，又不会每次开页面都去打研究生院的服务器。
class MentorDirectoryRepository {
  MentorDirectoryRepository(
    this._preferences,
    this._service, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// 存档键。**不要改**：改了等于让所有已装用户的缓存失效并多打一次请求。
  static const String cacheKey = 'mentor_directory_v1';

  /// 缓存有效期。
  static const Duration cacheTtl = Duration(days: 7);

  final PreferencesService _preferences;
  final MentorDirectoryService _service;
  final DateTime Function() _now;

  MentorDirectory? _cached;

  /// 进程内已有的一份最新数据；页面来回切换时直接复用，不重读磁盘。
  MentorDirectory? get cached => _cached;

  /// 读存档：内存优先，其次磁盘。没有任何可用存档返回 null。
  ///
  /// 存档损坏（JSON 坏了、字段缺了、学院列表空了）一律当作没有缓存，
  /// 由上层触发一次重抓，不把坏数据渲染给用户。
  Future<MentorDirectory?> restore() async {
    final memory = _cached;
    if (memory != null) return memory;

    final raw = _preferences.getString(cacheKey);
    if (raw == null || raw.isEmpty) return null;

    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }

    final directory = MentorDirectory.fromJson(decoded);
    if (directory == null) return null;
    _cached = directory;
    return directory;
  }

  /// 这份数据是否还在有效期内。
  ///
  /// 抓取时间晚于当前时间（设备时钟被回拨）按「新鲜」处理：否则用户会被
  /// 永久卡在旧数据上，每进一次页面都重抓。
  bool isFresh(MentorDirectory directory) =>
      _now().difference(directory.fetchedAt) < cacheTtl;

  /// 重新抓取并写盘。抓取失败的异常原样抛出。
  Future<MentorDirectory> refresh() async {
    final colleges = await _service.fetch();
    final directory = MentorDirectory(colleges: colleges, fetchedAt: _now());
    _cached = directory;
    try {
      await _preferences.setString(cacheKey, jsonEncode(directory.toJson()));
    } catch (_) {
      // 写盘失败只影响下次冷启动能否命中缓存，本次数据照常展示。
    }
    return directory;
  }
}
