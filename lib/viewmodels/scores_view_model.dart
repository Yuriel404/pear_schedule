import '../models/course_block_data.dart';
import '../repositories/course_teacher_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/score_simulation_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/settings_repository.dart';
import 'session_actions.dart';
import '../models/cet_score_entry.dart';
import '../models/score_entry.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';

// 成绩折算函数已下沉到 `ScoreEntry` 所在模型文件（成绩页与选课汇总共用），
// 这里继续导出，现有 import 不需要改。
export '../models/score_entry.dart' show parseScoreNumber;

class ScoresViewModel extends ViewModel {
  final ScoresRepository _scores;
  final SessionActions _session;
  final CourseTeacherRepository _courseTeachers;
  final SettingsRepository _settings;
  final ScheduleRepository _schedule;
  final ScoreSimulationRepository _simulations;
  ScoresViewModel(
    this._account,
    this._scores,
    this._session,
    this._courseTeachers,
    this._settings,
    this._schedule,
    this._simulations,
  ) : super([
      _session,
      _account,
      _scores,
      _courseTeachers,
      _settings,
      _schedule,
      _simulations,
    ]) {
    _syncSelectedEntries(notify: false);
  }
  final AccountRepository _account;

  /// 某门课的任课教师。
  ///
  /// 教务成绩表不保证有教师列，所以主力是课表里攒下的对照表
  /// （按学期存「课程号 → 教师」，见 `CourseTeacherRepository`）；
  /// 成绩里自带教师时优先用它。查不到返回 null，界面就只显示课程名。
  String? teacherOf(ScoreEntry entry) {
    if (entry.teacher.isNotEmpty) return entry.teacher;
    return _courseTeachers.teacherOf(entry.semester, entry.courseCode);
  }

  /// 用户主动重新抓**当前学期**的课表并更新教师对照；结果由调用方回显。
  ///
  /// 历史学期不在这里抓：那要逐个学期拉课表、每次 5 秒间隔，由启动后的
  /// 后台补齐负责，免得用户在成绩页干等。
  Future<CourseTeacherSyncResult> refreshCourseTeachers() =>
      _courseTeachers.refreshCurrentSemester();
  CetScoreEntry? get cetScore => _scores.cetScore;
  bool get hasScoresCache => _scores.hasScoresCache;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  List<ScoreEntry> get scores => _scores.scores;

  /// 是否原样列出每一条成绩记录（不合并正考 / 补考 / 重修）。
  bool get showAllScoreRecords => _settings.showAllScoreRecords;

  /// 展示与统计用视图。
  ///
  /// 在教务真实成绩之上做两件事：
  /// 1. 把当前学期课表里「还没出分」的课程补进来（按课程号去重、不重复已有成绩）；
  /// 2. 套用模拟成绩覆盖（只影响展示与统计，绝不写回 [scores]）。
  ///
  /// 默认把同一学期、同一课程的多条记录合并成一条（`recordCount` 保留次数）；
  /// 用户在成绩页切到「显示全部」时原样返回每条记录。原始 [scores] 始终全量保留。
  List<ScoreEntry> get displayScores {
    final cached = _displayCache;
    if (cached != null) return cached;
    final merged = _mergeCurrentSemesterCourses(_scores.scores);
    if (!_simulations.simulationVisible) {
      // 关闭模拟显示：保留「本学期未出分课程」的补齐，但不套用任何模拟值。
      return _displayCache = showAllScoreRecords
          ? merged
          : collapseScoreEntries(merged);
    }
    final simulated = [
      for (final entry in merged)
        switch (_simulations.scoreFor(entry.groupKey)) {
          null => entry,
          final value => entry.withSimulatedScore(value),
        },
    ];
    return _displayCache = showAllScoreRecords
        ? simulated
        : collapseScoreEntries(simulated);
  }

  List<ScoreEntry>? _displayCache;

  /// 当前学期的课程身份集合：课程号优先，缺失时退回课程名。
  String _courseIdentity(String code, String name) {
    final trimmed = code.trim();
    return trimmed.isNotEmpty ? 'code:$trimmed' : 'name:${name.trim()}';
  }

  /// 把当前学期课表里尚未出分的课程补成占位成绩条目。
  ///
  /// 只取教务来源的课程（自定义课程 / 考试本来就进不了成绩系统）；同一门课
  /// 在一周里有多个时段，按课程身份去重。已有成绩的课程不重复添加。
  List<ScoreEntry> _mergeCurrentSemesterCourses(List<ScoreEntry> scores) {
    final semester = _schedule.semesterName?.trim() ?? '';
    if (semester.isEmpty) return scores;
    final courses = _schedule.scheduleCourses;
    if (courses.isEmpty) return scores;

    final seen = <String>{};
    for (final entry in scores) {
      if (entry.semester.trim() == semester) {
        seen.add(_courseIdentity(entry.courseCode, entry.courseName));
      }
    }

    final additions = <ScoreEntry>[];
    for (final course in courses) {
      if (course.source != CourseDataSource.remote) continue;
      final identity = _courseIdentity(course.courseCode, course.title);
      if (seen.contains(identity)) continue;
      seen.add(identity);
      additions.add(
        ScoreEntry(
          semester: semester,
          courseCode: course.courseCode.trim(),
          courseName: course.title.trim(),
          score: '',
          scoreFlag: '',
          credit: course.credit.trim(),
          totalHours: '',
          assessmentMethod: '',
          courseAttribute: '',
          courseNature: '',
          teacher: course.teacher.trim(),
        ),
      );
    }
    if (additions.isEmpty) return scores;
    return [...scores, ...additions];
  }

  // ---- 模拟成绩（仅供测试「如果这门课考了 X 分」）----

  /// 当前显示的分数：模拟显示开启且有模拟就用模拟值，否则用教务原值（无成绩时为空串）。
  String scoreOf(ScoreEntry entry) {
    if (!_simulations.simulationVisible) return entry.score;
    return _simulations.scoreFor(entry.groupKey) ?? entry.score;
  }

  /// 模拟层是否正在套用到展示与统计（仅本次启动有效，不落盘）。
  bool get simulationVisible => _simulations.simulationVisible;
  set simulationVisible(bool value) => _simulations.simulationVisible = value;

  bool hasSimulatedScore(ScoreEntry entry) =>
      _simulations.scoreFor(entry.groupKey) != null;

  bool isSimulationPending(ScoreEntry entry) =>
      _simulations.isPending(entry.groupKey);

  bool get hasPendingSimulations => _simulations.hasPending;
  bool get hasAnySimulation => _simulations.hasAnySimulation;

  void setSimulatedScore(ScoreEntry entry, String value) =>
      _simulations.setScore(entry.groupKey, value);

  void clearSimulatedScore(ScoreEntry entry) =>
      _simulations.removeScore(entry.groupKey);

  Future<void> saveSimulations() => _simulations.save();
  Future<void> clearAllSimulations() => _simulations.clearAll();

  bool get isLoading => _account.isLoading || _session.running;
  Set<String> _selectedEntryKeys = <String>{};
  Set<String> _knownEntryKeys = <String>{};
  bool _includeCetScore = true;
  bool get includeCetScore => _includeCetScore;
  set includeCetScore(bool value) {
    if (_includeCetScore == value) return;
    _includeCetScore = value;
    notifyListeners();
  }

  void _syncSelectedEntries({bool notify = true}) {
    final entries = displayScores;
    final validKeys = {for (final entry in entries) entry.groupKey};
    if (_setEquals(_knownEntryKeys, validKeys)) {
      return;
    }
    final previousKeys = _knownEntryKeys;
    _knownEntryKeys = validKeys;
    final nextSelected = _selectedEntryKeys.intersection(validKeys);
    for (final entry in entries) {
      if (!previousKeys.contains(entry.groupKey) &&
          _shouldSelectScoreByDefault(entry)) {
        nextSelected.add(entry.groupKey);
      }
    }
    if (_setEquals(_selectedEntryKeys, nextSelected)) {
      return;
    }
    if (!notify || isDisposed) {
      _selectedEntryKeys = nextSelected;
      return;
    }
    updateState(() {
      _selectedEntryKeys = nextSelected;
    });
  }

  bool _setEquals(Set<String> left, Set<String> right) {
    if (left.length != right.length) {
      return false;
    }
    for (final item in left) {
      if (!right.contains(item)) {
        return false;
      }
    }
    return true;
  }

  bool isSelected(ScoreEntry entry) {
    return _selectedEntryKeys.contains(entry.groupKey);
  }

  void setEntrySelected(ScoreEntry entry, bool selected) {
    if (isDisposed) {
      return;
    }
    final key = entry.groupKey;
    updateState(() {
      if (selected) {
        _selectedEntryKeys.add(key);
      } else {
        _selectedEntryKeys.remove(key);
      }
    });
  }

  double? _parseCredit(String value) {
    final normalized = value.trim().replaceAll(',', '.');
    return double.tryParse(normalized);
  }

  SemesterStats buildStats(
    Iterable<ScoreEntry> entries, {
    CetScoreEntry? cetScore,
  }) {
    var totalCredits = 0.0;
    var weightedScoreSum = 0.0;
    var weightedGpaSum = 0.0;
    var totalWeight = 0.0;

    // 统计始终按课程去重：显示全部记录时同一门课会有多行，学分与 GPA
    // 只能算一次。
    for (final entry in collapseScoreEntries(entries)) {
      if (!isSelected(entry)) {
        continue;
      }
      final score = parseScoreNumber(entry.score);
      final credit = _parseCredit(entry.credit);
      if (score == null) {
        continue;
      }

      final weight = (credit != null && credit > 0) ? credit : 1.0;
      if (credit != null && credit > 0) {
        totalCredits += credit;
      }
      totalWeight += weight;
      weightedScoreSum += score * weight;
      weightedGpaSum += gpaFromNumericScore(score) * weight;
    }

    if (cetScore != null && includeCetScore) {
      const cetCredit = 8.0;
      final cetNumericScore = cetScore.normalizedScore;
      totalCredits += cetCredit;
      totalWeight += cetCredit;
      weightedScoreSum += cetNumericScore * cetCredit;
      weightedGpaSum += gpaFromNumericScore(cetNumericScore) * cetCredit;
    }

    final divisor = totalWeight;
    return SemesterStats(
      totalCredits: totalCredits,
      averageScore: divisor > 0 ? weightedScoreSum / divisor : null,
      gpa: divisor > 0 ? weightedGpaSum / divisor : null,
    );
  }

  Map<String, List<ScoreEntry>> groupBySemester(List<ScoreEntry> entries) {
    final result = <String, List<ScoreEntry>>{};
    for (final entry in entries) {
      final semester = entry.semester.isEmpty ? '未分类学期' : entry.semester;
      result.putIfAbsent(semester, () => <ScoreEntry>[]);
      result[semester]!.add(entry);
    }
    return result;
  }

  int compareSemesterDescending(String left, String right) {
    final graduateLeft = RegExp(r'^第\s*(\d+)\s*学期$').firstMatch(left.trim());
    final graduateRight = RegExp(r'^第\s*(\d+)\s*学期$').firstMatch(right.trim());
    if (graduateLeft != null || graduateRight != null) {
      final leftValue = graduateLeft == null
          ? 0
          : int.tryParse(graduateLeft.group(1)!) ?? 0;
      final rightValue = graduateRight == null
          ? 0
          : int.tryParse(graduateRight.group(1)!) ?? 0;
      if (leftValue != rightValue) {
        return rightValue.compareTo(leftValue);
      }
      return right.compareTo(left);
    }

    final leftParts = left.split('-').map(int.tryParse).toList();
    final rightParts = right.split('-').map(int.tryParse).toList();
    for (var i = 0; i < 3; i++) {
      final leftValue = i < leftParts.length ? (leftParts[i] ?? 0) : 0;
      final rightValue = i < rightParts.length ? (rightParts[i] ?? 0) : 0;
      if (leftValue != rightValue) {
        return rightValue.compareTo(leftValue);
      }
    }
    return right.compareTo(left);
  }

  @override
  void onDataChanged() {
    _displayCache = null;
    _syncSelectedEntries();
    super.onDataChanged();
  }
}

double gpaFromNumericScore(double score) {
  if (score < 60) {
    return 0;
  }
  if (score < 64) {
    return 1;
  }
  if (score < 68) {
    return 1.5;
  }
  if (score < 72) {
    return 2.0;
  }
  if (score < 75) {
    return 2.3;
  }
  if (score < 78) {
    return 2.7;
  }
  if (score < 82) {
    return 3.0;
  }
  if (score < 85) {
    return 3.3;
  }
  if (score < 90) {
    return 3.7;
  }
  return 4.0;
}

bool _shouldSelectScoreByDefault(ScoreEntry entry) {
  return !(entry.courseNature.trim() == '通识教育选修课' ||
      entry.courseName.contains('专用英语') ||
      entry.courseName.contains('通用英语'));
}


class SemesterStats {
  const SemesterStats({
    required this.totalCredits,
    required this.averageScore,
    required this.gpa,
  });

  final double totalCredits;
  final double? averageScore;
  final double? gpa;
}
