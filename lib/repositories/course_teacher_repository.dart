import 'dart:convert';

import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';
import 'repository.dart';

/// 一次「课程教师」同步的结果；用户主动同步时要把结果说清楚。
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

/// 课程号 → 任课教师 的本地对照，**按学期分桶**。
///
/// 数据来源就是**课表本身**：每次同步课表时顺手把「课程号 → 教师」记下来，
/// 不为它多花一次请求。成绩表没有教师列，靠这份对照补上。
///
/// 历史学期的课表只有用户切过去才会取到，所以成绩里出现、本地却没有的学期
/// 由 [backfill] 在**应用启动后**按 5 秒间隔逐个补齐——查成绩时直接读缓存，
/// 不必让用户干等，也不会因为"还没抓过"而看不到教师。
abstract class CourseTeacherRepository extends Repository {
  /// 存储键；清理页读的是同一份。
  static const storageKey = 'course_teacher_map';

  bool get isReady;

  bool get hasCache;

  /// 某学期某门课的教师；学期或课程号为空、查不到时返回 null。
  String? teacherOf(String semester, String courseCode);

  Future<void> restore();

  /// 同步课表后调用：记下这一学期的「课程号 → 教师」。
  ///
  /// [teachers] 来自课表页的列表表格（`ScheduleResult.courseTeachers`）——
  /// 不是课表网格里那份（那里的教师可能缺失）。
  Future<void> rememberSemester({
    required String semester,
    required Map<String, String> teachers,
  });

  /// 抓**当前（默认）学期**的课表并更新对照；用户主动操作，结果要回显。
  Future<CourseTeacherSyncResult> refreshCurrentSemester();

  /// 补齐 [semesters] 里本地还没有的学期。
  ///
  /// 每次抓课表都会把教务的「当前学期」切过去，因此**全部抓完必须切回**
  /// [currentSemester]，否则用户下次"默认学期"的请求会落到最后一个被翻出来的
  /// 老学期上。返回成功补齐的学期数；单个学期失败只跳过它，下次启动再试。
  ///
  /// [retryEmpty] 为真时，之前抓到过但一个教师都没解析出来的学期也会重抓一次
  /// （本次运行内每学期只重试一次，见实现里的 `_emptyRetried`）。
  ///
  /// [shouldStop] 每轮开始前问一次（典型用法：用户自己开始同步了就返回 true）：
  /// 它是唯一能打断这段后台流程的开关，避免和用户的操作抢"当前学期"。
  Future<int> backfill({
    required Iterable<String> semesters,
    required String currentSemester,
    Duration interval,
    bool retryEmpty,
    bool Function()? shouldStop,
  });

  /// 缓存占用（字符数），供清理页统计。
  Future<int> cacheBytes();

  /// 清掉缓存；清完下次同步课表 / 启动时会重新攒起来。
  Future<void> clearCache();
}

class LocalCourseTeacherRepository extends CourseTeacherRepository {
  LocalCourseTeacherRepository(this._service, this._storage);

  final NjustJwcService _service;
  final PreferencesService _storage;

  bool _restored = false;
  bool _filling = false;

  /// 用户主动同步当前学期时置位，让正在跑的补齐立刻让路。
  ///
  /// 两边都会改教务服务端的「当前学期」，同时跑会互相把对方切走：补齐抓回来
  /// 的课表可能是别人的学期，用户的下拉刷新也可能落到老学期上。
  bool _cancelRequested = false;

  /// 本次运行内已经重试过空映射的学期。
  ///
  /// 空映射（课表里一个教师都没解析出来）默认视为「看过这个学期了」，不再重抓；
  /// 进场补齐允许重试一次，避免首次抓取碰上会话抖动就永久没有教师。同一进程内
  /// 只重试一次，防止每次进页面都白跑一趟。
  final Set<String> _emptyRetried = <String>{};

  /// 本次运行内每个学期抓取失败的次数。
  ///
  /// 进场补齐每次进入成绩页都会触发，而教务可能根本切不到某些很老的学期
  /// （请求直接失败）。这类失败既不记缓存、也不算抓过，不设上限就会每次进页
  /// 都重新白等一遍。同一进程内每学期最多失败 [_maxAttemptsPerRun] 次，
  /// 冷启动后重新计数（下次启动仍会重试）。
  final Map<String, int> _failedAttempts = <String, int>{};

  static const _maxAttemptsPerRun = 2;

  /// 学期 → （课程号 → 教师）。
  Map<String, Map<String, String>> _bySemester = const {};

  @override
  bool get isReady => _restored;

  @override
  bool get hasCache => _bySemester.isNotEmpty;

  @override
  String? teacherOf(String semester, String courseCode) {
    final semesterKey = semester.trim();
    final code = courseCode.trim();
    if (semesterKey.isEmpty || code.isEmpty) return null;
    final teacher = _bySemester[semesterKey]?[code];
    return (teacher == null || teacher.isEmpty) ? null : teacher;
  }

  @override
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final prefs = await _storage.open();
    final raw = prefs.getString(CourseTeacherRepository.storageKey);
    if (raw == null || raw.trim().isEmpty) return;
    _bySemester = _decode(raw);
    if (_bySemester.isNotEmpty) notifyListeners();
  }

  @override
  Future<void> rememberSemester({
    required String semester,
    required Map<String, String> teachers,
  }) async {
    final semesterKey = semester.trim();
    if (semesterKey.isEmpty) return;
    await restore();
    final map = _usableTeachers(teachers);
    // 空的不覆盖：课表解析万一出岔子（教师列全空），不该把之前攒好的抹掉。
    if (map.isEmpty) return;
    final previous = _bySemester[semesterKey];
    if (previous != null && _sameMap(previous, map)) return;
    _bySemester = {..._bySemester, semesterKey: map};
    await _write();
    notifyListeners();
  }

  @override
  Future<CourseTeacherSyncResult> refreshCurrentSemester() async {
    await restore();
    // 用户主动同步：让正在跑的补齐立刻让路。这里**不复位**——由下一次
    // [backfill] 开场清除，否则补齐可能在用户请求结束后的下一轮继续切学期。
    _cancelRequested = true;
    try {
      final result = await _service.fetchSchedule();
      final teachers = _usableTeachers(result.courseTeachers);
      await rememberSemester(
        semester: result.semesterName,
        teachers: result.courseTeachers,
      );
      if (teachers.isEmpty) {
        return const CourseTeacherSyncResult(
          count: 0,
          message: '这一学期的课表里没有教师信息',
          succeeded: false,
        );
      }
      return CourseTeacherSyncResult(
        count: teachers.length,
        message: '已同步 ${teachers.length} 门课的教师',
        succeeded: true,
      );
    } catch (error) {
      return CourseTeacherSyncResult(
        count: 0,
        message: error.toString().replaceFirst('Exception: ', ''),
        succeeded: false,
      );
    }
  }

  @override
  Future<int> backfill({
    required Iterable<String> semesters,
    required String currentSemester,
    Duration interval = const Duration(seconds: 5),
    bool retryEmpty = false,
    bool Function()? shouldStop,
  }) async {
    if (_filling) return 0;
    await restore();
    _cancelRequested = false;
    final missing = <String>[];
    for (final semester in semesters) {
      final key = semester.trim();
      if (key.isEmpty) continue;
      if (!_bySemester.containsKey(key)) {
        // 已经反复抓不到：本次运行不再为它发请求。
        if ((_failedAttempts[key] ?? 0) >= _maxAttemptsPerRun) continue;
        missing.add(key);
        continue;
      }
      if (!retryEmpty) continue;
      if (_bySemester[key]!.isNotEmpty) continue;
      // 本次运行已经为它重试过一次：不再重复白跑。
      if (!_emptyRetried.add(key)) continue;
      missing.add(key);
    }
    if (missing.isEmpty) return 0;

    _filling = true;
    var filled = 0;
    var changed = false;
    try {
      for (var index = 0; index < missing.length; index++) {
        // 用户自己开始同步了：立刻让路——两边同时改教务的"当前学期"会互相打架。
        if (_cancelRequested || (shouldStop?.call() ?? false)) break;
        try {
          final result = await _service.fetchSchedule(
            semesterName: missing[index],
          );
          final map = _usableTeachers(result.courseTeachers);
          // 抓到就算「看过这个学期了」：哪怕一个教师都没解析出来也要记下来
          // （空映射），否则下次启动又会把它当成"缺的"再翻一遍——白跑一趟
          // 还反复改教务的当前学期。
          _bySemester = {..._bySemester, missing[index]: map};
          changed = true;
          _failedAttempts.remove(missing[index]);
          if (map.isNotEmpty) filled++;
        } catch (_) {
          // 失败**不落缓存**：网络抖动、会话过期这类问题不该让某个学期被永久
          // 跳过，下次启动还会重试；但本次运行内次数有限，避免每进一次成绩页
          // 都重跑一遍。
          _failedAttempts[missing[index]] =
              (_failedAttempts[missing[index]] ?? 0) + 1;
        }
        // 学期之间拉开间隔：这是在后台替用户"翻旧账"，别把教务压出问题。
        if (index != missing.length - 1) {
          await Future<void>.delayed(interval);
        }
      }
      if (changed) {
        await _write();
        notifyListeners();
      }
    } finally {
      _filling = false;
    }

    // 翻完旧学期后把教务切回用户当前学期——上面每次抓课表都改过服务端的
    // "当前学期"，不切回去，用户下一次默认学期的请求就会落到老学期上。
    final resumeSemester = currentSemester.trim();
    if (resumeSemester.isNotEmpty) {
      try {
        final result = await _service.fetchSchedule(
          semesterName: resumeSemester,
        );
        await rememberSemester(
          semester: result.semesterName,
          teachers: result.courseTeachers,
        );
      } catch (_) {
        // 切不回去也不至于报错：下次用户操作时本来就会带学期。
      }
    }
    return filled;
  }

  @override
  Future<int> cacheBytes() async {
    final prefs = await _storage.open();
    return prefs.getString(CourseTeacherRepository.storageKey)?.length ?? 0;
  }

  @override
  Future<void> clearCache() async {
    _bySemester = const {};
    final prefs = await _storage.open();
    await prefs.remove(CourseTeacherRepository.storageKey);
    notifyListeners();
  }

  /// 去掉不可用的项：课程号或教师为空的不进对照表。
  ///
  /// 「未知」这种占位（课表网格里教师缺失时的写法）也一并挡掉——把"未知"当成
  /// 教师显示出来只会让成绩页更难看。同一课程号保留第一个（解析那边已经这么
  /// 做了，这里再兜一层）。
  static Map<String, String> _usableTeachers(Map<String, String> teachers) {
    final result = <String, String>{};
    for (final entry in teachers.entries) {
      final code = entry.key.trim();
      final teacher = entry.value.trim();
      if (code.isEmpty || teacher.isEmpty || teacher == '未知') continue;
      result.putIfAbsent(code, () => teacher);
    }
    return result;
  }

  Future<void> _write() async {
    final prefs = await _storage.open();
    await prefs.setString(
      CourseTeacherRepository.storageKey,
      jsonEncode(_bySemester),
    );
  }

  bool _sameMap(Map<String, String> left, Map<String, String> right) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      if (right[entry.key] != entry.value) return false;
    }
    return true;
  }

  /// 读回存档：`{学期: {课程号: 教师}}`；写坏了当作没有缓存。
  Map<String, Map<String, String>> _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, Map<String, String>>{};
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        result[entry.key.toString()] = {
          for (final item in value.entries)
            item.key.toString(): item.value.toString(),
        };
      }
      return result;
    } on FormatException {
      return const {};
    }
  }
}
