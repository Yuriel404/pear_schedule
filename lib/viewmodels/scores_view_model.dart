import 'dart:async';

import '../repositories/course_teacher_repository.dart';
import '../repositories/evaluation_completion_store.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/score_simulation_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/settings_repository.dart';
import 'session_actions.dart';
import '../models/cet_score_entry.dart';
import '../models/score_entry.dart';
import '../models/score_selection.dart';
import '../models/semester_score_merge.dart';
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
  final EvaluationCompletionStore _evaluationCompletions;
  ScoresViewModel(
    this._account,
    this._scores,
    this._session,
    this._courseTeachers,
    this._settings,
    this._schedule,
    this._simulations,
    this._evaluationCompletions,
  ) : super([
        _session,
        _account,
        _scores,
        _courseTeachers,
        _settings,
        _schedule,
        _simulations,
        _evaluationCompletions,
      ]) {
    _syncSelectedEntries(notify: false);
    unawaited(_evaluationCompletions.restore());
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

  static const List<Duration> _evaluationScoreRecheckDelays = [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 20),
  ];

  bool _evaluationRefreshRunning = false;
  DateTime? _lastEvaluationPageRefreshAt;

  Future<void> refreshScores() async {
    await _refreshScores();
    await _pruneResolvedEvaluations();
  }

  Future<void> _refreshScores({bool waitForInFlight = false}) =>
      _scores.refresh(
        isGraduateAccount: isGraduateAccount,
        includeCet: false,
        waitForInFlight: waitForInFlight,
      );

  /// 课程是否已由教务确认评教完成；成绩页据此把占位行显示为待出分。
  bool isEvaluationCompleted(ScoreEntry entry) {
    final accountKey = _account.lastLoginStudentId ?? '';
    if (accountKey.isEmpty) return false;
    return _evaluationCompletions.isCompleted(
      accountKey,
      EvaluationCompletionStore.courseKeyFor(
        courseCode: entry.courseCode,
        courseName: entry.courseName,
      ),
    );
  }

  /// 成绩列是否仍是“请评教”占位；“已评教”这类已解除占位的文本不算。
  bool isEvaluationPlaceholder(ScoreEntry entry) =>
      entry.score.contains('请评教') || entry.scoreFlag.contains('请评教');

  /// 是否还有“已确认评教、成绩列仍是请评教占位”的课程。
  bool get hasCompletedEvaluationPlaceholder {
    final accountKey = _account.lastLoginStudentId ?? '';
    if (accountKey.isEmpty) return false;
    return _scores.scores.any(
      (entry) =>
          isEvaluationPlaceholder(entry) && isEvaluationCompleted(entry),
    );
  }

  /// 评教完成后按 1、3、5、10、15、20 秒回查成绩，占位消失即停止。
  Future<void> refreshAfterEvaluation() async {
    if (_evaluationRefreshRunning) return;
    if (!isLoggedIn || !hasCompletedEvaluationPlaceholder) return;
    _evaluationRefreshRunning = true;
    try {
      for (final delay in _evaluationScoreRecheckDelays) {
        await Future<void>.delayed(delay);
        if (isDisposed || !isLoggedIn) return;
        await _refreshScores(waitForInFlight: true);
        await _pruneResolvedEvaluations();
        if (!hasCompletedEvaluationPlaceholder) return;
      }
    } finally {
      _evaluationRefreshRunning = false;
    }
  }

  /// 进入成绩页时静默补一次；30 秒内不重复触发。
  Future<void> refreshEvaluationPlaceholderIfNeeded() async {
    if (!isLoggedIn || !hasCompletedEvaluationPlaceholder) return;
    final now = DateTime.now();
    final last = _lastEvaluationPageRefreshAt;
    if (last != null &&
        now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _lastEvaluationPageRefreshAt = now;
    await refreshScores();
  }

  /// 真实成绩回来（或占位行消失）后，清掉对应课程的“已评教”记录。
  Future<void> _pruneResolvedEvaluations() async {
    final accountKey = _account.lastLoginStudentId ?? '';
    if (accountKey.isEmpty || lastError != null || _scores.scores.isEmpty) {
      return;
    }
    final stillPlaceholder = <String>{
      for (final entry in _scores.scores)
        if (isEvaluationPlaceholder(entry))
          EvaluationCompletionStore.courseKeyFor(
            courseCode: entry.courseCode,
            courseName: entry.courseName,
          ),
    };
    final resolved = [
      for (final key in _evaluationCompletions.completedKeys(accountKey))
        if (!stillPlaceholder.contains(key)) key,
    ];
    if (resolved.isNotEmpty) {
      await _evaluationCompletions.clearCompleted(accountKey, resolved);
    }
  }

  /// 用户主动刷新教师对照：先刷新当前学期，再补齐缺失的历史学期。
  ///
  /// 历史学期每个都要切一次教务的「当前学期」再抓课表，因此逐个间隔抓取，
  /// 最后切回当前学期。结果由调用方回显；失败不阻断已拿到的部分。
  Future<CourseTeacherSyncResult> refreshCourseTeachers() async {
    final current = await _courseTeachers.refreshCurrentSemester();
    var backfilled = 0;
    try {
      backfilled = await _session.backfillCourseTeachers(
        interval: const Duration(seconds: 1),
        retryEmpty: true,
      );
    } catch (_) {
      // 历史补齐失败不影响当前学期已经刷好的结果。
    }
    if (!current.succeeded && backfilled == 0) return current;
    final parts = <String>[
      if (current.succeeded) '当前学期 ${current.count} 门',
      if (backfilled > 0) '往期 $backfilled 个学期',
    ];
    return CourseTeacherSyncResult(
      count: current.count,
      message: parts.isEmpty ? '暂无教师信息' : '已同步${parts.join('、')}的教师',
      succeeded: current.succeeded || backfilled > 0,
    );
  }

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
        switch (_simulatedScoreFor(entry)) {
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

  /// 把当前学期课表里尚未出分的课程补成占位成绩条目。
  ///
  /// 只取教务来源的课程（自定义课程 / 考试本来就进不了成绩系统）；同一门课
  /// 在一周里有多个时段，按课程号 / 归一化基础课名去重。已有成绩的课程
  /// （包括成绩列暂时显示「成绩请评教」或「已评教」的行）不重复添加。
  List<ScoreEntry> _mergeCurrentSemesterCourses(List<ScoreEntry> scores) =>
      mergeCurrentSemesterCourses(
        scores: scores,
        courses: _schedule.scheduleCourses,
        semesterName: _schedule.semesterName,
      );

  // ---- 模拟成绩（仅供测试「如果这门课考了 X 分」）----

  List<String> _simulationKeysFor(ScoreEntry entry) => simulationKeysForEntry(
    entry,
    scheduleCourses: _schedule.scheduleCourses,
    scheduleSemesterName: _schedule.semesterName,
    otherScores: _scores.scores,
  );

  /// 取某行生效的模拟成绩，兼容旧版本按带分组名标题写下的键。
  ///
  /// 规范键上的未保存编辑（含撤销墓碑）优先级最高；旧键只作回退读取。
  String? _simulatedScoreFor(ScoreEntry entry) {
    final keys = _simulationKeysFor(entry);
    if (keys.isEmpty) return null;
    final primary = keys.first;
    if (_simulations.isPending(primary)) {
      return _simulations.scoreFor(primary);
    }
    final direct = _simulations.scoreFor(primary);
    if (direct != null) return direct;
    for (final key in keys.skip(1)) {
      final pending = _simulations.isPending(key);
      final value = _simulations.scoreFor(key);
      if (pending) {
        if (value != null) return value;
        continue;
      }
      if (value != null) return value;
    }
    return null;
  }

  /// 当前显示的分数：模拟显示开启且有模拟就用模拟值，否则用教务原值（无成绩时为空串）。
  String scoreOf(ScoreEntry entry) {
    if (!_simulations.simulationVisible) return entry.displayScore;
    return _simulatedScoreFor(entry) ?? entry.displayScore;
  }

  /// 模拟层是否正在套用到展示与统计（仅本次启动有效，不落盘）。
  bool get simulationVisible => _simulations.simulationVisible;
  set simulationVisible(bool value) => _simulations.simulationVisible = value;

  bool hasSimulatedScore(ScoreEntry entry) => _simulatedScoreFor(entry) != null;

  bool isSimulationPending(ScoreEntry entry) =>
      _simulationKeysFor(entry).any(_simulations.isPending);

  bool get hasPendingSimulations => _simulations.hasPending;
  bool get hasAnySimulation => _simulations.hasAnySimulation;

  void setSimulatedScore(ScoreEntry entry, String value) =>
      _simulations.setScore(entry.groupKey, value);

  void clearSimulatedScore(ScoreEntry entry) {
    for (final key in _simulationKeysFor(entry)) {
      _simulations.removeScore(key);
    }
  }

  Future<void> saveSimulations() async {
    await _simulations.save();
    await _runSimulationKeyMigration();
  }

  Future<void> clearAllSimulations() => _simulations.clearAll();

  bool _simulationMigrationScheduled = false;
  bool _simulationMigrationRunning = false;

  void _scheduleSimulationKeyMigration() {
    if (isDisposed ||
        _simulationMigrationScheduled ||
        _simulationMigrationRunning) {
      return;
    }
    _simulationMigrationScheduled = true;
    unawaited(
      Future<void>.microtask(() async {
        _simulationMigrationScheduled = false;
        if (isDisposed) return;
        await _runSimulationKeyMigration();
      }),
    );
  }

  Future<void> _runSimulationKeyMigration() async {
    if (_simulationMigrationRunning || isDisposed) return;
    final rows = _indexedRows;
    final canonicalKeys = {for (final entry in rows) entry.groupKey};
    final ownersByAlias = <String, Set<String>>{};
    for (final entry in rows) {
      for (final alias in _simulationKeysFor(entry)) {
        if (alias == entry.groupKey || canonicalKeys.contains(alias)) continue;
        ownersByAlias.putIfAbsent(alias, () => <String>{}).add(entry.groupKey);
      }
    }
    final aliasesByCanonical = <String, List<String>>{};
    for (final item in ownersByAlias.entries) {
      if (item.value.length != 1) continue;
      aliasesByCanonical
          .putIfAbsent(item.value.single, () => <String>[])
          .add(item.key);
    }
    if (aliasesByCanonical.isEmpty) return;
    _simulationMigrationRunning = true;
    try {
      await _simulations.migrateLegacyKeys(aliasesByCanonical);
    } catch (_) {
      // 旧键仍可被别名回退读取，下次数据变化时再试迁移。
    } finally {
      _simulationMigrationRunning = false;
    }
  }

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
      final score = parseScoreNumber(entry.displayScore);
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
    _scheduleSimulationKeyMigration();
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
