import 'dart:convert';

import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import 'preferences_service.dart';

/// 考试安排与成绩的「新增提醒」判定。
///
/// ## 它回答的问题
/// 每次同步（冷启动自动同步、启动静默刷新考试与成绩、手动刷新）之后，数据层
/// 都会拿到一份最新的考试 / 成绩列表。界面需要知道的是其中**哪些是这次才冒
/// 出来的**，而不是把整份列表再展示一遍——后者就是"每次进 App 都被旧成绩
/// 轰炸"的来源。
///
/// ## 三条过滤规则
/// 1. **未来的**（仅考试）：已经考完的不提醒，见 [ExamEntry.isUpcoming]；
/// 2. **当前学期的**（仅成绩）：只认 `schedule.semesterName` 对应的学期，
///    学期名还没拿到时一条都不提醒（否则历年成绩会被当成新增）；
/// 3. **新增的**：按稳定 key 与本地存档比对，提示过的不再提示。
///
/// ## 基线：取「应用初始化时本地已有的数据」
/// 冷启动恢复完本地缓存之后（[seedBaseline]，在任何联网刷新之前）把当时
/// 的考试 / 成绩登记为"已经知道"，之后每次同步只有没见过的才算新增。
///
/// 这样两种人都不吃亏：
/// - **老用户**：基线是本地缓存里的历史成绩，升级后不会被重弹一遍（这正是
///   "不要频繁收到之前的成绩提示"）；
/// - **新生 / 清过数据的设备**：基线是空的（本地本来就什么都没有），于是
///   **第一批成绩会全部提醒一次**，之后照常只提醒增量。
///
/// 成绩的 key 里带分数，所以改分会再提醒一次（成绩变化本身值得知道），
/// 分数稳定之后就不再打扰。
///
/// 提示过与否由调用方在**弹窗真正展示之后**调用 [markExamsShown] /
/// [markScoresShown] 落盘：弹窗没弹成（被别的弹窗挡住、权限被拒）时不算已读。
class ExamScoreAlertService {
  ExamScoreAlertService(this._storage, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final PreferencesService _storage;
  final DateTime Function() _now;

  static const _examSeenKey = 'exam_alert_seen_keys';
  static const _scoreSeenKey = 'score_alert_seen_keys';

  /// 「已经发过通知」的 key，与上面的「已经弹过窗」**分开记**。
  ///
  /// 两件事的时机不同：通知在后台就可能发出去了，而"进 App 贴脸弹一次"要等
  /// 用户真的打开应用。若共用一套 key，后台一发通知就把弹窗也吞掉了——
  /// 用户只看到通知栏一条，进 App 反而什么都不知道。
  static const _examNotifiedKey = 'exam_alert_notified_keys';
  static const _scoreNotifiedKey = 'score_alert_notified_keys';
  static const _examBaselineKey = 'exam_alert_baseline_done';
  static const _scoreBaselineKey = 'score_alert_baseline_done';

  /// 存档里最多保留多少个 key。
  ///
  /// 这些 key 只用于"这条提示过没有"，超出后丢掉最早的（一学期几十条考试与
  /// 成绩，这个量级足够几个学期不重样）。
  static const maxTrackedKeys = 600;

  /// 本次同步里「新增且尚未考完」的考试安排。
  Future<List<ExamEntry>> pendingExams(List<ExamEntry> exams) async {
    final now = _now();
    final upcoming = [
      for (final exam in exams)
        if (exam.isUpcoming(now)) exam,
    ];
    return _pending(
      upcoming,
      keyOf: _examKey,
      seenKey: _examSeenKey,
      notifiedKey: _examNotifiedKey,
      baselineKey: _examBaselineKey,
    );
  }

  /// 本次同步里「当前学期新增」的成绩。
  ///
  /// [currentSemester] 为空（课表还没同步出学期名）时一条都不提醒。
  Future<List<ScoreEntry>> pendingScores(
    List<ScoreEntry> scores, {
    required String? currentSemester,
  }) async {
    final current = [
      for (final entry in scores)
        if (_isCurrentTermScore(entry, currentSemester)) entry,
    ];
    return _pending(
      current,
      keyOf: _scoreKey,
      seenKey: _scoreSeenKey,
      notifiedKey: _scoreNotifiedKey,
      baselineKey: _scoreBaselineKey,
    );
  }

  /// 本次同步里「该提醒、且**还没发过通知**」的考试。
  ///
  /// 后台任务只用这一个入口决定要不要发通知：发过就不再发，避免同一条成绩
  /// 每 15 分钟弹一次通知。它**不影响弹窗判定**，所以用户进 App 仍然会看到
  /// 贴脸提醒（见 [pendingExams]）。
  Future<List<ExamEntry>> pendingExamNotifications(
    List<ExamEntry> exams,
  ) async {
    final pending = await pendingExams(exams);
    return _filterNotified(pending, _examKey, _examNotifiedKey);
  }

  /// 本次同步里「该提醒、且还没发过通知」的成绩。
  Future<List<ScoreEntry>> pendingScoreNotifications(
    List<ScoreEntry> scores, {
    required String? currentSemester,
  }) async {
    final pending = await pendingScores(
      scores,
      currentSemester: currentSemester,
    );
    return _filterNotified(pending, _scoreKey, _scoreNotifiedKey);
  }

  /// 考试提醒已经**弹窗**展示给用户后登记，之后不再弹。
  Future<void> markExamsShown(List<ExamEntry> exams) =>
      _markShown(_examSeenKey, [for (final exam in exams) _examKey(exam)]);

  /// 成绩提醒已经**弹窗**展示给用户后登记。
  Future<void> markScoresShown(List<ScoreEntry> scores) =>
      _markShown(_scoreSeenKey, [for (final entry in scores) _scoreKey(entry)]);

  /// 考试通知已经发出后登记，之后不再重复发同一条通知。
  Future<void> markExamsNotified(List<ExamEntry> exams) =>
      _markShown(_examNotifiedKey, [for (final exam in exams) _examKey(exam)]);

  /// 成绩通知已经发出后登记。
  Future<void> markScoresNotified(List<ScoreEntry> scores) => _markShown(
    _scoreNotifiedKey,
    [for (final entry in scores) _scoreKey(entry)],
  );

  /// 从待提醒列表里剔除「已经发过通知」的。
  Future<List<T>> _filterNotified<T>(
    List<T> candidates,
    String Function(T) keyOf,
    String notifiedKey,
  ) async {
    if (candidates.isEmpty) return const [];
    final prefs = await _storage.open();
    final notified = _readKeys(prefs.getString(notifiedKey));
    return [
      for (final candidate in candidates)
        if (!notified.contains(keyOf(candidate))) candidate,
    ];
  }

  /// 用「本地已有的」考试 / 成绩建立提醒基线。
  ///
  /// 调用时机很关键：冷启动恢复完本地缓存之后、任何联网刷新之前（`SessionActions
  /// .restoreCaches` 末尾）。基线的含义就是"本地已经有的"，联网拿到的才算新增。
  ///
  /// - 老用户：此刻是本地缓存 → 历史成绩不重弹；
  /// - 新生 / 清过数据的设备：此刻是空的 → 第一批数据会全部提醒一次。
  ///
  /// 重复调用没有副作用：已经建过基线就直接返回。
  Future<void> seedBaseline({
    required List<ExamEntry> exams,
    required List<ScoreEntry> scores,
    required String? currentSemester,
  }) async {
    final now = _now();
    final examKeys = [
      for (final exam in exams)
        if (exam.isUpcoming(now)) _examKey(exam),
    ];
    final scoreKeys = [
      for (final entry in scores)
        if (_isCurrentTermScore(entry, currentSemester)) _scoreKey(entry),
    ];
    // 注意：不能复用 _seed 逐个建——它靠 baseline 标记判重，第一次调用就把
    // 标记置好了，后面几份（通知那份）会被当成"已建过"而漏掉。
    final examDone = await _seed(
      seenKey: _examSeenKey,
      baselineKey: _examBaselineKey,
      keys: examKeys,
    );
    final scoreDone = await _seed(
      seenKey: _scoreSeenKey,
      baselineKey: _scoreBaselineKey,
      keys: scoreKeys,
    );
    if (examDone) {
      // 基线同样适用于通知：本地已有的这批数据既不该再弹窗，也不该再发通知。
      await _writeKeys(_examNotifiedKey, examKeys);
    }
    if (scoreDone) {
      await _writeKeys(_scoreNotifiedKey, scoreKeys);
    }
  }

  /// 清空全部提醒记录（换号 / 退出登录时用）：新账号的历史不该被旧账号的
  /// 已读记录影响，也不该在新账号登录后弹出旧账号的成绩。
  Future<void> reset() async {
    final prefs = await _storage.open();
    await prefs.remove(_examSeenKey);
    await prefs.remove(_scoreSeenKey);
    await prefs.remove(_examNotifiedKey);
    await prefs.remove(_scoreNotifiedKey);
    await prefs.remove(_examBaselineKey);
    await prefs.remove(_scoreBaselineKey);
  }

  Future<List<T>> _pending<T>(
    List<T> candidates, {
    required String Function(T) keyOf,
    required String seenKey,
    required String notifiedKey,
    required String baselineKey,
  }) async {
    final keys = [for (final item in candidates) keyOf(item)];
    final prefs = await _storage.open();
    // 兜底：正常启动时基线由 [seedBaseline] 在恢复本地缓存后建立；万一没走到
    // 那条路径（例如协议还没同意，本地缓存还没恢复），这里用"此刻的数据"
    // 补一次，同样一条都不弹——宁可漏一次，也不要把历史成绩整包弹出来。
    if (prefs.getBool(baselineKey) != true) {
      await prefs.setBool(baselineKey, true);
      await _writeKeys(seenKey, keys);
      // 通知那份同样按基线处理：这批本地数据不该再发一遍通知。
      await _writeKeys(notifiedKey, keys);
      return const [];
    }
    if (candidates.isEmpty) {
      return const [];
    }
    final seen = _readKeys(prefs.getString(seenKey));
    return [
      for (var index = 0; index < candidates.length; index++)
        if (!seen.contains(keys[index])) candidates[index],
    ];
  }

  /// 返回 true 表示**这次真的建了基线**（调用方据此决定是否同步写其它几份存档）。
  Future<bool> _seed({
    required String seenKey,
    required String baselineKey,
    required List<String> keys,
  }) async {
    final prefs = await _storage.open();
    if (prefs.getBool(baselineKey) == true) {
      return false;
    }
    await prefs.setBool(baselineKey, true);
    await _writeKeys(seenKey, keys);
    return true;
  }

  /// 是不是「当前学期、且已经出分」的成绩——成绩提醒只认这一类。
  ///
  /// 学期名还没拿到（课表还没同步出来）时一律不算：否则历年成绩会被当成
  /// 新增整包弹出来。分数为空的行是"还没出分"，也不算。
  bool _isCurrentTermScore(ScoreEntry entry, String? currentSemester) {
    final semester = currentSemester?.trim() ?? '';
    if (semester.isEmpty) {
      return false;
    }
    return entry.semester.trim() == semester && entry.score.trim().isNotEmpty;
  }

  Future<void> _markShown(String seenKey, List<String> keys) async {
    if (keys.isEmpty) {
      return;
    }
    await _writeKeys(seenKey, keys);
  }

  Future<void> _writeKeys(String seenKey, List<String> keys) async {
    final prefs = await _storage.open();
    final merged = _readKeys(prefs.getString(seenKey));
    merged.addAll(keys);
    final list = merged.toList();
    if (list.length > maxTrackedKeys) {
      list.removeRange(0, list.length - maxTrackedKeys);
    }
    await prefs.setString(seenKey, jsonEncode(list));
  }

  Set<String> _readKeys(String? raw) {
    if (raw == null || raw.isEmpty) {
      return <String>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return <String>{};
      }
      return {
        for (final item in decoded)
          if (item is String) item,
      };
    } on FormatException {
      // 存档写坏了就当没记录：最坏的结果是重弹一次，不影响功能。
      return <String>{};
    }
  }

  /// 考试的稳定 key：课程号 + 名称 + 时间 + 地点。
  ///
  /// 地点也进 key：教务调整考场是常事，换了教室值得再提醒一次。
  static String _examKey(ExamEntry exam) => [
    exam.courseCode,
    exam.courseName,
    exam.examTime,
    exam.examRoom,
  ].join('|');

  /// 成绩的稳定 key：学期 + 课程号 + 名称 + 分数 + 修读方式。
  ///
  /// 分数在 key 里：出分后会稳定下来不再提醒，但改分会再提醒一次。
  static String _scoreKey(ScoreEntry entry) => [
    entry.semester,
    entry.courseCode,
    entry.courseName,
    entry.score,
    entry.scoreFlag,
  ].join('|');
}
