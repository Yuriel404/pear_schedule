import 'dart:convert';

import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';
import 'repository.dart';

/// 一次「课程号 → 教师」同步的结果；用户主动同步时要把结果说清楚。
class CourseTeacherSyncResult {
  const CourseTeacherSyncResult({
    required this.count,
    required this.message,
    required this.succeeded,
  });

  final int count;
  final String message;
  final bool succeeded;
}

/// 课程号 → 任课教师 的本地对照表。
///
/// 成绩表里没有教师列，选课列表页（`xskb/xskb_list.do`）里有。抓一次之后
/// **固化在本地**，页面直接用，不为同一份数据反复请求——除非用户主动
/// 「重新同步」，或把这份缓存清理掉（清理后下次会自动重新抓一次）。
abstract class CourseTeacherRepository extends Repository {
  /// 存储键；清理页与服务层读的是同一份。
  static const storageKey = 'course_teacher_map';

  bool get isReady;

  bool get hasCache;

  Map<String, String> get teacherByCourseCode;

  Future<void> restore();

  /// 没有缓存时自动补一次；失败静默（与公告 / 校历同一套契约）。
  Future<void> syncIfMissing();

  /// 用户主动重新同步：结果要回显。
  Future<CourseTeacherSyncResult> sync();

  /// 缓存占用（字符数），供清理页统计。
  Future<int> cacheBytes();

  /// 清掉缓存；清完下次会自动重新抓。
  Future<void> clearCache();

  /// 查某门课的教师；课程号为空或查不到时返回 null。
  String? teacherOf(String courseCode);
}

class LocalCourseTeacherRepository extends CourseTeacherRepository {
  LocalCourseTeacherRepository(this._service, this._storage);

  final NjustJwcService _service;
  final PreferencesService _storage;

  bool _restored = false;
  bool _syncing = false;
  Map<String, String> _teachers = const {};

  @override
  bool get isReady => _restored;

  @override
  bool get hasCache => _teachers.isNotEmpty;

  @override
  Map<String, String> get teacherByCourseCode => Map.unmodifiable(_teachers);

  @override
  String? teacherOf(String courseCode) {
    final code = courseCode.trim();
    if (code.isEmpty) return null;
    final teacher = _teachers[code];
    return (teacher == null || teacher.isEmpty) ? null : teacher;
  }

  @override
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final prefs = await _storage.open();
    final raw = prefs.getString(CourseTeacherRepository.storageKey);
    if (raw == null || raw.trim().isEmpty) return;
    _teachers = _decode(raw);
    if (_teachers.isNotEmpty) notifyListeners();
  }

  @override
  Future<void> syncIfMissing() async {
    await restore();
    if (hasCache || _syncing) return;
    await _runSync(manual: false);
  }

  @override
  Future<CourseTeacherSyncResult> sync() async {
    await restore();
    if (_syncing) {
      return const CourseTeacherSyncResult(
        count: 0,
        message: '正在同步课程教师，请稍候',
        succeeded: false,
      );
    }
    return _runSync(manual: true);
  }

  Future<CourseTeacherSyncResult> _runSync({required bool manual}) async {
    _syncing = true;
    notifyListeners();
    try {
      final fetched = await _service.fetchCourseTeacherMap();
      if (fetched.isEmpty) {
        return const CourseTeacherSyncResult(
          count: 0,
          message: '没有取到课程教师信息（可能未登录或教务页面已改版）',
          succeeded: false,
        );
      }
      _teachers = fetched;
      await _write();
      notifyListeners();
      return CourseTeacherSyncResult(
        count: fetched.length,
        message: '已同步 ${fetched.length} 门课的教师',
        succeeded: true,
      );
    } catch (error) {
      return CourseTeacherSyncResult(
        count: 0,
        message: error.toString().replaceFirst('Exception: ', ''),
        succeeded: false,
      );
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  @override
  Future<int> cacheBytes() async {
    final prefs = await _storage.open();
    return prefs.getString(CourseTeacherRepository.storageKey)?.length ?? 0;
  }

  @override
  Future<void> clearCache() async {
    _teachers = const {};
    final prefs = await _storage.open();
    await prefs.remove(CourseTeacherRepository.storageKey);
    notifyListeners();
  }

  Future<void> _write() async {
    final prefs = await _storage.open();
    await prefs.setString(
      CourseTeacherRepository.storageKey,
      jsonEncode(_teachers),
    );
  }

  /// 读回存档；写坏了当作没有缓存（下次会自动重新抓），不让用户看到解析异常。
  Map<String, String> _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return {
        for (final entry in decoded.entries)
          entry.key.toString(): entry.value.toString(),
      };
    } on FormatException {
      return const {};
    }
  }
}
