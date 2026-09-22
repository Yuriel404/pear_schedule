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

  LocalScheduleRepository(this._service, this._storage);
  final NjustJwcService _service;
  final PreferencesService _storage;
  bool _isRefreshing = false;
  String? _lastError;
  String? _semesterName;
  String? _studentName;
  List<String> _semesterNames = const [];
  List<CourseBlockData> _onlineCourses = const [];
  List<CourseBlockData> _customCourses = const [];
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
    _onlineCourses = _decodeCourses(prefs.getString(_onlineCoursesKey));
    _customCourses = _decodeCourses(prefs.getString(_customCoursesKey));
    _semesterName = prefs.getString(_semesterNameKey);
    _semesterNames = _decodeStringList(prefs.getString(_semesterNamesKey));
    _studentName = prefs.getString(_studentNameKey);
    notifyListeners();
  }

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
  static const _customCoursesKey = 'custom_courses';
  static const _semesterNameKey = 'semester_name';
  static const _semesterNamesKey = 'semester_names';
  static const _studentNameKey = 'student_name';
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
        return course.copyWith(
          id: identityKey,
          source: CourseDataSource.remote,
          note: existingNotes[identityKey] ?? course.note,
          // 按周次的备注同样要保留，否则每次同步都会丢掉。
          weekNotes: existingWeekNotes[identityKey] ?? course.weekNotes,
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
