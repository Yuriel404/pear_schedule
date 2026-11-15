import 'repository.dart';
import 'dart:convert';
import '../models/course_adjustment.dart';
import '../models/course_block_data.dart';
import '../services/demo_data.dart';
import '../services/demo_session.dart';
import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';

abstract class ScheduleRepository extends Repository {
  List<CourseBlockData> get scheduleCourses;
  List<CourseBlockData> get customCourses;
  List<CourseBlockData> get onlineCourses;
  List<String> get semesterNames;

  /// 当前学期「课程号 → 教师」；来自课表页的列表表格。
  ///
  /// 只在内存里：它由 CourseTeacherRepository 落盘，这里只是让同步流程
  /// 拿到刚抓回来的那份，顺手记进对照表。
  Map<String, String> get courseTeachers;
  String? get studentName;
  String? get semesterName;
  String? get lastError;
  bool get isRefreshing;
  bool get hasLiveData;
  bool get hasScheduleCache;
  bool get hasCustomCourses;
  Future<void> restore();

  /// 把“按学号分档”的本地存档切换 / 对齐到 [studentId]。
  ///
  /// 这是备注存档与自定义课程唯一的分档入口：实现只能依据登录流程传入的、
  /// 已通过认证的学号来决定读写命名空间，绝不接受界面或调用方任意指定的
  /// 命名空间，从而保证不同学号之间的数据互不可见、互不覆盖。
  Future<void> useAccount(String studentId);

  Future<void> clearRemoteState();

  /// [jitter] 默认 false：课表请求大多是用户点出来的（登录、切学期、手动刷新），
  /// 不该人为延后；只有后台静默错峰会显式传 true。
  Future<void> refresh({String? semesterName, bool jitter = false});
  Future<void> addCustomCourse(CourseBlockData course);
  Future<void> updateCustomCourse(CourseBlockData course);
  Future<CourseBlockData> updateCourseNote(
    CourseBlockData course, {
    required String note,
    Set<int>? weeks,
    Set<int>? clearWeeks,
  });
  Future<void> deleteCustomCourse(String id);

  /// 某门课的全部本地调整（按课程键匹配，跨刷新稳定）。
  List<CourseAdjustment> adjustmentsFor(CourseBlockData course);

  /// 新增或更新一条本地调整（按 id 匹配）。
  Future<void> upsertAdjustment(CourseAdjustment adjustment);

  /// 删除一条本地调整。
  Future<void> removeAdjustment(String id);

  /// 清空某门课的全部本地调整（还原为教务原值）。
  Future<void> clearAdjustments(CourseBlockData course);

  /// 教务原始数据（未套用本地调整）；用于详情页的原值对照。
  CourseBlockData? originalCourseOf(CourseBlockData course);

  /// 教务课程的本地整体编辑（与自定义课程共用同一编辑器）。
  ///
  /// key 为教务课程 id（身份键），value 为编辑后的完整课程；重同步后按身份键
  /// 重新套用，因此教务没改这门课时编辑结果一直有效。
  Future<void> upsertCourseOverride(CourseBlockData course);

  /// 移除某门教务课程的本地整体编辑（还原为教务原值；备注保留）。
  Future<void> removeCourseOverride(CourseBlockData course);

  /// 某门教务课程的本地整体编辑（无则 null）。
  CourseBlockData? courseOverrideOf(CourseBlockData course);
}

class LocalScheduleRepository extends ScheduleRepository {
  @override
  List<CourseBlockData> get customCourses => List.unmodifiable(_customCourses);

  @override
  List<CourseBlockData> get onlineCourses => List.unmodifiable(_onlineCourses);

  @override
  List<String> get semesterNames => List.unmodifiable(_semesterNames);

  @override
  Map<String, String> get courseTeachers => Map.unmodifiable(_courseTeachers);

  @override
  String? get studentName => _studentName;

  @override
  String? get semesterName => _semesterName;

  @override
  String? get lastError => _lastError;

  @override
  bool get isRefreshing => _isRefreshing;

  LocalScheduleRepository(
    this._service,
    this._storage, {
    DemoSession? demoSession,
    String? Function()? accountKeyProvider,
  }) : _demoSession = demoSession,
       _accountKeyProvider = accountKeyProvider;
  final NjustJwcService _service;
  final PreferencesService _storage;
  final DemoSession? _demoSession;

  /// 当前学号的来源（由账号仓库注入），用于冷启动时定位到正确的分档。
  ///
  /// 只在 [restore] 中读取；登录之后的切换一律走 [useAccount]。
  final String? Function()? _accountKeyProvider;

  bool _isRefreshing = false;
  String? _lastError;
  String? _semesterName;
  String? _studentName;
  List<String> _semesterNames = const [];
  List<CourseBlockData> _onlineCourses = const [];
  Map<String, String> _courseTeachers = const {};
  List<CourseBlockData> _customCourses = const [];

  /// 当前存档归属的学号（即分档命名空间）。
  ///
  /// null 表示本机尚未确定过账号（首次安装、从未登录）：此时读写落在旧版本的
  /// 全局键上，作为“尚未归属”的暂存区；一旦登录成功，[useAccount] 会把其中
  /// 的内容整体归入该学号并清掉全局键。
  String? _accountKey;

  /// 用户手写备注的独立存档：key 为课程身份指纹，value 为该课的备注。
  ///
  /// 备注是用户自己的产出，价值高于随时可重拉的课表；因此它不跟着
  /// [_onlineCourses] 一起被清空，而是单存一份，并且**按学号分档**存放。
  /// 这样换账号、清远程缓存、退出登录后重新登录，备注都能按学号原样恢复，
  /// 且不会读到别的学号的备注。
  Map<String, _CourseNote> _courseNotes = <String, _CourseNote>{};

  /// 本地调整的独立存档：key 为课程键（见 courseKeyOf），value 为该课的全部调整。
  ///
  /// 与备注存档一样按学号分档、不随 clearRemoteState 清空；键刻意**不含**地点与
  /// 节次（见课程键定义），这样即便教务后来真的改了时间/地点，调整也不会失联。
  Map<String, List<CourseAdjustment>> _courseAdjustments =
      <String, List<CourseAdjustment>>{};

  /// 教务课程「整体编辑」的存档：key 为教务课程 id（身份键），value 为编辑后的课程。
  ///
  /// 与自定义课程共用同一个编辑器；教务课程不可改写本体，这里保存一份覆盖，
  /// 在 [scheduleCourses] 合并时替换原课程。按学号分档、不随 clearRemoteState
  /// 清空——与备注同理：这是用户自己的产出，教务重拉后仍按身份键生效。
  Map<String, CourseBlockData> _courseOverrides = <String, CourseBlockData>{};
  @override
  List<CourseBlockData> get scheduleCourses {
    final merged = [
      // 先套用「整体编辑」覆盖：教务课程在界面上呈现的就是用户编辑后的形态。
      ..._onlineCourses.map((course) => _courseOverrides[course.id] ?? course),
      ...customCourses,
    ]..sort(_compareScheduleCourses);
    return List.unmodifiable(merged);
  }

  @override
  bool get hasLiveData => _onlineCourses.isNotEmpty;
  @override
  bool get hasScheduleCache => scheduleCourses.isNotEmpty;
  @override
  bool get hasCustomCourses => _customCourses.isNotEmpty;
  @override
  Future<void> restore() async {
    if (_demoSession?.active ?? false) {
      _applyDemoData();
      return;
    }
    final prefs = await _storage.open();
    _accountKey = _nonEmpty(_accountKeyProvider?.call());

    // 先读当前学号的分档；学号未知时会落到全局键（旧数据 / 尚未归属的暂存区）。
    _customCourses = _decodeCourses(prefs.getString(_customCoursesKey));
    _courseNotes = _decodeNotes(prefs.getString(_courseNotesKey));
    _courseAdjustments = _decodeAdjustments(
      prefs.getString(_courseAdjustmentsKey),
    );
    _courseOverrides = _decodeOverrides(prefs.getString(_courseOverridesKey));

    // 一次性迁移：旧版本把自定义课程与备注存在不区分学号的全局键里。一旦能确定
    // 学号，就把它们归入该学号并删除全局键，避免以后切到别的学号时读到别人的数据。
    if (_accountKey != null) {
      await _migrateLegacyArchive(prefs);
    }

    _onlineCourses = _decodeCourses(prefs.getString(_onlineCoursesKey));
    _semesterName = prefs.getString(semesterStorageKey);
    _semesterNames = _decodeStringList(prefs.getString(_semesterNamesKey));
    _studentName = prefs.getString(_studentNameKey);
    // 旧版本把备注直接写在课表里，第一次升级后把它们补进备注存档，
    // 之后即使远程课表被清空，备注也不会跟着丢。
    if (_backfillNotesFromCourses()) {
      await _persistNotes();
    }
    notifyListeners();
  }

  @override
  Future<void> useAccount(String studentId) async {
    final next = studentId.trim();
    if (next.isEmpty) return;
    if (_demoSession?.active ?? false) {
      _accountKey = next;
      _customCourses = const [];
      _courseNotes = <String, _CourseNote>{};
      _courseAdjustments = <String, List<CourseAdjustment>>{};
      _courseOverrides = <String, CourseBlockData>{};
      notifyListeners();
      return;
    }
    final current = _accountKey;
    if (current == next) return;

    final prefs = await _storage.open();
    if (current == null) {
      // 首次归属：把当前内存里的内容（可能来自旧版本的全局键，也可能是登录前
      // 新增的自定义课程）整体归到该学号，而不是丢弃。
      _accountKey = next;
      await _persistCustomCourses();
      await _persistNotes();
      await _persistAdjustments();
      await prefs.remove(_legacyCustomCoursesKey);
      await prefs.remove(_legacyCourseNotesKey);
      // 本地调整没有旧版本全局键，但未归属阶段可能已写到全局键上，这里一并归档。
      await prefs.remove(_courseAdjustmentsBaseKey);
      notifyListeners();
      return;
    }

    // 换学号：旧学号的数据已经落在各自的分档里，这里只载入新学号的，
    // 因此不会读到上一个学号的备注与自定义课程。
    _accountKey = next;
    _customCourses = _decodeCourses(prefs.getString(_customCoursesKey));
    _courseNotes = _decodeNotes(prefs.getString(_courseNotesKey));
    _courseAdjustments = _decodeAdjustments(
      prefs.getString(_courseAdjustmentsKey),
    );
    _courseOverrides = _decodeOverrides(prefs.getString(_courseOverridesKey));
    notifyListeners();
  }

  /// 把旧版本存在全局键里的自定义课程与备注归入当前学号，并删除全局键。
  ///
  /// 迁移是有意“一次性消费”的：只要成功归入某个学号，全局键就会被删除，
  /// 以免之后切到别的学号时又把这份数据当成自己的读出来。
  Future<void> _migrateLegacyArchive(PreferencesService prefs) async {
    final legacyCourses = prefs.getString(_legacyCustomCoursesKey);
    if (legacyCourses != null) {
      // 分档里已有数据时以分档为准，避免用全局数据覆盖当前学号的内容。
      if (prefs.getString(_customCoursesKey) == null) {
        _customCourses = _decodeCourses(legacyCourses);
        await _persistCustomCourses();
      }
      await prefs.remove(_legacyCustomCoursesKey);
    }
    final legacyNotes = prefs.getString(_legacyCourseNotesKey);
    if (legacyNotes != null) {
      if (prefs.getString(_courseNotesKey) == null) {
        _courseNotes = _decodeNotes(legacyNotes);
        await _persistNotes();
      }
      await prefs.remove(_legacyCourseNotesKey);
    }
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// 清空“属于某个账号”的远程课表缓存（换账号 / 换学期时调用）。
  ///
  /// 只清在线课程与学期信息；备注存档与自定义课程属于用户自己的内容，
  /// 不在清除范围内，换回账号后仍可原样恢复。
  @override
  Future<void> clearRemoteState() async {
    _clearRemoteState();
    _lastError = null;
    if (!(_demoSession?.active ?? false)) {
      await _persistOnlineState();
    }
    notifyListeners();
  }

  @override
  Future<void> refresh({String? semesterName, bool jitter = false}) async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    _lastError = null;
    notifyListeners();
    try {
      await _refreshRemoteData(requestedTerm: semesterName, jitter: jitter);
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  static const _onlineCoursesKey = 'online_courses';

  /// 未分档阶段（或旧版本）使用的全局键，仅作为一次性迁移的来源。
  static const _legacyCustomCoursesKey = 'custom_courses';
  static const _legacyCourseNotesKey = 'course_notes';
  static const _courseAdjustmentsBaseKey = 'course_adjustments';
  static const _courseOverridesBaseKey = 'course_overrides';

  /// 当前学期名的本地缓存键。
  ///
  /// **公开**是为了让后台同步在无界面的 isolate 里直接读出"当前学期"
  /// （判断哪些成绩属于本学期），不必为了拿学期名再多打一次教务处。
  static const semesterStorageKey = 'semester_name';
  static const _semesterNamesKey = 'semester_names';
  static const _studentNameKey = 'student_name';

  /// 按学号分档后的存储键：`<base>::<学号>`。
  ///
  /// [studentId] 为空时退回全局键，只可能发生在尚未确定账号的阶段。
  String _scopedKey(String base) {
    final studentId = _accountKey;
    return (studentId == null || studentId.isEmpty)
        ? base
        : '$base::$studentId';
  }

  String get _customCoursesKey => _scopedKey(_legacyCustomCoursesKey);
  String get _courseNotesKey => _scopedKey(_legacyCourseNotesKey);
  String get _courseAdjustmentsKey => _scopedKey(_courseAdjustmentsBaseKey);
  String get _courseOverridesKey => _scopedKey(_courseOverridesBaseKey);
  @override
  Future<void> addCustomCourse(CourseBlockData course) async {
    _customCourses = [
      ...customCourses,
      course.copyWith(id: _createLocalId(), source: CourseDataSource.custom),
    ];
    await _persistCustomCourses();
    notifyListeners();
  }

  @override
  Future<void> updateCustomCourse(CourseBlockData course) async {
    _customCourses = _customCourses
        .map(
          (item) => item.id == course.id
              ? course.copyWith(source: CourseDataSource.custom)
              : item,
        )
        .toList();
    await _persistCustomCourses();
    notifyListeners();
  }

  @override
  Future<CourseBlockData> updateCourseNote(
    CourseBlockData course, {
    required String note,
    Set<int>? weeks,
    Set<int>? clearWeeks,
  }) async {
    final trimmedNote = note.trim();

    // weeks 为空表示「全学期」：写入共用备注；
    // 有 weeks 时只把这些周次设成该备注，其它周次不受影响。
    // clearWeeks 用于清掉这组备注原来覆盖的周次，避免改小范围后残留。
    CourseBlockData apply(CourseBlockData stored) {
      final next = Map<int, String>.from(stored.weekNotes);
      for (final week in clearWeeks ?? const <int>{}) {
        next.remove(week);
      }
      if (weeks == null) {
        return stored.copyWith(note: trimmedNote, weekNotes: next);
      }
      for (final week in weeks) {
        if (trimmedNote.isEmpty) {
          next.remove(week);
        } else {
          next[week] = trimmedNote;
        }
      }
      return stored.copyWith(weekNotes: next);
    }

    late CourseBlockData updatedCourse;
    if (course.source == CourseDataSource.custom) {
      updatedCourse = course;
      _customCourses = _customCourses.map((item) {
        if (item.id != course.id) return item;
        updatedCourse = apply(item);
        return updatedCourse;
      }).toList();
      await _persistCustomCourses();
    } else {
      updatedCourse = course;
      _onlineCourses = _onlineCourses.map((item) {
        if (!_sameCourseIdentity(item, course)) return item;
        updatedCourse = apply(item);
        return updatedCourse;
      }).toList();
      await _persistOnlineState();
      // 远程课程的备注另存一份，避免之后清远程缓存时被一起丢掉。
      _rememberNote(updatedCourse);
      await _persistNotes();
    }

    notifyListeners();
    return updatedCourse;
  }

  @override
  Future<void> deleteCustomCourse(String id) async {
    _customCourses = _customCourses.where((course) => course.id != id).toList();
    await _persistCustomCourses();
    notifyListeners();
  }

  @override
  List<CourseAdjustment> adjustmentsFor(CourseBlockData course) {
    return List.unmodifiable(
      _courseAdjustments[courseKeyOf(course)] ?? const [],
    );
  }

  @override
  Future<void> upsertAdjustment(CourseAdjustment adjustment) async {
    final list = [...?_courseAdjustments[adjustment.courseKey]];
    final index = list.indexWhere((item) => item.id == adjustment.id);
    if (index >= 0) {
      list[index] = adjustment;
    } else {
      list.add(adjustment);
    }
    _courseAdjustments[adjustment.courseKey] = list;
    await _persistAdjustments();
    notifyListeners();
  }

  @override
  Future<void> removeAdjustment(String id) async {
    var changed = false;
    _courseAdjustments = _courseAdjustments.map((key, list) {
      final kept = list.where((item) => item.id != id).toList();
      if (kept.length == list.length) return MapEntry(key, list);
      changed = true;
      return MapEntry(key, kept);
    });
    if (!changed) return;
    await _persistAdjustments();
    notifyListeners();
  }

  @override
  Future<void> clearAdjustments(CourseBlockData course) async {
    final key = courseKeyOf(course);
    if (!_courseAdjustments.containsKey(key)) return;
    _courseAdjustments.remove(key);
    await _persistAdjustments();
    notifyListeners();
  }

  @override
  CourseBlockData? originalCourseOf(CourseBlockData course) {
    if (course.source != CourseDataSource.remote) return null;
    for (final item in _onlineCourses) {
      if (item.id == course.id) return item;
    }
    return null;
  }

  @override
  Future<void> upsertCourseOverride(CourseBlockData course) async {
    // 统一编辑器保存的是「自定义课程」形态的数据；落到教务课程上时要保留教务
    // 身份：source 不变（备注 / 调整链路依赖它）、id 不变（重同步后按身份键命中）。
    // 备注（含按周备注）以编辑结果为准：编辑器是备注的唯一编辑入口。
    final stored = course.copyWith(
      id: course.id,
      source: CourseDataSource.remote,
    );
    _courseOverrides[course.id] = stored;
    // 备注（含按周备注）另存一份：少这一步，清远程缓存或重新同步后
    // 用统一编辑器写的备注会跟着在线课表一起消失。removeCourseOverride
    // 走的是同一条路（见下方），两边保持一致。
    _rememberNote(stored);
    await _persistNotes();
    await _persistOverrides();
    notifyListeners();
  }

  @override
  Future<void> removeCourseOverride(CourseBlockData course) async {
    final override = _courseOverrides[course.id];
    if (override == null) return;
    // 备注是用户自己的产出：还原整体编辑时把它留在课程上，不跟着覆盖一起消失。
    for (var index = 0; index < _onlineCourses.length; index++) {
      final item = _onlineCourses[index];
      if (item.id != course.id) continue;
      final restored = item.copyWith(
        note: override.note,
        weekNotes: override.weekNotes,
      );
      _onlineCourses[index] = restored;
      _rememberNote(restored);
      await _persistNotes();
      break;
    }
    _courseOverrides.remove(course.id);
    await _persistOverrides();
    notifyListeners();
  }

  @override
  CourseBlockData? courseOverrideOf(CourseBlockData course) {
    return _courseOverrides[course.id];
  }

  Map<String, CourseBlockData> _decodeOverrides(String? raw) {
    if (raw == null || raw.isEmpty) {
      return <String, CourseBlockData>{};
    }
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return map.map(
        (key, value) => MapEntry(
          key,
          CourseBlockData.fromJson(Map<String, dynamic>.from(value as Map)),
        ),
      );
    } catch (_) {
      return <String, CourseBlockData>{};
    }
  }

  Future<void> _persistOverrides() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      _courseOverridesKey,
      jsonEncode({
        for (final entry in _courseOverrides.entries)
          entry.key: entry.value.toJson(),
      }),
    );
  }

  Map<String, List<CourseAdjustment>> _decodeAdjustments(String? raw) {
    if (raw == null || raw.isEmpty) {
      return <String, List<CourseAdjustment>>{};
    }
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return map.map(
        (key, value) => MapEntry(
          key,
          ((value as List?) ?? const [])
              .map(CourseAdjustment.fromJson)
              .whereType<CourseAdjustment>()
              .toList(),
        ),
      );
    } catch (_) {
      return <String, List<CourseAdjustment>>{};
    }
  }

  Future<void> _persistAdjustments() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      _courseAdjustmentsKey,
      jsonEncode({
        for (final entry in _courseAdjustments.entries)
          entry.key: entry.value.map((item) => item.toJson()).toList(),
      }),
    );
  }

  Future<void> _refreshRemoteData({
    String? requestedTerm,
    bool jitter = false,
  }) async {
    final requestedSemester = requestedTerm ?? _semesterName;

    try {
      // 备注优先取“备注存档”，其次才是上一次的在线课表：这样即使远程缓存
      // 刚被清空过（换账号 / 换学期），用户写过的备注仍能回填到新课表上。
      final storedNotes = _courseNotes;
      final existingNotes = <String, String>{
        for (final course in _onlineCourses)
          _courseIdentityKey(course): course.note,
      };
      final existingWeekNotes = <String, Map<int, String>>{
        for (final course in _onlineCourses)
          _courseIdentityKey(course): course.weekNotes,
      };
      final result = await _service.fetchSchedule(
        semesterName: requestedSemester,
        jitter: jitter,
      );
      _studentName = result.studentName;
      _semesterName = result.semesterName;
      _semesterNames = result.semesterNames;
      _courseTeachers = result.courseTeachers;
      _onlineCourses = result.courses.map((course) {
        final identityKey = _courseIdentityKey(course);
        final stored = storedNotes[identityKey];
        return course.copyWith(
          id: identityKey,
          source: CourseDataSource.remote,
          note: stored?.note ?? existingNotes[identityKey] ?? course.note,
          // 按周次的备注同样要保留，否则每次同步都会丢掉。
          weekNotes:
              stored?.weekNotes ??
              existingWeekNotes[identityKey] ??
              course.weekNotes,
        );
      }).toList();
      await _persistOnlineState();
    } catch (error) {
      _lastError = error.toString().replaceFirst('Exception: ', '');

      return;
    }
  }

  Future<void> _persistOnlineState() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      _onlineCoursesKey,
      jsonEncode(_onlineCourses.map((course) => course.toJson()).toList()),
    );
    if (_semesterName != null) {
      await prefs.setString(semesterStorageKey, _semesterName!);
    } else {
      await prefs.remove(semesterStorageKey);
    }
    await prefs.setString(_semesterNamesKey, jsonEncode(_semesterNames));
    if (_studentName != null) {
      await prefs.setString(_studentNameKey, _studentName!);
    } else {
      await prefs.remove(_studentNameKey);
    }
  }

  Future<void> _persistCustomCourses() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      _customCoursesKey,
      jsonEncode(_customCourses.map((course) => course.toJson()).toList()),
    );
  }

  /// 把某门远程课程当前的备注写入存档；备注被清空时移除对应条目。
  void _rememberNote(CourseBlockData course) {
    final key = _courseIdentityKey(course);
    if (course.note.trim().isEmpty && course.weekNotes.isEmpty) {
      _courseNotes.remove(key);
      return;
    }
    _courseNotes[key] = _CourseNote(
      note: course.note,
      weekNotes: course.weekNotes,
    );
  }

  /// 把 [restore] 读到的课表里的备注补进存档（用于升级旧数据）。
  bool _backfillNotesFromCourses() {
    var changed = false;
    for (final course in _onlineCourses) {
      if (course.note.trim().isEmpty && course.weekNotes.isEmpty) continue;
      final key = _courseIdentityKey(course);
      if (_courseNotes.containsKey(key)) continue;
      _courseNotes[key] = _CourseNote(
        note: course.note,
        weekNotes: course.weekNotes,
      );
      changed = true;
    }
    return changed;
  }

  Map<String, _CourseNote> _decodeNotes(String? raw) {
    if (raw == null || raw.isEmpty) {
      return <String, _CourseNote>{};
    }
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final result = <String, _CourseNote>{};
      for (final entry in map.entries) {
        final note = _CourseNote.fromJson(entry.value);
        if (note != null) result[entry.key] = note;
      }
      return result;
    } catch (_) {
      return <String, _CourseNote>{};
    }
  }

  Future<void> _persistNotes() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      _courseNotesKey,
      jsonEncode({
        for (final entry in _courseNotes.entries)
          entry.key: entry.value.toJson(),
      }),
    );
  }

  List<CourseBlockData> _decodeCourses(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (item) => CourseBlockData.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((item) => item.toString()).toList();
    } catch (_) {
      return const [];
    }
  }

  int _compareScheduleCourses(CourseBlockData left, CourseBlockData right) {
    final dayCompare = left.dayIndex.compareTo(right.dayIndex);
    if (dayCompare != 0) {
      return dayCompare;
    }
    final durationCompare = right.sectionCount.compareTo(left.sectionCount);
    if (durationCompare != 0) {
      return durationCompare;
    }
    final startCompare = left.startSection.compareTo(right.startSection);
    if (startCompare != 0) {
      return startCompare;
    }
    if (left.source != right.source) {
      return left.source == CourseDataSource.remote ? -1 : 1;
    }
    return left.title.compareTo(right.title);
  }

  String _createLocalId() {
    return DateTime.now().microsecondsSinceEpoch.toString();
  }

  String _courseIdentityKey(CourseBlockData course) {
    return jsonEncode([
      course.title,
      course.location,
      course.teacher,
      course.dayIndex,
      course.startSection,
      course.sectionCount,
      course.activeWeeks,
      course.source.name,
    ]);
  }

  bool _sameCourseIdentity(CourseBlockData left, CourseBlockData right) {
    if (left.id.isNotEmpty && right.id.isNotEmpty) {
      return left.id == right.id;
    }
    return _courseIdentityKey(left) == _courseIdentityKey(right);
  }

  void _clearRemoteState() {
    _semesterName = null;
    _semesterNames = const [];
    _studentName = null;
    _onlineCourses = const [];
    _courseTeachers = const {};
  }

  void _applyDemoData() {
    final session = _demoSession!;
    final result = DemoData.schedule(session);
    _lastError = null;
    _semesterName = result.semesterName;
    _semesterNames = result.semesterNames;
    _studentName = result.studentName;
    _onlineCourses = result.courses;
    _courseTeachers = result.courseTeachers;
    _customCourses = const [];
    _courseNotes = <String, _CourseNote>{};
    _courseAdjustments = <String, List<CourseAdjustment>>{};
    _courseOverrides = <String, CourseBlockData>{};
    notifyListeners();
  }
}

/// 独立存档的课程备注：只存用户填写的内容，不依赖课程本体。
///
/// 键是课程身份指纹（见 [_courseIdentityKey]），因此换账号/重新同步后，
/// 只要还是同一门课，备注就能按指纹重新挂回去。
class _CourseNote {
  const _CourseNote({required this.note, required this.weekNotes});

  final String note;
  final Map<int, String> weekNotes;

  Map<String, dynamic> toJson() {
    return {
      'note': note,
      if (weekNotes.isNotEmpty)
        'weekNotes': {
          for (final entry in weekNotes.entries)
            entry.key.toString(): entry.value,
        },
    };
  }

  static _CourseNote? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final note = raw['note']?.toString() ?? '';
    final weekNotes = <int, String>{};
    final rawWeeks = raw['weekNotes'];
    if (rawWeeks is Map) {
      for (final entry in rawWeeks.entries) {
        final week = int.tryParse(entry.key.toString());
        if (week == null) continue;
        weekNotes[week] = entry.value?.toString() ?? '';
      }
    }
    if (note.trim().isEmpty && weekNotes.isEmpty) return null;
    return _CourseNote(note: note, weekNotes: weekNotes);
  }
}
