import 'repository.dart';
import 'dart:convert';
import '../models/course_block_data.dart';
import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';

abstract class ScheduleRepository extends Repository {
  List<CourseBlockData> get scheduleCourses;
  List<CourseBlockData> get customCourses;
  List<CourseBlockData> get onlineCourses;
  List<String> get semesterNames;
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
  Future<void> refresh({String? semesterName});
  Future<void> addCustomCourse(CourseBlockData course);
  Future<void> updateCustomCourse(CourseBlockData course);
  Future<CourseBlockData> updateCourseNote(
    CourseBlockData course, {
    required String note,
    Set<int>? weeks,
    Set<int>? clearWeeks,
  });
  Future<void> deleteCustomCourse(String id);
}

class LocalScheduleRepository extends ScheduleRepository {
  @override
  List<CourseBlockData> get customCourses => List.unmodifiable(_customCourses);

  @override
  List<CourseBlockData> get onlineCourses => List.unmodifiable(_onlineCourses);

  @override
  List<String> get semesterNames => List.unmodifiable(_semesterNames);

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
    String? Function()? accountKeyProvider,
  }) : _accountKeyProvider = accountKeyProvider;
  final NjustJwcService _service;
  final PreferencesService _storage;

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
  @override
  List<CourseBlockData> get scheduleCourses {
    final merged = [...onlineCourses, ...customCourses]
      ..sort(_compareScheduleCourses);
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
    final prefs = await _storage.open();
    _accountKey = _nonEmpty(_accountKeyProvider?.call());

    // 先读当前学号的分档；学号未知时会落到全局键（旧数据 / 尚未归属的暂存区）。
    _customCourses = _decodeCourses(prefs.getString(_customCoursesKey));
    _courseNotes = _decodeNotes(prefs.getString(_courseNotesKey));

    // 一次性迁移：旧版本把自定义课程与备注存在不区分学号的全局键里。一旦能确定
    // 学号，就把它们归入该学号并删除全局键，避免以后切到别的学号时读到别人的数据。
    if (_accountKey != null) {
      await _migrateLegacyArchive(prefs);
    }

    _onlineCourses = _decodeCourses(prefs.getString(_onlineCoursesKey));
    _semesterName = prefs.getString(_semesterNameKey);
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
    final current = _accountKey;
    if (current == next) return;

    final prefs = await _storage.open();
    if (current == null) {
      // 首次归属：把当前内存里的内容（可能来自旧版本的全局键，也可能是登录前
      // 新增的自定义课程）整体归到该学号，而不是丢弃。
      _accountKey = next;
      await _persistCustomCourses();
      await _persistNotes();
      await prefs.remove(_legacyCustomCoursesKey);
      await prefs.remove(_legacyCourseNotesKey);
      notifyListeners();
      return;
    }

    // 换学号：旧学号的数据已经落在各自的分档里，这里只载入新学号的，
    // 因此不会读到上一个学号的备注与自定义课程。
    _accountKey = next;
    _customCourses = _decodeCourses(prefs.getString(_customCoursesKey));
    _courseNotes = _decodeNotes(prefs.getString(_courseNotesKey));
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
    await _persistOnlineState();
    notifyListeners();
  }

  @override
  Future<void> refresh({String? semesterName}) async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    _lastError = null;
    notifyListeners();
    try {
      await _refreshRemoteData(requestedTerm: semesterName);
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  static const _onlineCoursesKey = 'online_courses';

  /// 未分档阶段（或旧版本）使用的全局键，仅作为一次性迁移的来源。
  static const _legacyCustomCoursesKey = 'custom_courses';
  static const _legacyCourseNotesKey = 'course_notes';

  static const _semesterNameKey = 'semester_name';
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

  Future<void> _refreshRemoteData({String? requestedTerm}) async {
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
      );
      _studentName = result.studentName;
      _semesterName = result.semesterName;
      _semesterNames = result.semesterNames;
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
    final prefs = await _storage.open();
    await prefs.setString(
      _onlineCoursesKey,
      jsonEncode(_onlineCourses.map((course) => course.toJson()).toList()),
    );
    if (_semesterName != null) {
      await prefs.setString(_semesterNameKey, _semesterName!);
    } else {
      await prefs.remove(_semesterNameKey);
    }
    await prefs.setString(_semesterNamesKey, jsonEncode(_semesterNames));
    if (_studentName != null) {
      await prefs.setString(_studentNameKey, _studentName!);
    } else {
      await prefs.remove(_studentNameKey);
    }
  }

  Future<void> _persistCustomCourses() async {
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
