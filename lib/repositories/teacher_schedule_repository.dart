import 'dart:convert';

import '../models/course_location_entry.dart';
import '../models/course_location_filter.dart';
import '../models/teacher_course_entry.dart';
import '../models/teacher_ref.dart';
import '../services/njust_jwc_service.dart';
import '../services/teacher_directory_store_types.dart';
import 'repository.dart';

/// 拉取全校教师名单的回调；测试用它换掉网络。
typedef TeacherDirectoryFetcher = Future<List<TeacherRef>> Function();

/// 一次教师名单同步的结果。
///
/// 主动同步必须回显：成功给条数，失败给原因——这是仓库里「用户主动操作」
/// 的一贯约定（见 `SemesterSyncRepository` 的同类回显）。
class TeacherDirectorySyncResult {
  const TeacherDirectorySyncResult({
    required this.count,
    required this.message,
    required this.succeeded,
  });

  final int count;
  final String message;
  final bool succeeded;
}

/// 教师名单缓存 + 两条查询通路（按教师 / 按课程名）。
///
/// 缓存策略刻意保守：**只在本地没有缓存时自动补一次**，其余交给用户手动同步。
/// 名单有 4190 条、与学期无关，全局一份；抓不到时按远程内容的契约静默处理，
/// 只有用户主动点「同步」时才把原因回显出来。
abstract class TeacherScheduleRepository extends Repository {
  /// 缓存文档是否已经读过（读过但为空也算就绪）。
  bool get isReady;

  /// 是否已经有一份可用名单。
  bool get hasCache;

  DateTime? get syncedAt;

  /// 是否正在同步（用于按钮 loading 态，天然防重复提交）。
  bool get isSyncing;

  /// 最近一次同步的回显文案；自动同步失败时不产生文案。
  String? get syncFeedback;

  bool get lastSyncSucceeded;

  List<TeacherRef> get teachers;

  Future<void> restore();

  /// 首次使用时自动补一次缓存；失败静默。
  Future<void> syncIfMissing();

  /// 用户主动同步；结果要回显给界面。
  Future<TeacherDirectorySyncResult> syncDirectory();

  /// 本地检索教师（按姓名匹配；教务下拉只给姓名与内部编号，没有工号）。
  List<TeacherRef> searchTeachers(String keyword, {int limit});

  Future<List<TeacherCourseEntry>> fetchTeacherSchedule({
    required String semesterName,
    required String teacherId,
  });

  Future<List<CourseLocationEntry>> fetchCourseLocations({
    required String semesterName,
    required String keyword,
    required CourseLocationFilters filters,
  });

  /// 高级搜索的下拉选项（院系 / 课程属性）；由服务层缓存，这里只做转发。
  Future<CourseLocationFilterOptions> fetchCourseLocationFilterOptions({
    bool forceRefresh,
  });
}

class LocalTeacherScheduleRepository extends TeacherScheduleRepository {
  LocalTeacherScheduleRepository(
    this._service,
    this._store, {
    TeacherDirectoryFetcher? fetchDirectory,
  }) : _fetchDirectory = fetchDirectory;

  final NjustJwcService _service;
  final TeacherDirectoryStore _store;

  /// 为空时走教务服务；存在则优先用它（测试替换网络）。
  final TeacherDirectoryFetcher? _fetchDirectory;

  static const int _searchResultLimit = 60;

  bool _restored = false;
  bool _syncing = false;
  bool _lastSyncSucceeded = false;
  String? _syncFeedback;
  DateTime? _syncedAt;
  List<TeacherRef>? _teachers;

  @override
  bool get isReady => _restored;

  @override
  bool get hasCache => _teachers != null && _teachers!.isNotEmpty;

  @override
  DateTime? get syncedAt => _syncedAt;

  @override
  bool get isSyncing => _syncing;

  @override
  String? get syncFeedback => _syncFeedback;

  @override
  bool get lastSyncSucceeded => _lastSyncSucceeded;

  @override
  List<TeacherRef> get teachers =>
      _teachers == null ? const [] : List.unmodifiable(_teachers!);

  @override
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    await _readCache();
  }

  Future<void> _readCache() async {
    final raw = await _store.readDocument();
    if (raw == null || raw.trim().isEmpty) {
      return;
    }
    final document = _decodeDocument(raw);
    // 读不出来（写坏了）或里面一条都没有：都等价于没有缓存。
    // 顺手把这份垃圾删掉，否则下次启动还要再读一遍废文件。
    if (document == null || document.teachers.isEmpty) {
      await _store.clear();
      return;
    }
    _teachers = document.teachers;
    _syncedAt = document.syncedAt;
    notifyListeners();
  }

  @override
  Future<void> syncIfMissing() async {
    await restore();
    if (hasCache || _syncing) return;
    // 自动路径：与公告 / 校历同一套契约，失败不打扰用户。
    await _runSync(manual: false);
  }

  @override
  Future<TeacherDirectorySyncResult> syncDirectory() async {
    await restore();
    if (_syncing) {
      return const TeacherDirectorySyncResult(
        count: 0,
        message: '正在同步教师名单，请稍候',
        succeeded: false,
      );
    }
    return _runSync(manual: true);
  }

  Future<TeacherDirectorySyncResult> _runSync({required bool manual}) async {
    _syncing = true;
    _syncFeedback = manual ? '正在同步教师名单…' : null;
    notifyListeners();

    try {
      final fetched = await (_fetchDirectory?.call() ??
          _service.fetchTeacherDirectory());
      if (fetched.isEmpty) {
        _lastSyncSucceeded = false;
        final message = '教师名单为空，可能未登录或教务页面已改版';
        _syncFeedback = manual ? message : null;
        return TeacherDirectorySyncResult(
          count: 0,
          message: message,
          succeeded: false,
        );
      }
      _teachers = fetched;
      _syncedAt = DateTime.now();
      await _store.writeDocument(_encodeDocument());
      _lastSyncSucceeded = true;
      _syncFeedback = '已同步 ${fetched.length} 名教师';
      notifyListeners();
      return TeacherDirectorySyncResult(
        count: fetched.length,
        message: _syncFeedback!,
        succeeded: true,
      );
    } catch (error) {
      _lastSyncSucceeded = false;
      final reason = _describeError(error);
      _syncFeedback = manual ? reason : null;
      return TeacherDirectorySyncResult(
        count: 0,
        message: reason,
        succeeded: false,
      );
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  @override
  List<TeacherRef> searchTeachers(
    String keyword, {
    int limit = _searchResultLimit,
  }) {
    final trimmed = keyword.trim();
    final cached = _teachers;
    if (trimmed.isEmpty || cached == null) {
      return const [];
    }
    final matches = <TeacherRef>[];
    for (final teacher in cached) {
      if (!teacher.matches(trimmed)) continue;
      matches.add(teacher);
      if (matches.length >= limit) break;
    }
    // 同名 / 同前缀的结果很多，把「以关键词开头」的排在前面更符合直觉。
    matches.sort((left, right) {
      final leftStartsWith = left.name.startsWith(trimmed) ? 0 : 1;
      final rightStartsWith = right.name.startsWith(trimmed) ? 0 : 1;
      final startsWithCompare = leftStartsWith.compareTo(rightStartsWith);
      if (startsWithCompare != 0) return startsWithCompare;
      final lengthCompare = left.name.length.compareTo(right.name.length);
      if (lengthCompare != 0) return lengthCompare;
      return left.name.compareTo(right.name);
    });
    return matches;
  }

  @override
  Future<List<TeacherCourseEntry>> fetchTeacherSchedule({
    required String semesterName,
    required String teacherId,
  }) {
    return _service.fetchTeacherSchedule(
      semesterName: semesterName,
      teacherId: teacherId,
    );
  }

  @override
  Future<List<CourseLocationEntry>> fetchCourseLocations({
    required String semesterName,
    required String keyword,
    required CourseLocationFilters filters,
  }) {
    return _service.fetchCourseLocations(
      semesterName: semesterName,
      keyword: keyword,
      filters: filters,
    );
  }

  @override
  Future<CourseLocationFilterOptions> fetchCourseLocationFilterOptions({
    bool forceRefresh = false,
  }) {
    return _service.fetchCourseLocationFilterOptions(forceRefresh: forceRefresh);
  }

  String _encodeDocument() {
    return jsonEncode({
      'syncedAt': _syncedAt?.toIso8601String(),
      'teachers': [for (final teacher in _teachers ?? const []) teacher.toJson()],
    });
  }

  _TeacherDirectoryDocument? _decodeDocument(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final rawTeachers = decoded['teachers'];
      if (rawTeachers is! List) return null;
      final teachers = <TeacherRef>[];
      for (final item in rawTeachers) {
        final teacher = TeacherRef.fromJson(item);
        if (teacher != null) {
          teachers.add(teacher);
        }
      }
      if (teachers.isEmpty) return null;
      return _TeacherDirectoryDocument(
        teachers: teachers,
        syncedAt: DateTime.tryParse(decoded['syncedAt']?.toString() ?? ''),
      );
    } on FormatException {
      // 存档写坏了不要让用户卡住：当作没缓存，下次同步会重写。
      return null;
    }
  }

  /// 把会话失效 / 未登录这类最常见的失败翻译成用户看得懂的一句话。
  String _describeError(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '');
    if (message.contains('SessionExpiredException') ||
        message.contains('会话已失效') ||
        message.contains('未登录')) {
      return '会话已失效，请重新登录教务系统';
    }
    return message;
  }
}

class _TeacherDirectoryDocument {
  const _TeacherDirectoryDocument({
    required this.teachers,
    required this.syncedAt,
  });

  final List<TeacherRef> teachers;
  final DateTime? syncedAt;
}
