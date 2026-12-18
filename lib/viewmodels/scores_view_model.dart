import '../models/course_block_data.dart';
import '../repositories/course_teacher_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/score_simulation_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/settings_repository.dart';
import 'session_actions.dart';
import '../models/cet_score_entry.dart';
import '../models/score_entry.dart';
import '../models/score_selection.dart';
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

  /// 进入成绩页时补齐**往期学期**的教师对照。
  ///
  /// 教师来自各学期课表，本地只有当前学期那一份，所以往期成绩一开始都是
  /// 没有教师的。这里按学期从近到远静默补，间隔比启动后台的 5 秒短：用户
  /// 正开着这一页，一学期等 5 秒太慢。补到的结果由仓库通知刷新界面；失败、
  /// 被打断都静默，下次进页再试（本次运行内空结果不重复抓）。
  Future<int> backfillSemesterTeachers({
    Duration interval = const Duration(seconds: 2),
  }) => _session.backfillCourseTeachers(interval: interval, retryEmpty: true);
  CetScoreEntry? get cetScore => _scores.cetScore;
  bool get hasScoresCache => _scores.hasScoresCache;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  bool get isRefreshing => _scores.isRefreshing;

  /// 最近一次成绩同步的错误；换号清空缓存后的中间态也会通过它识别。
  String? get lastError => _scores.lastError;
  List<ScoreEntry> get scores => _scores.scores;

  /// 是否原样列出每一条成绩记录（不合并正考 / 补考 / 重修）。
  bool get showAllScoreRecords => _settings.showAllScoreRecords;

  /// 展示与统计用视图。
  ///
  /// 在教务真实成绩之上做三件事：
  /// 1. 把当前学期课表里「还没出分」的课程补进来（按课程号去重、不重复已有成绩）；
  /// 2. 给每条记录编一个稳定身份（[ScoreEntry.recordId]），供勾选状态落位；
  /// 3. 套用模拟成绩覆盖（只影响展示与统计，绝不写回 [scores]）。
  ///
  /// 默认把同一学期、同一课程的多条记录合并成一条（`recordCount` 保留次数），
  /// 合并行显示的是**当前勾选的那条**（默认最高分），所以手动改选低分后列表
  /// 和统计给的是同一个数。用户在成绩页切到「显示全部」时原样返回每条记录，
  /// 每条都能单独勾选。原始 [scores] 始终全量保留。
  List<ScoreEntry> get displayScores =>
      _displayCache ??= _buildRows(withSimulation: true);

  /// 与 [displayScores] 同一套行，但不套用模拟成绩（分享用的成绩单图片拿它，
  /// 免得把「模拟」的分数印进图片里）。
  List<ScoreEntry> get officialScores =>
      _officialCache ??= _buildRows(withSimulation: false);

  List<ScoreEntry>? _displayCache;
  List<ScoreEntry>? _officialCache;
  List<ScoreEntry>? _indexedCache;

  /// 带记录身份的原始行（含本学期未出分的占位课程）。
  ///
  /// 勾选状态与展示行都从这里派生：先编号、再决定哪条计入，顺序不能反。
  List<ScoreEntry> get _indexedRows => _indexedCache ??= assignScoreRecordIds(
    _mergeCurrentSemesterCourses(_scores.scores),
  );

  List<ScoreEntry> _buildRows({required bool withSimulation}) {
    final indexed = _indexedRows;
    // 先补齐默认勾选（新课程勾最高分），再让「合并行」显示被勾选的那条。
    _syncSelectedEntries(notify: false);
    final rows = showAllScoreRecords ? indexed : _mergeRows(indexed);
    if (!withSimulation || !_simulations.simulationVisible) {
      return rows;
    }
    return [
      for (final entry in rows)
        switch (_simulations.scoreFor(entry.groupKey)) {
          null => entry,
          final value => entry.withSimulatedScore(value),
        },
    ];
  }

  /// 「显示最高分」模式：同一学期内的正考 / 补考 / 重修合成一行。
  ///
  /// 行里放的是这门课**当前勾选**的那条记录（没勾就是该学期的最高分），
  /// 因此勾了低分以后列表和统计不会各说各话。跨学期的重修仍各占一行，
  /// 原学期挂掉的那次不会被藏起来。
  List<ScoreEntry> _mergeRows(List<ScoreEntry> indexed) {
    final groups = <String, List<ScoreEntry>>{};
    for (final entry in indexed) {
      groups.putIfAbsent(entry.groupKey, () => <ScoreEntry>[]).add(entry);
    }
    return [
      for (final group in groups.values)
        _withGroupSize(_chosenRecord(group), group.length),
    ];
  }

  ScoreEntry _chosenRecord(List<ScoreEntry> group) {
    for (final entry in group) {
      if (_selection.isSelected(entry)) {
        return entry;
      }
    }
    return highestScoreEntry(group);
  }

  ScoreEntry _withGroupSize(ScoreEntry entry, int size) =>
      size <= 1 ? entry : entry.withRecordCount(size);

  void _invalidateScores() {
    _indexedCache = null;
    _displayCache = null;
    _officialCache = null;
  }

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

  /// 勾选簿：一门课（跨学期）最多勾一条记录，默认勾最高分。
  final ScoreSelection _selection = ScoreSelection();

  bool _includeCetScore = true;
  bool get includeCetScore => _includeCetScore;
  set includeCetScore(bool value) {
    if (_includeCetScore == value) return;
    _includeCetScore = value;
    notifyListeners();
  }

  /// 是否存在「同一门课不止一条成绩」（补考 / 重修）。
  ///
  /// 勾选规则已经收进「统计与综测规则」弹窗，成绩页的统计面板不再为了它
  /// 多占一行；这里保留事实查询，供后续需要提示的页面复用。
  bool get hasMultiRecordCourses {
    final seen = <String>{};
    for (final entry in _indexedRows) {
      if (!seen.add(entry.courseKey)) return true;
    }
    return false;
  }

  void _syncSelectedEntries({bool notify = true}) {
    final changed = _selection.sync(
      _indexedRows,
      selectByDefault: _shouldSelectScoreByDefault,
    );
    if (!changed || !notify || isDisposed) {
      return;
    }
    updateState(() {});
  }

  bool isSelected(ScoreEntry entry) => _selection.isSelected(entry);

  /// 勾选 / 取消一门课的一次成绩。
  ///
  /// 同一门课只能勾一个：勾了低分那条，高分那条自动取消；取消勾选则这门课
  /// 整体不计入统计。合并行显示的就是被勾选的那条，所以缓存要跟着失效。
  void setEntrySelected(ScoreEntry entry, bool selected) {
    if (isDisposed || entry.recordId.isEmpty) {
      return;
    }
    if (_selection.isSelected(entry) == selected) {
      return;
    }
    updateState(() {
      if (selected) {
        _selection.select(entry);
      } else {
        _selection.deselect(entry);
      }
      _invalidateScores();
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

    // 只累加被勾选的那条记录：同一门课的补考 / 重修即使分散在几个学期、
    // 在「显示全部记录」里各占一行，也只会被计入一次。
    final countedCourses = <String>{};
    for (final entry in entries) {
      if (!isSelected(entry)) {
        continue;
      }
      if (!countedCourses.add(entry.courseKey)) {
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

  int compareSemesterDescending(String left, String right) =>
      compareSemesterNames(left, right);

  /// 这门课**后来重修通过**的那条记录；没重修过、或者还没通过时返回 null。
  ///
  /// 教务把重修成绩挂在重修所在学期，原学期只剩那条不及格。成绩页按学期
  /// 分组，用户只看得到红着的那行，容易以为教务没登记通过——界面用这个
  /// 结果在那行标注「已重修通过」。
  ScoreEntry? retakePassOf(ScoreEntry entry) =>
      findLaterPassedAttempt(_scores.scores, entry);

  /// 这条及格记录是跨学期重修得来的（更早学期里挂过）。
  bool isRetakeEntry(ScoreEntry entry) => isRetakePass(_scores.scores, entry);

  @override
  void onDataChanged() {
    _invalidateScores();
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
