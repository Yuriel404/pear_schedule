import 'dart:convert';

import '../models/course_location_entry.dart';
import '../models/course_location_filter.dart';
import '../models/department_ref.dart';
import '../models/teacher_course_entry.dart';
import '../models/teacher_directory.dart';
import '../models/teacher_ref.dart';
import '../services/demo_data.dart';
import '../services/demo_session.dart';
import '../services/njust_jwc_service.dart';
import '../services/teacher_directory_store_types.dart';
import 'repository.dart';

/// 拉取全校教师名单（含院系表）的回调；测试用它换掉网络。
typedef TeacherDirectoryFetcher = Future<TeacherDirectory> Function();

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

  /// 「院系编号 → 名称」表，来自教师名单页的院系下拉（实时抓取，不写死）。
  List<DepartmentRef> get departments;

  /// 院系编号 → 名称；查不到（或这次没抓到院系表）返回 null。
  String? departmentNameOf(String? code);

  /// 缓存文档占用的字符数（「存储与清理」统计用）。
  Future<int> cacheBytes();

  /// 清掉本地名单缓存：内存与磁盘一起清，清完不必重启应用。
  Future<void> clearCache();

  /// 记住某位教师所在的院系编号，并落盘。
  ///
  /// 名单下拉里没有院系，只有查过他的课表才知道（课表结果里有「教师所在院系」
  /// 列）。记下来之后，搜索同一位老师就能直接显示院系，不必再查一次。
  Future<void> rememberTeacherDepartment(String teacherId, String code);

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
    DemoSession? demoSession,
    TeacherDirectoryFetcher? fetchDirectory,
  }) : _demoSession = demoSession,
       _fetchDirectory = fetchDirectory;

  final NjustJwcService _service;
  final TeacherDirectoryStore _store;
  final DemoSession? _demoSession;

  /// 为空时走教务服务；存在则优先用它（测试替换网络）。
  final TeacherDirectoryFetcher? _fetchDirectory;

  static const int _searchResultLimit = 60;

  bool _restored = false;
  bool _ready = false;
  bool _syncing = false;
  bool _lastSyncSucceeded = false;
  String? _syncFeedback;
  DateTime? _syncedAt;
  TeacherDirectory _directory = const TeacherDirectory();

  @override
  bool get isReady => _ready;

  @override
  bool get hasCache => _directory.teachers.isNotEmpty;

  @override
  DateTime? get syncedAt => _syncedAt;

  @override
  bool get isSyncing => _syncing;

  @override
  String? get syncFeedback => _syncFeedback;

  @override
  bool get lastSyncSucceeded => _lastSyncSucceeded;

  @override
  List<TeacherRef> get teachers => List.unmodifiable(_directory.teachers);

  @override
  List<DepartmentRef> get departments =>
      List.unmodifiable(_directory.departments);

  @override
  String? departmentNameOf(String? code) => _directory.departmentNameOf(code);

  @override
  Future<void> rememberTeacherDepartment(String teacherId, String code) async {
    final cached = _directory.teachers;
    final index = cached.indexWhere((item) => item.id == teacherId);
    if (index < 0) return;
    final current = cached[index];
    if (current.departmentCode == code) return;
    final updated = List<TeacherRef>.of(cached)
      ..[index] = current.withDepartmentCode(code);
    _directory = TeacherDirectory(
      teachers: updated,
      departments: _directory.departments,
    );
    if (_demoSession?.active ?? false) {
      notifyListeners();
      return;
    }
    // 名单有 4190 条、约 170KB：只在真的补上了新信息时才落盘。
    await _store.writeDocument(_encodeDocument());
    notifyListeners();
  }

  @override
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    if (_demoSession?.active ?? false) {
      _directory = DemoData.teacherDirectory;
      _syncedAt = _demoSession!.now;
      _lastSyncSucceeded = true;
      _ready = true;
      notifyListeners();
      return;
    }
    try {
      await _readCache();
    } finally {
      // 读过缓存（包括空缓存或损坏缓存）才算准备完成；_restored 只负责防重入。
      _ready = true;
      notifyListeners();
    }
  }

  @override
  Future<int> cacheBytes() async {
    if (_demoSession?.active ?? false) return 0;
    final raw = await _store.readDocument();
    return raw?.length ?? 0;
  }

  @override
  Future<void> clearCache() async {
    _directory = const TeacherDirectory();
    _syncedAt = null;
    if (_demoSession?.active ?? false) {
      _directory = DemoData.teacherDirectory;
      _syncedAt = _demoSession!.now;
      notifyListeners();
      return;
    }
    try {
      await _store.clear();
    } catch (_) {
      // 清不掉就当没有缓存：内存已经清空，界面照常，下次同步会重写。
    }
    notifyListeners();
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
    _directory = TeacherDirectory(
      teachers: document.teachers,
      departments: document.departments,
    );
    _syncedAt = document.syncedAt;
  }

  @override
  Future<void> syncIfMissing() async {
    await restore();
    // 名单与院系表是同一个页面里一起抓的，缺哪一个都要补一次。
    // 院系表是后加的字段：老缓存只有教师、没有院系表，这里会顺带补上，
    // 用户不必手动点「同步名单」才能看到院系名。
    final complete = hasCache && _directory.departments.isNotEmpty;
    if (complete || _syncing) return;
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
      final fetched =
          await (_fetchDirectory?.call() ?? _service.fetchTeacherDirectory());
      if (fetched.teachers.isEmpty) {
        _lastSyncSucceeded = false;
        final message = '教师名单为空，可能未登录或教务页面已改版';
        _syncFeedback = manual ? message : null;
        return TeacherDirectorySyncResult(
          count: 0,
          message: message,
          succeeded: false,
        );
      }
      _directory = fetched;
      _syncedAt = DateTime.now();
      if (!(_demoSession?.active ?? false)) {
        await _store.writeDocument(_encodeDocument());
      }
      _lastSyncSucceeded = true;
      _syncFeedback = '已同步 ${fetched.teacherCount} 名教师';
      notifyListeners();
      return TeacherDirectorySyncResult(
        count: fetched.teacherCount,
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
    final cached = _directory.teachers;
    if (trimmed.isEmpty || cached.isEmpty) {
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
    return _service.fetchCourseLocationFilterOptions(
      forceRefresh: forceRefresh,
    );
  }

  String _encodeDocument() {
    return jsonEncode({
      'syncedAt': _syncedAt?.toIso8601String(),
      'teachers': [for (final teacher in _directory.teachers) teacher.toJson()],
      'departments': [
        for (final department in _directory.departments) department.toJson(),
      ],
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
      // 院系表是后加的字段：老缓存里没有，读到空就当没抓到，下次同步会补上。
      final departments = <DepartmentRef>[];
      final rawDepartments = decoded['departments'];
      if (rawDepartments is List) {
        for (final item in rawDepartments) {
          final department = DepartmentRef.fromJson(item);
          if (department != null) {
            departments.add(department);
          }
        }
      }
      if (teachers.isEmpty) return null;
      return _TeacherDirectoryDocument(
        teachers: teachers,
        departments: departments,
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
    required this.departments,
    required this.syncedAt,
  });

  final List<TeacherRef> teachers;
  final List<DepartmentRef> departments;
  final DateTime? syncedAt;
}
