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
/// 1. **首次看到某个学号的成绩表时建立基线**：把整张表登记为该学号的
///    “已看过”，本次不提醒；
/// 2. 之后每次拉取，按 `(学期, 课程号)` 分组、组内按 `分数|修读方式|学时`
///    做**多重集**比对：多出来的算新增，少掉的算移除。
///
/// 快照按学号分档保存，不同学号的成绩永远不互相比较：换号后新学号只有自己的
/// 基线（首次拉取只登记、不提醒），换回旧学号时也只会和它自己上次的成绩表比。
/// 当前学号由账号仓库注入（[ExamScoreAlertService] 的 `studentIdProvider`），
/// 调用方也可以显式传入，避免异步处理弹窗期间切换账号写错档。
///
/// 多重集而不是集合：补考又考了同一个分数时，组内会有两份完全相同的记录，
/// 用计数比对才能发现多了一条；用 `Set` 会把它吞掉。
///
/// ## 异常保护
/// 教务会话异常、页面改版、参数被拒时都可能返回不完整的表。一次消失太多
/// 记录绝不当作“成绩被删了”，而是保留旧快照等下次再比。
class ExamScoreAlertService {
  ExamScoreAlertService(
    this._storage, {
    DateTime Function()? now,
    String? Function()? studentIdProvider,
  }) : _now = now ?? DateTime.now,
       _studentIdProvider = studentIdProvider;

  final PreferencesService _storage;
  final DateTime Function() _now;

  /// 当前学号（由账号仓库注入）。学号是成绩快照的归属主体：换号时用它定位
  /// 到各自的分档，绝不会拿 A 的成绩表和 B 比较。
  final String? Function()? _studentIdProvider;

  static const _examSeenKey = 'exam_alert_seen_keys';

  /// 「已经发过通知」的考试 key，与「已经弹过窗」**分开记**。
  ///
  /// 两件事的时机不同：通知在后台就可能发出去了，而“进 App 贴脸弹一次”要等
  /// 用户真的打开应用。若共用一套 key，后台一发通知就把弹窗也吞掉了——
  /// 用户只看到通知栏一条，进 App 反而什么都不知道。
  static const _examNotifiedKey = 'exam_alert_notified_keys';
  static const _examBaselineKey = 'exam_alert_baseline_done';

  /// 成绩快照按槽位存成「学号 → 成绩列表」的分档表，键名带 v3；每个学号
  /// 只和自己的历史比较，旧版无学号归属的快照不再读取。
  static const _scoreSnapshotKeys = <ScoreAlertSlot, String>{
    ScoreAlertSlot.popup: 'score_alert_snapshot_v3_popup',
    ScoreAlertSlot.notification: 'score_alert_snapshot_v3_notification',
  };

  /// 应用中心轮播用的「新增」存档键：按学号分档，记录已在轮播里展示过的
  /// 考试 key 与成绩记录指纹。弹窗关闭会消费 [pendingExams]，这里必须独立
  /// 保存，否则轮播就再也看不到已经弹过的内容。
  static const _carouselExamSeenKey = 'exam_alert_carousel_exam_keys';
  static const _carouselScoreSeenKey = 'exam_alert_carousel_score_seen';
  static const _carouselScoreSnapshotKey = 'exam_alert_carousel_score_snapshot';

  /// 旧版存档键，只用于清理：v1 按学期过滤；v2 不含学号，直接和当前账号
  /// 比较会把别人的成绩当成“被移除”，升级后一律丢弃。
  static const _legacyScoreKeys = <String>[
    'score_alert_seen_keys',
    'score_alert_notified_keys',
    'score_alert_baseline_done',
    'score_alert_snapshot_v2_popup',
    'score_alert_snapshot_v2_notification',
    'score_alert_baseline_v2_popup',
    'score_alert_baseline_v2_notification',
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
  Future<List<ExamEntry>> pendingExamNotifications(
    List<ExamEntry> exams,
  ) async {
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
  /// 返回空表示：该学号尚未建立基线（本次只登记）、没有变动，或数据异常被跳过。
  /// 调用方在真正展示/通知之后再调用 [markScoreChangesHandled] 落快照。
  ///
  /// [studentId] 缺省时取构造时注入的当前学号；显式传入用于把一次弹窗/通知的
  /// 处理牢牢绑定到它所属的学号上，异步展示期间切换账号也不会写进别人的分档。
  Future<List<ScoreChange>> pendingScoreChanges(
    List<ScoreEntry> scores, {
    ScoreAlertSlot slot = ScoreAlertSlot.popup,
    String? studentId,
  }) async {
    final prefs = await _storage.open();
    final snapshotKey = _scoreSnapshotKeys[slot]!;
    final owner = _resolveStudentId(studentId);
    final raw = prefs.getString(snapshotKey);
    final archive = _decodeArchive(raw);
    final previousEntries = archive[owner];
    if (previousEntries == null) {
      // 这个学号第一次出现：只登记本次成绩表作为它的基线，不和任何其他
      // 学号（或旧版无归属快照）比较。
      archive[owner] = List<ScoreEntry>.of(scores);
      await prefs.setString(snapshotKey, _encodeArchive(archive));
      await _removeLegacyScoreState(prefs);
      return const [];
    }
    if (scores.isEmpty) {
      // 仓库已约定空列表不代表成绩被删；这里的空表同样可能只是换号时清缓存
      // 的中间态，不拿它和旧快照比较，更不能把它写成新基线。
      return const [];
    }
    final previous = _buildSnapshot(previousEntries);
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
  ///
  /// 只更新该次变动所属学号的分档；[studentId] 的约定见 [pendingScoreChanges]。
  Future<void> markScoreChangesHandled(
    List<ScoreEntry> scores, {
    ScoreAlertSlot slot = ScoreAlertSlot.popup,
    String? studentId,
  }) async {
    final prefs = await _storage.open();
    final snapshotKey = _scoreSnapshotKeys[slot]!;
    final owner = _resolveStudentId(studentId);
    final archive = _decodeArchive(prefs.getString(snapshotKey));
    archive[owner] = List<ScoreEntry>.of(scores);
    await prefs.setString(snapshotKey, _encodeArchive(archive));
  }

  /// 应用中心轮播：本次新增、还没在轮播里展示过的考试（按学号分档）。
  ///
  /// 与弹窗的「已提示」互相独立：弹窗关掉不会吞掉轮播，轮播翻过也不会
  /// 吞掉弹窗。首次看到某学号时只登记基线，不把整张历史考试表当新增。
  Future<List<ExamEntry>> newExamsForCarousel(
    List<ExamEntry> exams, {
    String? studentId,
  }) async {
    final owner = _resolveStudentId(studentId);
    final prefs = await _storage.open();
    final archive = _decodeKeyArchive(prefs.getString(_carouselExamSeenKey));
    final current = [
      for (final exam in exams)
        if (exam.isUpcoming(_now())) _examKey(exam),
    ];
    final previous = archive[owner];
    if (previous == null) {
      archive[owner] = current;
      await prefs.setString(
        _carouselExamSeenKey,
        _encodeKeyArchive(archive, maxTrackedKeys),
      );
      return const [];
    }
    final seen = previous.toSet();
    final added = <ExamEntry>[];
    for (final exam in exams) {
      if (!exam.isUpcoming(_now())) continue;
      if (seen.contains(_examKey(exam))) continue;
      added.add(exam);
    }
    return added;
  }

  /// 轮播里已经翻过的考试登记为已展示，之后不再进轮播。
  Future<void> markCarouselExamsShown(
    List<ExamEntry> exams, {
    String? studentId,
  }) async {
    if (exams.isEmpty) return;
    final owner = _resolveStudentId(studentId);
    final prefs = await _storage.open();
    final archive = _decodeKeyArchive(prefs.getString(_carouselExamSeenKey));
    final list = [...?archive[owner]];
    final existing = list.toSet();
    for (final exam in exams) {
      final key = _examKey(exam);
      if (existing.add(key)) list.add(key);
    }
    archive[owner] = list;
    await prefs.setString(
      _carouselExamSeenKey,
      _encodeKeyArchive(archive, maxTrackedKeys),
    );
  }

  /// 应用中心轮播：本次相对上次新增的成绩记录。
  ///
  /// 返回的是展平后的新增记录（同一门课补考出了新分也算一条），已展示过
  /// 的记录按学号记在 [_carouselScoreSeenKey]，不会因为弹窗关闭而重复或丢失。
  /// 首次看到某学号只建立基线，不把历史成绩整表当新增。
  Future<List<ScoreEntry>> newScoresForCarousel(
    List<ScoreEntry> scores, {
    String? studentId,
  }) async {
    final owner = _resolveStudentId(studentId);
    final prefs = await _storage.open();
    final seenArchive = _decodeKeyArchive(
      prefs.getString(_carouselScoreSeenKey),
    );
    final snapshotArchive = _decodeSnapshotArchive(
      prefs.getString(_carouselScoreSnapshotKey),
    );
    final snapshot = _buildSnapshot(scores);
    final previous = snapshotArchive[owner];
    if (previous == null) {
      await _writeCarouselScoreSnapshot(prefs, owner, scores, snapshotArchive);
      return const [];
    }
    if (scores.isEmpty) return const [];
    final previousSnapshot = _scoreSnapshotFromJson(previous);
    final changes = _diffSnapshots(previousSnapshot, snapshot);
    final removed = changes.fold<int>(
      0,
      (sum, change) => sum + change.removed.length,
    );
    if (removed > maxRemovedRecords &&
        previousSnapshot.total > 0 &&
        removed > previousSnapshot.total * maxRemovedRatio) {
      return const [];
    }
    final seen = seenArchive[owner]?.toSet() ?? <String>{};
    final added = <ScoreEntry>[];
    for (final change in changes) {
      for (final entry in change.added) {
        if (seen.add(_scoreCarouselKey(entry))) added.add(entry);
      }
    }
    if (added.isEmpty) {
      // 没有新增也把快照推进到最新，避免“被移除”的记录反复参与比对。
      await _writeCarouselScoreSnapshot(prefs, owner, scores, snapshotArchive);
      return const [];
    }
    return added;
  }

  /// 轮播里已经翻过的成绩登记为已展示。
  Future<void> markCarouselScoresShown(
    List<ScoreEntry> scores, {
    String? studentId,
  }) async {
    if (scores.isEmpty) return;
    final owner = _resolveStudentId(studentId);
    final prefs = await _storage.open();
    final archive = _decodeKeyArchive(prefs.getString(_carouselScoreSeenKey));
    final list = [...?archive[owner]];
    final existing = list.toSet();
    for (final entry in scores) {
      final key = _scoreCarouselKey(entry);
      if (existing.add(key)) list.add(key);
    }
    archive[owner] = list;
    await prefs.setString(
      _carouselScoreSeenKey,
      _encodeKeyArchive(archive, maxTrackedKeys),
    );
  }

  /// 应用中心提醒面板：读取该学号曾在轮播里展示过的考试与成绩（已读档案）。
  ///
  /// 轮播条只放「新增未读」；用户关掉轮播或条目录过之后，仍需要一个入口
  /// 主动查看过去提醒过的内容。这里按 seen 档案里的 key 反查当前数据，
  /// 不再触发任何写入；返回结果按「未读在前、已读在后」的展示交给调用方。
  Future<({List<ExamEntry> exams, List<ScoreEntry> scores})>
  reviewedForCarousel(
    List<ExamEntry> exams,
    List<ScoreEntry> scores, {
    String? studentId,
  }) async {
    final owner = _resolveStudentId(studentId);
    final prefs = await _storage.open();
    final examSeen = _decodeKeyArchive(
      prefs.getString(_carouselExamSeenKey),
    )[owner]?.toSet() ?? const <String>{};
    final scoreSeen = _decodeKeyArchive(
      prefs.getString(_carouselScoreSeenKey),
    )[owner]?.toSet() ?? const <String>{};
    final now = _now();
    return (
      exams: [
        for (final exam in exams)
          if (exam.isUpcoming(now) && examSeen.contains(_examKey(exam))) exam,
      ],
      scores: [
        for (final score in scores)
          if (scoreSeen.contains(_scoreCarouselKey(score))) score,
      ],
    );
  }

  /// 清空全部提醒记录（换号时用）：新账号的历史不该被旧账号的记录影响。
  Future<void> reset() async {
    final prefs = await _storage.open();
    await prefs.remove(_examSeenKey);
    await prefs.remove(_examNotifiedKey);
    await prefs.remove(_examBaselineKey);
    await _removeLegacyScoreState(prefs);
    for (final key in _scoreSnapshotKeys.values) {
      await prefs.remove(key);
    }
    await prefs.remove(_carouselExamSeenKey);
    await prefs.remove(_carouselScoreSeenKey);
    await prefs.remove(_carouselScoreSnapshotKey);
  }

  String _resolveStudentId(String? explicit) =>
      (explicit ?? _studentIdProvider?.call() ?? '').trim();

  /// 一条成绩记录在轮播去重里的稳定指纹。
  static String _scoreCarouselKey(ScoreEntry entry) => [
    entry.semester,
    entry.courseCode,
    entry.courseName,
    _atomOf(entry),
  ].join('|');

  Future<void> _writeCarouselScoreSnapshot(
    PreferencesService prefs,
    String owner,
    List<ScoreEntry> scores,
    Map<String, List<dynamic>> archive,
  ) async {
    archive[owner] = _encodeSnapshotList(scores);
    await prefs.setString(_carouselScoreSnapshotKey, jsonEncode(archive));
  }

  /// 成绩快照的序列化：每条记录按 JSON 存，解码时还原为可比较列表。
  static List<Map<String, dynamic>> _encodeSnapshotList(
    List<ScoreEntry> scores,
  ) => [for (final entry in scores) entry.toJson()];

  _ScoreSnapshot _scoreSnapshotFromJson(List<dynamic> list) {
    final entries = <ScoreEntry>[];
    for (final item in list) {
      if (item is! Map) continue;
      try {
        entries.add(ScoreEntry.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        // 单条坏数据只丢那一条。
      }
    }
    return _buildSnapshot(entries);
  }

  Map<String, List<dynamic>> _decodeSnapshotArchive(String? raw) {
    final decoded = _decodeGenericArchive(raw);
    return {
      for (final entry in decoded.entries)
        entry.key: [
          for (final item in entry.value)
            if (item is Map) Map<String, dynamic>.from(item),
        ],
    };
  }

  Map<String, List<dynamic>> _decodeGenericArchive(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is List)
            entry.key as String: List<dynamic>.from(entry.value as List),
      };
    } catch (_) {
      return {};
    }
  }

  /// `学号 → 字符串列表` 的分档表。
  Map<String, List<String>> _decodeKeyArchive(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final archive = <String, List<String>>{};
      for (final entry in decoded.entries) {
        final owner = entry.key;
        final value = entry.value;
        if (owner is! String || value is! List) continue;
        archive[owner] = [
          for (final item in value)
            if (item is String) item,
        ];
      }
      return archive;
    } catch (_) {
      return {};
    }
  }

  /// `学号 → 列表` 的分档表编码；超长时截断保留最近的。
  String _encodeKeyArchive(
    Map<String, List<dynamic>> archive, [
    int? maxPerOwner,
  ]) {
    return jsonEncode({
      for (final entry in archive.entries)
        entry.key: [
          if (maxPerOwner != null && entry.value.length > maxPerOwner)
            ...entry.value.sublist(entry.value.length - maxPerOwner)
          else
            ...entry.value,
        ],
    });
  }

  /// 清掉不再使用的旧成绩提醒存档（含无学号归属的 v2 快照）。
  Future<void> _removeLegacyScoreState(PreferencesService prefs) async {
    for (final key in _legacyScoreKeys) {
      await prefs.remove(key);
    }
  }

  String _encodeArchive(Map<String, List<ScoreEntry>> archive) {
    return jsonEncode({
      for (final entry in archive.entries)
        entry.key: [for (final score in entry.value) score.toJson()],
    });
  }

  Map<String, List<ScoreEntry>> _decodeArchive(String? raw) {
    if (raw == null || raw.isEmpty) {
      return <String, List<ScoreEntry>>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return <String, List<ScoreEntry>>{};
      }
      final archive = <String, List<ScoreEntry>>{};
      for (final entry in decoded.entries) {
        final owner = entry.key;
        final value = entry.value;
        if (owner is! String || value is! List) continue;
        final entries = <ScoreEntry>[];
        for (final item in value) {
          if (item is! Map) continue;
          try {
            entries.add(ScoreEntry.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {
            // 单条坏数据只丢那一条，不让整个学号的存档失效。
          }
        }
        archive[owner] = entries;
      }
      return archive;
    } catch (_) {
      // 存档写坏了就当没有基准：下一次拉取会重新建立，宁可漏一次。
      return <String, List<ScoreEntry>>{};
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
    final groupKeys = <String>{...previous.groups.keys, ...current.groups.keys};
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

  final Map<String, Map<String, List<ScoreEntry>>> groups;

  int get total => groups.values.fold(
    0,
    (sum, atoms) =>
        sum + atoms.values.fold(0, (count, entries) => count + entries.length),
  );
}
