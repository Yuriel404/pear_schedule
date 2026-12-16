import 'dart:convert';
import 'dart:typed_data';

import '../models/mentor_roster.dart';
import '../services/mentor_mirror_service.dart';
import '../services/preferences_service.dart';

/// 学院名单、导师档案与照片的缓存层。
///
/// 分工：[MentorMirrorService] 只管取，本类负责「存多久、要不要重取」。取数失败
/// 把异常原样抛出，由页面决定回落到旧存档还是显示错误。
///
/// 存档分两种粒度：名单按学院（`yxsh`），档案按导师（`key`）。档案的条数会随
/// 用户浏览无界增长，所以用一份索引键控制上限，超出后从最旧的开始删。
///
/// 照片不进存档（单张几十 KB，会把偏好设置撑大），只在进程内按 `key` 缓存，上限
/// [_maxPhotos] 张。照片文件名由档案内容决定，同一个 `key` 的照片不会变，所以
/// 缓存不必设过期时间。
class MentorRosterRepository {
  MentorRosterRepository(
    this._preferences,
    this._service, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// 缓存有效期。镜像每周更新一次，七天足够跟上，又不会每次翻页都请求。
  static const Duration cacheTtl = Duration(days: 7);

  /// 存档键前缀。**不要改**：改了等于让已装用户的缓存全部失效。
  static const String _rosterPrefix = 'mentor_roster_v2_';
  static const String _profilePrefix = 'mentor_profile_v2_';
  static const String _profileIndexKey = 'mentor_profile_index_v2';

  /// 档案缓存条数上限。单份中位 6.7 KB，按此上限最多占一兆左右。
  static const int _maxProfileEntries = 120;

  /// 进程内照片缓存条数上限。按每张 14 KB 估算，最多几兆。
  static const int _maxPhotos = 60;

  final PreferencesService _preferences;
  final MentorMirrorService _service;
  final DateTime Function() _now;

  final Map<String, MentorRoster> _rosters = <String, MentorRoster>{};
  final Map<String, MentorProfile> _profiles = <String, MentorProfile>{};
  final Map<String, Uint8List> _photos = <String, Uint8List>{};
  List<String>? _profileIndex;

  /// 这份数据是否还在有效期内。
  ///
  /// 取数时间晚于当前时间（设备时钟被回拨）按「新鲜」处理：否则用户会被永久卡在
  /// 旧数据上，每进一次页面都重取。
  bool isFresh(DateTime cachedAt) => _now().difference(cachedAt) < cacheTtl;

  /// 读学院名单存档。没有存档、存档损坏都返回 null。
  MentorRoster? cachedRoster(String yxsh) {
    final key = _rosterKey(yxsh);
    final memory = _rosters[key];
    if (memory != null) return memory;

    final raw = _preferences.getString(key);
    if (raw == null || raw.isEmpty) return null;
    final roster = _decode(raw, MentorRoster.fromJson);
    if (roster == null) {
      // 坏存档留着只会每次解析失败，顺手清掉。
      _preferences.remove(key);
      return null;
    }
    _rosters[key] = roster;
    return roster;
  }

  /// 重新取并解析学院名单。失败时抛出，不吞异常。
  Future<MentorRoster> refreshRoster(String yxsh) async {
    final payload = await _service.fetchRoster(yxsh);
    final json = payload.json;
    if (json == null) {
      throw const MentorMirrorException('这个学院的导师名单暂时取不到');
    }
    final roster = MentorRoster.fromJson({
      ...json,
      'cachedAt': _now().toIso8601String(),
    });
    if (roster == null) {
      throw const MentorMirrorException('导师名单的结构不认识');
    }
    final key = _rosterKey(yxsh);
    _rosters[key] = roster;
    await _write(key, roster.toJson());
    return roster;
  }

  /// 读导师档案存档。照片不在存档里，需要时另取 [photo]。
  MentorProfile? cachedProfile(String key) {
    final cacheKey = _profileKey(key);
    final memory = _profiles[cacheKey];
    if (memory != null) return memory;

    final raw = _preferences.getString(cacheKey);
    if (raw == null || raw.isEmpty) return null;
    final profile = _decode(raw, MentorProfile.fromJson);
    if (profile == null) {
      _preferences.remove(cacheKey);
      return null;
    }
    _profiles[cacheKey] = profile;
    return profile;
  }

  /// 重新取并解析导师档案。
  Future<MentorProfile> refreshProfile(String key) async {
    final payload = await _service.fetchProfile(key);
    final json = payload.json;
    if (json == null) {
      throw const MentorMirrorException('这位导师的档案暂时取不到');
    }
    final profile = MentorProfile.fromJson({
      ...json,
      'cachedAt': _now().toIso8601String(),
    });
    if (profile == null) {
      throw const MentorMirrorException('导师档案的结构不认识');
    }
    final cacheKey = _profileKey(key);
    _profiles[cacheKey] = profile;
    await _write(cacheKey, profile.toJson());
    await _touchProfileIndex(cacheKey);
    return profile;
  }

  /// 取照片。没有照片（或镜像返回的是首页兜底）时返回 null，不抛异常。
  Future<Uint8List?> photo(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return null;
    final cached = _photos[trimmed];
    if (cached != null) return cached;

    final bytes = await _service.fetchPhoto(trimmed);
    if (bytes == null) return null;
    _photos.remove(trimmed);
    _photos[trimmed] = bytes;
    while (_photos.length > _maxPhotos) {
      _photos.remove(_photos.keys.first);
    }
    return bytes;
  }

  /// 把刚写入的键记到索引末尾，并把总量压到上限内。
  Future<void> _touchProfileIndex(String key) async {
    final index = _profileIndex ??= _readIndex();
    index.remove(key);
    index.add(key);
    while (index.length > _maxProfileEntries) {
      final oldest = index.removeAt(0);
      await _preferences.remove(oldest);
      _profiles.remove(oldest);
    }
    try {
      await _preferences.setString(_profileIndexKey, jsonEncode(index));
    } catch (_) {
      // 索引写不进去只影响下次能回收多少条，不影响本次展示。
    }
  }

  List<String> _readIndex() {
    final raw = _preferences.getString(_profileIndexKey);
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>[];
      return [
        for (final item in decoded)
          if (item is String && item.isNotEmpty) item,
      ];
    } on FormatException {
      return <String>[];
    }
  }

  Future<void> _write(String key, Map<String, Object?> payload) async {
    try {
      await _preferences.setString(key, jsonEncode(payload));
    } catch (_) {
      // 写盘失败只影响下次冷启动能否命中缓存，本次数据照常展示。
    }
  }

  static T? _decode<T>(String raw, T? Function(Object?) parse) {
    try {
      return parse(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  static String _rosterKey(String yxsh) => '$_rosterPrefix${_token(yxsh)}';

  static String _profileKey(String key) => '$_profilePrefix${_token(key)}';

  /// 存档键的身份部分：只留字母、数字、下划线与连字符。`yxsh` 是三位数字，
  /// `key` 是四十位十六进制，两者都原样通过；异常输入压成 `_` 也不会撞键，
  /// 因为取数前已经按同样规则拒绝了非法值。
  static String _token(String value) =>
      value.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
}
