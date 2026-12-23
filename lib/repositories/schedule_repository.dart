import 'repository.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/course_adjustment.dart';
import '../models/course_block_data.dart';
import '../models/course_override.dart';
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

  /// 本地课表缓存是否由**旧的解析规则**算出来的，需要联网重算。
  ///
  /// 缓存里存的是解析**结果**（每块课的起止节次），不是原始页面。解析规则
  /// 一变（如 v1.2.1 改成「明细列表给精确小节」，不再按大节撑满），旧结果
  /// 就会继续按老规则显示：本地有缓存 → 默认不自动同步 → 用户永远看不到
  /// 新算法的结果。这里靠落盘的规则版本号识别，见 [restore]。
  bool get scheduleCacheNeedsResync;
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

  /// 只为「学期报告」读取某个学期的课表：**不写缓存、不改当前学期、不通知界面**。
  ///
  /// 教务把「当前学期」存在服务端会话里，所以拉完必须把会话切回当前学期，
  /// 否则紧接着的成绩、考试请求会落到刚被翻出来的那个旧学期上。切换失败不影响
  /// 已经拿到的数据（下一次任何全局同步都会重新对齐学期）。
  Future<List<CourseBlockData>> fetchSemesterForReport(String semester);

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

  /// 教务课程的本地编辑（与自定义课程共用同一编辑器）。
  ///
  /// [base] 为编辑器打开时的课程块，用来确定这次编辑属于哪一个周次段：教务会把
  /// 同一门课在同一大节拆成多段，只按课程标识存一份记录会把修改套到别的段上。
  Future<void> upsertCourseOverride(
    CourseBlockData course, {
    CourseBlockData? base,
  });

  /// 移除作用于 [course] 这一段的修改记录（还原为教务原值）。
  Future<void> removeCourseOverride(CourseBlockData course);

  /// 作用于 [course] 这一段的修改记录；无则 null。
  CourseOverride? courseOverrideOf(CourseBlockData course);

  /// 编辑某门教务课程时的基准形态：教务原始块套用已有修改记录，不含本地调整。
  CourseBlockData? editableBaseOf(CourseBlockData course);

  /// 全部修改记录（含对应原始块），供「已编辑的教务课程」列表展示与撤回。
  List<CourseOverrideEntry> get courseOverrideEntries;

  /// 按 [CourseOverride.key] 撤回一条记录。
  Future<void> removeCourseOverrideByKey(String key);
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

  /// 教务课程「整体编辑」的存档：key 为课程标识，value 为该标识下**按周次段**
  /// 分开的修改记录。
  ///
  /// 一个标识可能对应多个课程块：教务会把同一门课在同一大节拆成前后半学期、
  /// 单周调课等多段。所以记录不能只按标识存一份，否则一段的修改会套到别的段上，
  /// 那些段原本的周次被替换后，其周次上就再没有这门课（用户看到「课程消失」）。
  ///
  /// 记录只保存用户可编辑字段，见 [CourseOverride]。按学号分档、不随
  /// clearRemoteState 清空——与备注同理：这是用户自己的产出，教务重拉后仍生效。
  Map<String, List<CourseOverride>> _courseOverrides =
      <String, List<CourseOverride>>{};

  @override
  List<CourseBlockData> get scheduleCourses {
    final assigned = _assignOverrides(_onlineCourses);
    final merged = [
      for (var index = 0; index < _onlineCourses.length; index++)
        assigned[index]?.applyTo(_onlineCourses[index]) ??
            _onlineCourses[index],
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
  bool get scheduleCacheNeedsResync => _cacheNeedsResync;

  /// 课表缓存是否由旧解析规则产出（见 [ScheduleRepository.scheduleCacheNeedsResync]）。
  ///
  /// `restore()` 时按落盘的规则版本判定，同步成功后由
  /// [_persistOnlineState] 清掉。
  bool _cacheNeedsResync = false;

  /// 远程课表请求的代次。`useAccount` / `clearRemoteState` 会递增它，
  /// 让换号前仍在途的同步结果作废，既不会把旧账号的课表写进新账号，
  /// 也不会让旧请求占着 [_isRefreshing] 把新账号的同步挡在门外。
  int _remoteEpoch = 0;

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
    await _loadOverrides(prefs);

    // 一次性迁移：旧版本把自定义课程与备注存在不区分学号的全局键里。一旦能确定
    // 学号，就把它们归入该学号并删除全局键，避免以后切到别的学号时读到别人的数据。
    if (_accountKey != null) {
      await _migrateLegacyArchive(prefs);
    }

    _onlineCourses = _decodeCourses(prefs.getString(onlineCoursesStorageKey));
    // 缓存是「解析结果」，解析规则变过（见 [kScheduleCacheSchemaVersion]）
    // 就必须联网重算。旧版本没写过版本号，读不到按 1 处理；没有课程时不必
    // 标记——那种情况本来就会走「无缓存 → 首次同步」。
    final cachedSchema =
        int.tryParse(prefs.getString(_scheduleCacheSchemaKey)?.trim() ?? '') ??
        1;
    _cacheNeedsResync =
        _onlineCourses.isNotEmpty && cachedSchema < kScheduleCacheSchemaVersion;
    // 本地缓存也跑一次迁移：不自动同步课表的用户，靠这一步才能在自己书写的
    // 备注上看到它们，而不必等到下一次联网。
    await _migrateLegacyIdentities(_onlineCourses);
    if (_onlineCourses.isNotEmpty) {
      // 缓存里的 id 还是旧键，而课程覆盖是按 id 查的（`_courseOverrides[id]`），
      // 必须一起换成稳定键，否则用户手改过的课程信息同样「消失」。
      // 备注以存档为权威（存档才是清缓存后仍能恢复的那份），顺手回填到课块上。
      // 幂等，且不必写盘：下次 restore 会重新算一遍。
      _onlineCourses = _onlineCourses.map((course) {
        final key = noteKeyOf(course);
        final stored = _courseNotes[key];
        return stored == null
            ? course.copyWith(id: key)
            : course.copyWith(
                id: key,
                note: stored.note,
                weekNotes: stored.weekNotes,
              );
      }).toList();
    }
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
      _courseOverrides = <String, List<CourseOverride>>{};
      notifyListeners();
      return;
    }
    final current = _accountKey;
    if (current == next) return;
    // 换号（或首次归属）时作废在途的旧请求；clearRemoteState 会紧接着清缓存。
    _remoteEpoch++;
    _isRefreshing = false;
    _lastError = null;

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
    await _loadOverrides(prefs);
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

  /// 读课程修改记录：优先读新版；新版不存在时把旧版迁移过来并落盘。
  ///
  /// 旧键保留不删：用户若回退到旧版本，仍能读到自己的修改；新版也不会再写它。
  Future<void> _loadOverrides(PreferencesService prefs) async {
    _courseOverrides = _decodeOverrides(prefs.getString(_courseOverridesV2Key));
    if (_courseOverrides.isNotEmpty) return;
    final legacy = _decodeLegacyOverrides(prefs.getString(_courseOverridesKey));
    if (legacy.isEmpty) return;
    _courseOverrides = legacy;
    await _persistOverrides();
  }

  /// 清空“属于某个账号”的远程课表缓存（换账号 / 换学期时调用）。
  ///
  /// 只清在线课程与学期信息；备注存档与自定义课程属于用户自己的内容，
  /// 不在清除范围内，换回账号后仍可原样恢复。
  @override
  Future<void> clearRemoteState() async {
    _remoteEpoch++;
    _isRefreshing = false;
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
    final epoch = _remoteEpoch;
    notifyListeners();
    try {
      await _refreshRemoteData(
        requestedTerm: semesterName,
        jitter: jitter,
        epoch: epoch,
      );
    } finally {
      // 换号后旧请求的收尾不能再动新账号的刷新状态。
      if (epoch == _remoteEpoch) {
        _isRefreshing = false;
        notifyListeners();
      }
    }
  }

  @override
  Future<List<CourseBlockData>> fetchSemesterForReport(String semester) async {
    final target = semester.trim();
    if (target.isEmpty) return const [];
    final current = _semesterName?.trim() ?? '';
    // 拉的正是当前学期：直接用本地数据，一个请求都不用发。
    if (target == current && _onlineCourses.isNotEmpty) {
      return List<CourseBlockData>.unmodifiable(_onlineCourses);
    }
    // 抓取和回滚必须同一个 try/finally：`fetchSchedule` 会先把服务端会话切到
    // target，中途抛错（网络、解析、"未切换到所选学期"）时若只在成功路径回滚，
    // 会话就停在往期学期，后续成绩/考试/后台同步会静默读错数据。
    try {
      final result = await _service.fetchSchedule(semesterName: target);
      return List<CourseBlockData>.unmodifiable(result.courses);
    } finally {
      // 回滚失败不抛：数据已拿到（或本来就失败），下一次全局同步会重新对齐学期。
      if (current.isNotEmpty && current != target) {
        try {
          await _service.restoreScheduleSemester(current);
        } catch (_) {
          // 忽略：下一次全局同步会自然纠正服务端的当前学期。
        }
      }
    }
  }

  /// 课表缓存键；后台同步读同一份来按课程名回退查教师。
  static const onlineCoursesStorageKey = 'online_courses';

  /// 课表缓存对应的**解析规则**版本号，与 [online_courses] 一起落盘。
  ///
  /// 缓存存的是解析结果（每块课的起止节次），规则一变，旧结果就不再正确：
  /// - `1`：v1.2.0 及更早——节次一律按大节撑满，明细列表只用于补漏；
  /// - `2`：v1.2.1 起三源合并——节次以明细列表的精确小节为准。
  ///
  /// 旧版本没写过这个键，读不到时按 `1` 处理。改解析规则时必须 +1，否则
  /// 「本地有缓存就不自动同步」会让老结果长期留在用户设备上。
  static const kScheduleCacheSchemaVersion = 2;
  static const _scheduleCacheSchemaKey = 'online_courses_schema';

  /// 未分档阶段（或旧版本）使用的全局键，仅作为一次性迁移的来源。
  static const _legacyCustomCoursesKey = 'custom_courses';
  static const _legacyCourseNotesKey = 'course_notes';
  static const _courseAdjustmentsBaseKey = 'course_adjustments';

  /// 旧版课程修改记录：一门课一条完整课程快照。只作为迁移来源保留，不再写入。
  static const _courseOverridesBaseKey = 'course_overrides';

  /// 新版课程修改记录：一门课多条，按周次段分开，只存用户可编辑字段。
  static const _courseOverridesV2BaseKey = 'course_overrides_v2';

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
  String get _courseOverridesV2Key => _scopedKey(_courseOverridesV2BaseKey);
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
    // 同一标识可能对应多个周次段：优先返回周次最接近的那一块，避免拿错段。
    CourseBlockData? best;
    var bestOverlap = -1;
    for (final item in _onlineCourses) {
      if (item.id != course.id) continue;
      final overlap = _weekOverlapOf(item.activeWeeks, course.activeWeeks);
      if (overlap > bestOverlap) {
        best = item;
        bestOverlap = overlap;
      }
    }
    return best;
  }

  @override
  Future<void> upsertCourseOverride(
    CourseBlockData course, {
    CourseBlockData? base,
  }) async {
    final courseId = course.id.trim().isEmpty ? noteKeyOf(course) : course.id;
    final segmentWeeks = _segmentWeeksFor(courseId, base ?? course);
    final override = CourseOverride(
      courseId: courseId,
      segmentWeeks: segmentWeeks,
      title: course.title,
      location: course.location,
      teacher: course.teacher,
      note: course.note,
      weekNotes: course.weekNotes,
      dayIndex: course.dayIndex,
      startSection: course.startSection,
      sectionCount: course.sectionCount,
      activeWeeks: [...course.activeWeeks]..sort(),
      updatedAt: DateTime.now(),
    );
    final existing = _courseOverrides[courseId] ?? const <CourseOverride>[];
    // 同段替换、异段追加：同一门课的不同周次段各有各的记录。
    final next = [
      for (final item in existing)
        if (!item.matchesSegment(segmentWeeks)) item,
      override,
    ];
    _courseOverrides = {..._courseOverrides, courseId: next};
    // 备注（含按周备注）另存一份：少这一步，清远程缓存或重新同步后
    // 用统一编辑器写的备注会跟着在线课表一起消失。撤回时走同一条路。
    _rememberNoteFor(courseId, override);
    await _persistNotes();
    await _persistOverrides();
    notifyListeners();
  }

  @override
  Future<void> removeCourseOverride(CourseBlockData course) async {
    final override = courseOverrideOf(course);
    if (override == null) return;
    await removeCourseOverrideByKey(override.key);
  }

  @override
  Future<void> removeCourseOverrideByKey(String key) async {
    var changed = false;
    final next = <String, List<CourseOverride>>{};
    for (final entry in _courseOverrides.entries) {
      final kept = [
        for (final item in entry.value)
          if (item.key != key) item,
      ];
      if (kept.length != entry.value.length) changed = true;
      if (kept.isNotEmpty) next[entry.key] = kept;
    }
    if (!changed) return;
    _courseOverrides = next;
    await _persistOverrides();
    notifyListeners();
  }

  @override
  CourseOverride? courseOverrideOf(CourseBlockData course) {
    final assigned = _assignOverrides([course]);
    return assigned.first;
  }

  @override
  CourseBlockData? editableBaseOf(CourseBlockData course) {
    if (course.source != CourseDataSource.remote) return null;
    final original = originalCourseOf(course);
    if (original == null) return null;
    final override = courseOverrideOf(original);
    return override?.applyTo(original) ?? original;
  }

  @override
  List<CourseOverrideEntry> get courseOverrideEntries {
    final assigned = _assignOverrides(_onlineCourses);
    final originals = <String, CourseBlockData>{};
    for (var index = 0; index < _onlineCourses.length; index++) {
      final applied = assigned[index];
      final original = _onlineCourses[index];
      if (applied != null) originals[applied.key] = original;
    }
    final entries = <CourseOverrideEntry>[];
    for (final list in _courseOverrides.values) {
      for (final item in list) {
        entries.add(
          CourseOverrideEntry(override: item, original: originals[item.key]),
        );
      }
    }
    entries.sort((left, right) {
      final timeCompare = right.override.updatedAt.compareTo(
        left.override.updatedAt,
      );
      return timeCompare != 0 ? timeCompare : left.title.compareTo(right.title);
    });
    return List.unmodifiable(entries);
  }

  /// 给每个在线课程块分配一条修改记录（同一标识下按周次段一对一分配）。
  ///
  /// 顺序：先整段周次完全相同的；剩余块按周次交集从大到小配对；最后只剩单块
  /// 单记录时直接套用（用户把周次改得面目全非时也不至于丢记录）。
  List<CourseOverride?> _assignOverrides(List<CourseBlockData> blocks) {
    final result = List<CourseOverride?>.filled(blocks.length, null);
    if (_courseOverrides.isEmpty || blocks.isEmpty) return result;
    final indicesById = <String, List<int>>{};
    for (var index = 0; index < blocks.length; index++) {
      indicesById.putIfAbsent(blocks[index].id, () => []).add(index);
    }
    for (final entry in _courseOverrides.entries) {
      final indices = indicesById[entry.key];
      if (indices == null || indices.isEmpty) continue;
      final free = [...indices];
      final pending = [...entry.value];
      // 一、周次段完全一致。
      for (final override in entry.value) {
        final match = free.where(
          (index) => override.matchesSegment(blocks[index].activeWeeks),
        );
        if (match.isEmpty) continue;
        final index = match.first;
        result[index] = override;
        free.remove(index);
        pending.remove(override);
      }
      // 二、按交集从大到小配对；交集为 0 的不配对，避免张冠李戴。
      for (final index in [...free]) {
        if (pending.isEmpty) break;
        pending.sort(
          (left, right) => right
              .overlapWith(blocks[index].activeWeeks)
              .compareTo(left.overlapWith(blocks[index].activeWeeks)),
        );
        final candidate = pending.first;
        if (candidate.overlapWith(blocks[index].activeWeeks) <= 0) continue;
        result[index] = candidate;
        pending.remove(candidate);
        free.remove(index);
      }
      // 三、只有一个块、只剩一条记录：直接套用。
      if (free.length == 1 && pending.length == 1) {
        result[free.single] = pending.single;
      }
    }
    return result;
  }

  /// 这次保存属于哪一个周次段：优先取教务原始块的周次。
  ///
  /// 找不到周次匹配的块时（例如在线课表尚未同步），沿用该标识已有记录的段，
  /// 避免重复编辑把段特征改写成错误的周次。
  List<int> _segmentWeeksFor(String courseId, CourseBlockData hint) {
    var bestOverlap = -1;
    List<int>? best;
    for (final item in _onlineCourses) {
      if (item.id != courseId) continue;
      final overlap = _weekOverlapOf(item.activeWeeks, hint.activeWeeks);
      if (overlap > bestOverlap) {
        best = [...item.activeWeeks]..sort();
        bestOverlap = overlap;
      }
    }
    if (best != null) return best;
    final existing = _courseOverrides[courseId];
    if (existing != null && existing.length == 1) {
      return [...existing.single.segmentWeeks];
    }
    return [...hint.activeWeeks]..sort();
  }

  static int _weekOverlapOf(List<int> left, List<int> right) {
    final target = right.toSet();
    var count = 0;
    for (final week in left) {
      if (target.contains(week)) count++;
    }
    return count;
  }

  Map<String, List<CourseOverride>> _decodeOverrides(String? raw) {
    if (raw == null || raw.isEmpty) {
      return <String, List<CourseOverride>>{};
    }
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final result = <String, List<CourseOverride>>{};
      for (final entry in map.entries) {
        final value = entry.value;
        if (value is! List) continue;
        final items = value
            .map(CourseOverride.fromJson)
            .whereType<CourseOverride>()
            .toList();
        if (items.isEmpty) continue;
        result[entry.key] = items;
      }
      return result;
    } catch (_) {
      return <String, List<CourseOverride>>{};
    }
  }

  /// 把旧版「一门课一条整体覆盖」迁成新版「一门课多段记录」。
  ///
  /// 旧记录是整块课程的快照，段特征取它保存时的周次：那正是用户当初点开的那
  /// 一段，因此迁移后仍能命中同一段。课程号、学分、班级、分班名在旧快照里
  /// 可能是空的（编辑器较早版本会丢），一律不迁——新版永远取教务原值。
  Map<String, List<CourseOverride>> _decodeLegacyOverrides(String? raw) {
    if (raw == null || raw.isEmpty) {
      return <String, List<CourseOverride>>{};
    }
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final result = <String, List<CourseOverride>>{};
      for (final entry in map.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        final block = CourseBlockData.fromJson(
          Map<String, dynamic>.from(value),
        );
        if (block.activeWeeks.isEmpty) continue;
        final override = CourseOverride(
          courseId: block.id.isEmpty ? entry.key : block.id,
          segmentWeeks: [...block.activeWeeks]..sort(),
          title: block.title,
          location: block.location,
          teacher: block.teacher,
          note: block.note,
          weekNotes: block.weekNotes,
          dayIndex: block.dayIndex,
          startSection: block.startSection,
          sectionCount: block.sectionCount,
          activeWeeks: [...block.activeWeeks]..sort(),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        );
        result.putIfAbsent(override.courseId, () => []).add(override);
      }
      return result;
    } catch (_) {
      return <String, List<CourseOverride>>{};
    }
  }

  Future<void> _persistOverrides() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      _courseOverridesV2Key,
      jsonEncode({
        for (final entry in _courseOverrides.entries)
          entry.key: [for (final item in entry.value) item.toJson()],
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
    required int epoch,
  }) async {
    final requestedSemester = requestedTerm ?? _semesterName;

    try {
      final result = await _service.fetchSchedule(
        semesterName: requestedSemester,
        jitter: jitter,
      );
      // 换号 / 清缓存后返回的旧数据直接丢弃：迁移备注与落盘都不能碰新账号。
      if (epoch != _remoteEpoch) return;
      // 换数据源后「8 字段快照」式的旧键会整体失配（标题多了分班后缀、节次
      // 精确化、周次变精确）。先把旧键搬到稳定键上，再回填备注，否则用户在
      // 旧版本里写过的备注与课程覆盖会整片看不见。
      await _migrateLegacyIdentities(result.courses);
      if (epoch != _remoteEpoch) return;

      // 备注优先取“备注存档”，其次才是上一次的在线课表：这样即使远程缓存
      // 刚被清空过（换账号 / 换学期），用户写过的备注仍能回填到新课表上。
      final storedNotes = _courseNotes;
      final existingNotes = <String, String>{
        for (final course in _onlineCourses) noteKeyOf(course): course.note,
      };
      final existingWeekNotes = <String, Map<int, String>>{
        for (final course in _onlineCourses)
          noteKeyOf(course): course.weekNotes,
      };
      _studentName = result.studentName;
      _semesterName = result.semesterName;
      _semesterNames = result.semesterNames;
      _courseTeachers = result.courseTeachers;
      _onlineCourses = result.courses.map((course) {
        final identityKey = noteKeyOf(course);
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
      if (epoch != _remoteEpoch) return;
      _lastError = error.toString().replaceFirst('Exception: ', '');

      return;
    }
  }

  Future<void> _persistOnlineState() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      onlineCoursesStorageKey,
      jsonEncode(_onlineCourses.map((course) => course.toJson()).toList()),
    );
    // 落盘即代表「这批课是用当前解析规则算出来的」，下次 restore 不必重算。
    await prefs.setString(
      _scheduleCacheSchemaKey,
      '$kScheduleCacheSchemaVersion',
    );
    _cacheNeedsResync = false;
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

  /// 把旧版「8 字段快照」键迁移到稳定键 [noteKeyOf]。
  ///
  /// 旧键长这样（`jsonEncode` 出来的数组，所以一定以 `[` 开头）：
  ///
  /// ```json
  /// ["电路","Ⅳ-C106","张老师",0,0,3,[1,2,3],"remote"]
  /// ```
  ///
  /// 里面有四个字段会随教务更新而变（标题、地点/教师、节次、周次），新版课表
  /// 算不出同样的键，所以只能「反解旧键 → 在新课表里找同一节课 → 搬过去」。
  ///
  /// 匹配条件：同一天 + 同一大节 + 标题兼容（前缀互相包含，兼容分班后缀有无）。
  /// 多个候选时按周次交集挑最像的。**找不到就原样保留旧键**——宁可留脏数据，
  /// 也不能静默删掉用户写的字。
  ///
  /// 迁移是幂等的：跑完旧键就不存在了，下次进来直接跳过。
  Future<void> _migrateLegacyIdentities(List<CourseBlockData> fresh) async {
    if (fresh.isEmpty) return;
    final legacyKeys = <String>{
      ..._courseNotes.keys.where(_isLegacyIdentityKey),
      ..._courseOverrides.keys.where(_isLegacyIdentityKey),
    };
    if (legacyKeys.isEmpty) return;

    var changed = false;
    for (final legacyKey in legacyKeys) {
      final parsed = _parseLegacyIdentityKey(legacyKey);
      if (parsed == null) continue;
      final target = _matchLegacyCourse(fresh, parsed);
      if (target == null) continue;
      final newKey = noteKeyOf(target);
      if (newKey == legacyKey) continue;

      final note = _courseNotes[legacyKey];
      // 新键已经有内容（用户在新版里写过）就以新版为准，旧键留着不删。
      if (note != null && !_courseNotes.containsKey(newKey)) {
        _courseNotes.remove(legacyKey);
        _courseNotes[newKey] = note;
        changed = true;
      }

      final overrides = _courseOverrides[legacyKey];
      if (overrides != null && !_courseOverrides.containsKey(newKey)) {
        _courseOverrides.remove(legacyKey);
        _courseOverrides[newKey] = [
          for (final item in overrides) item.copyWith(courseId: newKey),
        ];
        changed = true;
      }
    }

    if (!changed) return;
    await _persistNotes();
    await _persistOverrides();
  }

  /// 旧键是 `jsonEncode([...])` 的产物，新键以 `code:` / `name:` 开头。
  static bool _isLegacyIdentityKey(String key) => key.startsWith('[');

  static ({String title, int dayIndex, int startSection, List<int> weeks})?
  _parseLegacyIdentityKey(String key) {
    if (!_isLegacyIdentityKey(key)) return null;
    try {
      final list = jsonDecode(key);
      if (list is! List || list.length < 7) return null;
      return (
        title: list[0]?.toString().trim() ?? '',
        dayIndex: (list[3] as num?)?.toInt() ?? -1,
        startSection: (list[4] as num?)?.toInt() ?? -1,
        weeks: [
          for (final week in (list[6] as List? ?? const <Object>[]))
            if (week is num) week.toInt(),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  CourseBlockData? _matchLegacyCourse(
    List<CourseBlockData> fresh,
    ({String title, int dayIndex, int startSection, List<int> weeks}) legacy,
  ) {
    if (legacy.dayIndex < 0 || legacy.startSection < 0) return null;
    final bigSection = _bigSectionIndex(legacy.startSection);
    final candidates = fresh
        .where(
          (course) =>
              course.dayIndex == legacy.dayIndex &&
              _bigSectionIndex(course.startSection) == bigSection &&
              _titleCompatible(course, legacy.title),
        )
        .toList();
    if (candidates.isEmpty) return null;
    if (candidates.length == 1) return candidates.first;
    // 同一天同一大节有多门课时，先看周次重合多少，再看标题是否完全一致。
    candidates.sort((left, right) {
      final overlap = _weekOverlap(
        right,
        legacy.weeks,
      ).compareTo(_weekOverlap(left, legacy.weeks));
      if (overlap != 0) return overlap;
      return _exactTitleScore(
        right,
        legacy.title,
      ).compareTo(_exactTitleScore(left, legacy.title));
    });
    return candidates.first;
  }

  /// 判定新旧标题是不是同一门课。
  ///
  /// 分班后缀只会让标题变长（`高等数学（Ⅰ）` → `高等数学（Ⅰ）-B`），所以用
  /// 前缀互相包含；反过来也照顾「教务把后缀去掉了」的情况。空标题一律不匹配，
  /// 否则 `startsWith('')` 会把所有课都命中。
  static bool _titleCompatible(CourseBlockData course, String legacyTitle) {
    final legacy = legacyTitle.trim();
    final title = course.title.trim();
    if (legacy.isEmpty || title.isEmpty) return false;
    if (title == legacy) return true;
    if (title.startsWith(legacy) || legacy.startsWith(title)) return true;
    final subject = courseSubject(course);
    if (subject.isEmpty) return false;
    return subject == legacy ||
        subject.startsWith(legacy) ||
        legacy.startsWith(subject);
  }

  static int _weekOverlap(CourseBlockData course, List<int> legacyWeeks) {
    if (course.activeWeeks.isEmpty || legacyWeeks.isEmpty) return 0;
    final weeks = legacyWeeks.toSet();
    var count = 0;
    for (final week in course.activeWeeks) {
      if (weeks.contains(week)) count++;
    }
    return count;
  }

  static int _exactTitleScore(CourseBlockData course, String legacyTitle) {
    return course.title.trim() == legacyTitle.trim() ? 1 : 0;
  }

  /// 把某门远程课程当前的备注写入存档；备注被清空时移除对应条目。
  void _rememberNote(CourseBlockData course) {
    final key = noteKeyOf(course);
    if (course.note.trim().isEmpty && course.weekNotes.isEmpty) {
      _courseNotes.remove(key);
      return;
    }
    _courseNotes[key] = _CourseNote(
      note: course.note,
      weekNotes: course.weekNotes,
    );
  }

  /// 保存编辑结果里的备注。备注存档仍按课程标识存放（一门课一个槽位）。
  ///
  /// 清空备注时只在该标识下**其他周次段都没有备注**时才移除存档：否则会把别的
  /// 段的备注一起抹掉。这一段的清空由修改记录本身表达。
  void _rememberNoteFor(String courseId, CourseOverride override) {
    final hasContent =
        override.note.trim().isNotEmpty || override.weekNotes.isNotEmpty;
    if (!hasContent) {
      final siblings = _courseOverrides[courseId] ?? const <CourseOverride>[];
      final othersHaveNote = siblings.any(
        (item) =>
            !item.matchesSegment(override.segmentWeeks) &&
            (item.note.trim().isNotEmpty || item.weekNotes.isNotEmpty),
      );
      if (!othersHaveNote) _courseNotes.remove(courseId);
      return;
    }
    _courseNotes[courseId] = _CourseNote(
      note: override.note,
      weekNotes: override.weekNotes,
    );
  }

  /// 把 [restore] 读到的课表里的备注补进存档（用于升级旧数据）。
  bool _backfillNotesFromCourses() {
    var changed = false;
    for (final course in _onlineCourses) {
      if (course.note.trim().isEmpty && course.weekNotes.isEmpty) continue;
      final key = noteKeyOf(course);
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

  /// 备注 / 课程覆盖的**稳定键**。
  ///
  /// 这里曾经是「8 字段快照」：标题 + 地点 + 教师 + 星期 + 起点小节 + 节数 +
  /// 周次 + 数据源。那是错的——只要教务侧任何一项变化，键就变，用户写过的
  /// 备注从此再也匹配不上。2026-11 把课表主数据源从页面网格换成打印导出后，
  /// 标题多了分班后缀（`高等数学（Ⅰ）` → `高等数学（Ⅰ）-B`）、节次从「大节
  /// 起点」变成精确小节（08:00 的块变 08:50）、周次变成含单周调课的精确值，
  /// 三项同时变，于是老用户的自定义备注与课程覆盖整片失效。
  ///
  /// 现在的键只保留「换数据源也不会变」的东西：
  /// - 课程号优先（明细列表提供，教务内部最稳定的标识）；
  /// - 没有课程号时才退回「去掉分班后缀的课名主体」；
  /// - 星期 + **大节**（由小节起点换算，节次精确化不会跨大节）。
  ///
  /// 与 [courseKeyOf] 同一套思路——那边早就不含地点与节次，注释里写着「教务侧
  /// 一旦更新，调整就会失联」。备注这边当时没遵守，才留下这个坑。
  @visibleForTesting
  static String noteKeyOf(CourseBlockData course) {
    final code = course.courseCode.trim();
    final subject = code.isNotEmpty
        ? 'code:$code'
        : 'name:${courseSubject(course)}';
    return '$subject|d${course.dayIndex}'
        '|b${_bigSectionIndex(course.startSection)}';
  }

  /// 去掉分班后缀的课名主体（`高等数学（Ⅰ）-B` → `高等数学（Ⅰ）`）。
  ///
  /// 分班后缀是「教务附加信息」，不属于课程本身；把它算进键里，教务一分班
  /// 用户备注就丢。没有 [CourseBlockData.groupName] 的老数据会原样返回。
  @visibleForTesting
  static String courseSubject(CourseBlockData course) {
    final base = course.baseName.trim();
    if (base.isNotEmpty) return base;
    final title = course.title.trim();
    final group = course.groupName.trim();
    if (group.isEmpty) return title;
    final suffix = '-$group';
    return title.endsWith(suffix)
        ? title.substring(0, title.length - suffix.length).trim()
        : title;
  }

  /// 小节起点（0 基）→ 大节序号：1-3→0、4-5→1、6-7→2、8-10→3、11-13→4、14→5。
  static int _bigSectionIndex(int startSection) {
    final section = startSection + 1;
    if (section <= 3) return 0;
    if (section <= 5) return 1;
    if (section <= 7) return 2;
    if (section <= 10) return 3;
    if (section <= 13) return 4;
    return 5;
  }

  bool _sameCourseIdentity(CourseBlockData left, CourseBlockData right) {
    if (left.id.isNotEmpty && left.id == right.id) {
      return true;
    }
    return noteKeyOf(left) == noteKeyOf(right);
  }

  void _clearRemoteState() {
    _semesterName = null;
    _semesterNames = const [];
    _studentName = null;
    _onlineCourses = const [];
    _courseTeachers = const {};
    // 课表都清空了，规则版本号也一并作废，免得下次 restore 拿它当「已是最新」。
    _cacheNeedsResync = false;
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
    _courseOverrides = <String, List<CourseOverride>>{};
    notifyListeners();
  }
}

/// 独立存档的课程备注：只存用户填写的内容，不依赖课程本体。
///
/// 键是稳定的课程身份指纹（见 [noteKeyOf]），换数据源 / 重新同步后仍能匹配，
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
