import 'dart:convert';

import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import 'preferences_service.dart';

/// 成绩提醒的存档槽位。
///
/// 弹窗与后台通知各自维护一份「上次看到的成绩表」：后台先跑不会把弹窗那份
/// 吞掉，反过来也一样。两边的判定规则完全一致，只是存档互不干扰。
enum ScoreAlertSlot {
  /// 进 App 时的贴脸弹窗。
  popup,

  /// 后台任务发出的系统通知。
  notification,
}

/// 考试安排与成绩的「新增提醒」判定。
///
/// ## 考试
/// 只提醒「未来且没提示过」的考试：按稳定 key 与本地存档比对，弹窗与通知
/// 各记一套，避免后台发过通知就吞掉进 App 时的弹窗。
///
/// ## 成绩：只看变动，不看学期
/// 教务成绩表用 `xsfs=all` 拉回来时，同一门课的正考 / 补考 / 重修是三条独立
/// 记录，而重修成绩挂在**开课学期**下。因此任何按学期、按出分日期的过滤都会
/// 漏掉后补的成绩。
///
/// 这里的判定只有两步：
/// 1. **首次成功拉取建立基线**：把整张表登记为“已看过”，本次不提醒；
/// 2. 之后每次拉取，按 `(学期, 课程号)` 分组、组内按 `分数|修读方式|学时`
///    做**多重集**比对：多出来的算新增，少掉的算移除。
///
/// 多重集而不是集合：补考又考了同一个分数时，组内会有两份完全相同的记录，
/// 用计数比对才能发现多了一条；用 `Set` 会把它吞掉。
///
/// ## 异常保护
/// 教务会话异常、页面改版、参数被拒时都可能返回不完整的表。一次消失太多
/// 记录绝不当作“成绩被删了”，而是保留旧快照等下次再比。
class ExamScoreAlertService {
  ExamScoreAlertService(this._storage, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final PreferencesService _storage;
  final DateTime Function() _now;

  static const _examSeenKey = 'exam_alert_seen_keys';

  /// 「已经发过通知」的考试 key，与「已经弹过窗」**分开记**。
  ///
  /// 两件事的时机不同：通知在后台就可能发出去了，而“进 App 贴脸弹一次”要等
  /// 用户真的打开应用。若共用一套 key，后台一发通知就把弹窗也吞掉了——
  /// 用户只看到通知栏一条，进 App 反而什么都不知道。
  static const _examNotifiedKey = 'exam_alert_notified_keys';
  static const _examBaselineKey = 'exam_alert_baseline_done';

  /// 成绩快照与基线按槽位分开存；键名带 v2，避免与旧的“按学期过滤”存档混用。
  static const _scoreSnapshotKeys = <ScoreAlertSlot, String>{
    ScoreAlertSlot.popup: 'score_alert_snapshot_v2_popup',
    ScoreAlertSlot.notification: 'score_alert_snapshot_v2_notification',
  };
  static const _scoreBaselineKeys = <ScoreAlertSlot, String>{
    ScoreAlertSlot.popup: 'score_alert_baseline_v2_popup',
    ScoreAlertSlot.notification: 'score_alert_baseline_v2_notification',
  };

  /// 旧版（按学期过滤）的存档键，只用于 reset 时清理。
  static const _legacyScoreKeys = <String>[
    'score_alert_seen_keys',
    'score_alert_notified_keys',
    'score_alert_baseline_done',
  ];

  /// 考试存档最多保留多少个 key。
  static const maxTrackedKeys = 600;

  /// 单次“消失”超过这个条数、且超过旧记录数的 [maxRemovedRatio]，
  /// 视为教务返回不全，不提醒也不覆盖快照。
  static const int maxRemovedRecords = 5;
  static const double maxRemovedRatio = 0.3;

  /// 本次同步里「新增且尚未考完」的考试安排。
  Future<List<ExamEntry>> pendingExams(List<ExamEntry> exams) async {
    final now = _now();
    final upcoming = [
      for (final exam in exams)
        if (exam.isUpcoming(now)) exam,
    ];
    return _pendingExams(upcoming);
  }

  /// 本次同步里「该提醒、且**还没发过通知**」的考试。
  Future<List<ExamEntry>> pendingExamNotifications(List<ExamEntry> exams) async {
    final pending = await pendingExams(exams);
    return _filterNotified(pending, _examKey, _examNotifiedKey);
  }

  /// 考试提醒已经**弹窗**展示给用户后登记，之后不再弹。
  Future<void> markExamsShown(List<ExamEntry> exams) =>
      _markShown(_examSeenKey, [for (final exam in exams) _examKey(exam)]);

  /// 考试通知已经发出后登记，之后不再重复发同一条通知。
  Future<void> markExamsNotified(List<ExamEntry> exams) =>
      _markShown(_examNotifiedKey, [for (final exam in exams) _examKey(exam)]);

  /// 用「本地已有的考试」建立提醒基线。
  ///
  /// 只在冷启动恢复缓存后、任何联网刷新之前调用。成绩不在这里建基线：
  /// 旧缓存可能是 `xsfs=max` 合并过的数据，拿它当基线会让升级后第一次
  /// `all` 拉取把补考 / 重修记录当成新增弹出来。成绩基线由
  /// [pendingScoreChanges] 在第一次成功拉取时建立。
  Future<void> seedBaseline({required List<ExamEntry> exams}) async {
    final now = _now();
    final examKeys = [
      for (final exam in exams)
        if (exam.isUpcoming(now)) _examKey(exam),
    ];
    final examDone = await _seed(
      seenKey: _examSeenKey,
      baselineKey: _examBaselineKey,
      keys: examKeys,
    );
    if (examDone) {
      // 基线同样适用于通知：本地已有的这批数据既不该再弹窗，也不该再发通知。
      await _writeKeys(_examNotifiedKey, examKeys);
    }
  }

  /// 本次拉取相对上次看到的成绩表有哪些变动。
  ///
  /// 返回空表示：尚未建立基线（本次只登记）、没有变动，或数据异常被跳过。
  /// 调用方在真正展示/通知之后再调用 [markScoreChangesHandled] 落快照。
  Future<List<ScoreChange>> pendingScoreChanges(
    List<ScoreEntry> scores, {
    ScoreAlertSlot slot = ScoreAlertSlot.popup,
  }) async {
    final prefs = await _storage.open();
    final baselineKey = _scoreBaselineKeys[slot]!;
    final snapshotKey = _scoreSnapshotKeys[slot]!;
    if (prefs.getBool(baselineKey) != true) {
      await prefs.setBool(baselineKey, true);
      await prefs.setString(snapshotKey, _encodeSnapshot(scores));
      return const [];
    }
    final previous = _decodeSnapshot(prefs.getString(snapshotKey));
    final current = _buildSnapshot(scores);
    final changes = [..._diffSnapshots(previous, current)];
    if (changes.isEmpty) {
      return const [];
    }
    final removed = changes.fold<int>(
      0,
      (sum, change) => sum + change.removed.length,
    );
    if (removed > maxRemovedRecords &&
        previous.total > 0 &&
        removed > previous.total * maxRemovedRatio) {
      // 返回的数据明显不完整：保留旧快照，什么都不提醒，等下次拿全再比。
      return const [];
    }
    return changes;
  }

  /// 这批变动已经展示（弹窗）或发出（通知）之后，把当前全量表记为基准。
  Future<void> markScoreChangesHandled(
    List<ScoreEntry> scores, {
    ScoreAlertSlot slot = ScoreAlertSlot.popup,
  }) async {
    final prefs = await _storage.open();
    await prefs.setBool(_scoreBaselineKeys[slot]!, true);
    await prefs.setString(_scoreSnapshotKeys[slot]!, _encodeSnapshot(scores));
  }

  /// 清空全部提醒记录（换号时用）：新账号的历史不该被旧账号的记录影响。
  Future<void> reset() async {
    final prefs = await _storage.open();
    await prefs.remove(_examSeenKey);
    await prefs.remove(_examNotifiedKey);
    await prefs.remove(_examBaselineKey);
    for (final key in _legacyScoreKeys) {
      await prefs.remove(key);
    }
    for (final key in _scoreSnapshotKeys.values) {
      await prefs.remove(key);
    }
    for (final key in _scoreBaselineKeys.values) {
      await prefs.remove(key);
    }
  }

  String _encodeSnapshot(Iterable<ScoreEntry> scores) {
    return jsonEncode([for (final entry in scores) entry.toJson()]);
  }

  _ScoreSnapshot _decodeSnapshot(String? raw) {
    if (raw == null || raw.isEmpty) {
      return _ScoreSnapshot.empty;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return _ScoreSnapshot.empty;
      }
      return _buildSnapshot([
        for (final item in decoded)
          if (item is Map)
            ScoreEntry.fromJson(Map<String, dynamic>.from(item)),
      ]);
    } catch (_) {
      // 存档写坏了就当没有基准：下一次拉取会重新建立，宁可漏一次。
      return _ScoreSnapshot.empty;
    }
  }

  _ScoreSnapshot _buildSnapshot(Iterable<ScoreEntry> scores) {
    final groups = <String, Map<String, List<ScoreEntry>>>{};
    for (final entry in scores) {
      final atoms = groups.putIfAbsent(
        entry.groupKey,
        () => <String, List<ScoreEntry>>{},
      );
      atoms.putIfAbsent(_atomOf(entry), () => <ScoreEntry>[]).add(entry);
    }
    return _ScoreSnapshot(groups);
  }

  List<ScoreChange> _diffSnapshots(
    _ScoreSnapshot previous,
    _ScoreSnapshot current,
  ) {
    final groupKeys = <String>{
      ...previous.groups.keys,
      ...current.groups.keys,
    };
    final changes = <ScoreChange>[];
    for (final groupKey in groupKeys) {
      final oldAtoms =
          previous.groups[groupKey] ?? const <String, List<ScoreEntry>>{};
      final newAtoms =
          current.groups[groupKey] ?? const <String, List<ScoreEntry>>{};
      final added = <ScoreEntry>[];
      final removed = <ScoreEntry>[];
      for (final atom in <String>{...oldAtoms.keys, ...newAtoms.keys}) {
        final oldList = oldAtoms[atom] ?? const <ScoreEntry>[];
        final newList = newAtoms[atom] ?? const <ScoreEntry>[];
        if (newList.length > oldList.length) {
          added.addAll(newList.sublist(oldList.length));
        } else if (oldList.length > newList.length) {
          removed.addAll(oldList.sublist(newList.length));
        }
      }
      if (added.isEmpty && removed.isEmpty) {
        continue;
      }
      final sample = added.isNotEmpty ? added.first : removed.first;
      changes.add(
        ScoreChange(
          semester: sample.semester,
          courseCode: sample.courseCode,
          courseName: sample.courseName,
          added: added,
          removed: removed,
        ),
      );
    }
    return changes;
  }

  /// 一条记录的「值指纹」：分数 + 修读方式 + 总学时。
  ///
  /// 学时进指纹，是因为补考与重修可能同分但学时不同（实测重修那条学时为 0）；
  /// 三者都相同的记录只能靠计数区分，这正是多重集比较的用处。
  static String _atomOf(ScoreEntry entry) => [
    entry.score.trim(),
    entry.scoreFlag.trim(),
    entry.totalHours.trim(),
  ].join('|');

  /// 从待提醒列表里剔除「已经发过通知」的考试。
  Future<List<ExamEntry>> _filterNotified(
    List<ExamEntry> candidates,
    String Function(ExamEntry) keyOf,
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

  Future<List<ExamEntry>> _pendingExams(List<ExamEntry> upcoming) async {
    final keys = [for (final exam in upcoming) _examKey(exam)];
    final prefs = await _storage.open();
    // 兜底：正常启动时基线由 [seedBaseline] 在恢复本地缓存后建立；万一没走到
    // 那条路径（例如协议还没同意，本地缓存还没恢复），这里用"此刻的数据"
    // 补一次，同样一条都不弹——宁可漏一次，也不要把历史考试整包弹出来。
    if (prefs.getBool(_examBaselineKey) != true) {
      await prefs.setBool(_examBaselineKey, true);
      await _writeKeys(_examSeenKey, keys);
      await _writeKeys(_examNotifiedKey, keys);
      return const [];
    }
    if (upcoming.isEmpty) {
      return const [];
    }
    final seen = _readKeys(prefs.getString(_examSeenKey));
    return [
      for (var index = 0; index < upcoming.length; index++)
        if (!seen.contains(keys[index])) upcoming[index],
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
}

/// 按 `(学期, 课程号)` 分组、组内按值指纹计数的成绩快照。
class _ScoreSnapshot {
  const _ScoreSnapshot(this.groups);

  static const empty = _ScoreSnapshot({});

  final Map<String, Map<String, List<ScoreEntry>>> groups;

  int get total => groups.values.fold(
    0,
    (sum, atoms) =>
        sum + atoms.values.fold(0, (count, entries) => count + entries.length),
  );
}
