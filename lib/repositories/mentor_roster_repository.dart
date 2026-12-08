import 'dart:convert';

import '../models/mentor_roster.dart';
import '../services/mentor_roster_service.dart';
import '../services/preferences_service.dart';

/// 取一个页面完整 HTML 的函数。默认实现是隐藏网页视图（见
/// `widgets/mentor_web_bridge.dart`），测试里换成读取夹具。
typedef MentorHtmlFetcher =
    Future<String> Function(String url, {required List<String> readyMarkers});

/// 学院名单与导师档案的缓存层。
///
/// 分工：[MentorRosterService] 只解析 HTML，本类负责「取页面、存多久、要不要
/// 重取」。抓取失败把异常原样抛出，由页面决定回落到旧存档还是显示错误。
///
/// 存档分两种粒度：名单按学院（一次取一整页），档案按导师。档案的条数会随
/// 用户浏览无界增长，所以用一份索引键控制上限，超出后从最旧的开始删。
class MentorRosterRepository {
  MentorRosterRepository(
    this._preferences,
    this._fetch, {
    MentorRosterService service = const MentorRosterService(),
    DateTime Function()? now,
  }) : _service = service,
       _now = now ?? DateTime.now;

  /// 缓存有效期。名单一年只变动几次，七天足够及时。
  static const Duration cacheTtl = Duration(days: 7);

  /// 存档键前缀。**不要改**：改了等于让已装用户的缓存全部失效。
  static const String _rosterPrefix = 'mentor_roster_v1_';
  static const String _profilePrefix = 'mentor_profile_v1_';
  static const String _profileIndexKey = 'mentor_profile_index_v1';

  /// 档案缓存条数上限。单份约 2 到 4 KB，按此上限最多占几百 KB。
  static const int _maxProfileEntries = 120;

  /// 名单页「内容真的到了」的判定片段：导师详情链接的路径。
  static const List<String> rosterMarkers = ['TutorInfo.aspx'];

  /// 档案页的判定片段：档案表里的字段标签。
  static const List<String> profileMarkers = ['导师类别', '指导学科'];

  final PreferencesService _preferences;
  final MentorHtmlFetcher _fetch;
  final MentorRosterService _service;
  final DateTime Function() _now;

  final Map<String, MentorRoster> _rosters = <String, MentorRoster>{};
  final Map<String, MentorProfile> _profiles = <String, MentorProfile>{};
  List<String>? _profileIndex;

  /// 这份数据是否还在有效期内。
  ///
  /// 抓取时间晚于当前时间（设备时钟被回拨）按「新鲜」处理：否则用户会被永久
  /// 卡在旧数据上，每进一次页面都重取。
  bool isFresh(DateTime fetchedAt) =>
      _now().difference(fetchedAt) < cacheTtl;

  /// 读学院名单存档。没有存档、存档损坏都返回 null。
  MentorRoster? cachedRoster(String url) {
    final key = _rosterKey(url);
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
  Future<MentorRoster> refreshRoster(String url) async {
    final pageUrl = Uri.parse(url.trim());
    final html = await _fetch(url.trim(), readyMarkers: rosterMarkers);
    final disciplines = _service.parseRoster(html, pageUrl: pageUrl);
    final roster = MentorRoster(disciplines: disciplines, fetchedAt: _now());
    _rosters[_rosterKey(url)] = roster;
    await _write(_rosterKey(url), roster.toJson());
    return roster;
  }

  /// 读导师档案存档。
  MentorProfile? cachedProfile(String url) {
    final key = _profileKey(url);
    final memory = _profiles[key];
    if (memory != null) return memory;

    final raw = _preferences.getString(key);
    if (raw == null || raw.isEmpty) return null;
    final profile = _decode(raw, MentorProfile.fromJson);
    if (profile == null) {
      _preferences.remove(key);
      return null;
    }
    _profiles[key] = profile;
    return profile;
  }

  /// 重新取并解析导师档案。
  Future<MentorProfile> refreshProfile(String url) async {
    final html = await _fetch(url.trim(), readyMarkers: profileMarkers);
    final profile = _service.parseProfile(html, fetchedAt: _now());
    final key = _profileKey(url);
    _profiles[key] = profile;
    await _write(key, profile.toJson());
    await _touchProfileIndex(key);
    return profile;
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

  static String _rosterKey(String url) =>
      '$_rosterPrefix${_tokenFor(url, 'yxsh')}';

  static String _profileKey(String url) =>
      '$_profilePrefix${_tokenFor(url, 'dsbh')}';

  /// 存档键的身份部分：优先用官方参数（学院的 `yxsh`、导师的 `dsbh`），
  /// 取不到时退回整条地址的哈希，保证同一地址永远落到同一个键。
  static String _tokenFor(String url, String parameter) {
    final trimmed = url.trim();
    final raw = Uri.tryParse(trimmed)?.queryParameters[parameter]?.trim();
    final value = (raw == null || raw.isEmpty) ? _fnv1a(trimmed) : raw;
    return value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  }

  static String _fnv1a(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }
}
