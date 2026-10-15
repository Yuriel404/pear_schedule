import '../services/preferences_service.dart';

/// 一次后台同步的失败原因。
///
/// 分这么细不是为了好看：不同的失败该有不同的**下一步**。
/// - [network] / [timeout]：过一会儿可能就好了，交给 WorkManager 退避重试；
/// - 其余（没登录、要验证码、页面改版、服务端拒绝）：重试没有意义，
///   本次安全结束、等下一次系统调度，绝不无限重试、也绝不停用后台同步。
enum BackgroundSyncFailure {
  /// 本次同步成功（可能一条新增都没有）。
  none,

  /// 用户关闭了「后台检查」。
  disabled,

  /// 本地没有保存账号密码（用户已退出登录）。
  signedOut,

  /// 无法静默恢复登录：需要验证码、或账号密码已失效。
  sessionUnavailable,

  /// 网络不可用 / 连接失败 / DNS 失败。
  network,

  /// 服务端异常（5xx、业务错误、被限流）。
  server,

  /// 返回的内容解析不出来（教务页面改版等）。
  parse,

  /// 本地还没有学期信息，无法判断哪些成绩属于当前学期。
  missingSemester,

  /// 任务整体超时（兜底保护，避免一直占着 WorkManager 的槽位）。
  timeout,

  /// 未归类的异常。
  unknown,
}

/// 是否值得让 WorkManager 稍后重试本次任务。
///
/// 只有「过一会儿可能自己就好了」的失败才重试：网络抖动与超时。
/// 服务端明确拒绝（403/429/业务错误）重试只会更快触发风控，一律不重试。
bool shouldRetryBackgroundSync(BackgroundSyncFailure failure) =>
    failure == BackgroundSyncFailure.network ||
    failure == BackgroundSyncFailure.timeout;

/// 后台同步写回数据的时间是否晚于前台最后一次载入本地存档的时间。
///
/// App 进程被压在后台时，后台同步直接写的是**磁盘上的** `exam_entries` /
/// `score_entries`，前台内存里的副本并不会自动更新。回到前台时用它决定要不要
/// 补一次本地读取（不联网，只是把最新的存档读回内存）。
///
/// 两个时间任一为空都不算"更新过"：首次调用没有可比对的基线，不该白读一次。
bool backgroundSyncWroteNewerData(DateTime? loadedAt, DateTime? syncedAt) {
  if (loadedAt == null || syncedAt == null) return false;
  return syncedAt.isAfter(loadedAt);
}

/// 后台同步最近一次的状态快照。
///
/// 只存**状态**，不存考试与成绩本身：数据本体仍在既有的
/// `exam_entries` / `score_entries` 里，前后台共用同一份，不引入第二套存档。
class BackgroundSyncSnapshot {
  const BackgroundSyncSnapshot({
    this.lastRunAt,
    this.lastExamSyncAt,
    this.lastScoreSyncAt,
    this.failure = BackgroundSyncFailure.none,
    this.message = '',
    this.newExams = 0,
    this.newScores = 0,
    this.studentId,
  });

  /// 最近一次任务开始时间（无论成败）。
  final DateTime? lastRunAt;

  /// 最近一次**考试同步成功**的时间。
  final DateTime? lastExamSyncAt;

  /// 最近一次**成绩同步成功**的时间。
  final DateTime? lastScoreSyncAt;

  final BackgroundSyncFailure failure;

  /// 失败原因的一句话结论；成功时为空。
  ///
  /// 这里只放分类与必要的摘要，**绝不放学号、密码、Cookie、完整列表**。
  final String message;

  /// 本次通知出来的新增考试 / 成绩条数（仅用于排查，不含具体科目）。
  final int newExams;
  final int newScores;

  /// 这些同步状态归属的学号。
  ///
  /// 记它是为了**换号**：A 同学的"已提醒过"记录绝不能影响 B 同学，否则
  /// B 登录后他的新成绩会被当成"提醒过了"而静默吞掉。
  final String? studentId;

  bool get succeeded => failure == BackgroundSyncFailure.none;

  BackgroundSyncSnapshot copyWith({
    DateTime? lastRunAt,
    DateTime? lastExamSyncAt,
    DateTime? lastScoreSyncAt,
    BackgroundSyncFailure? failure,
    String? message,
    int? newExams,
    int? newScores,
    String? studentId,
  }) {
    return BackgroundSyncSnapshot(
      lastRunAt: lastRunAt ?? this.lastRunAt,
      lastExamSyncAt: lastExamSyncAt ?? this.lastExamSyncAt,
      lastScoreSyncAt: lastScoreSyncAt ?? this.lastScoreSyncAt,
      failure: failure ?? this.failure,
      message: message ?? this.message,
      newExams: newExams ?? this.newExams,
      newScores: newScores ?? this.newScores,
      studentId: studentId ?? this.studentId,
    );
  }
}

/// 后台同步状态的本地存档。
///
/// 与应用的其它本地状态同处一处（[PreferencesService]），不为了后台同步
/// 再引入数据库。存档带 **schema 版本**：以后字段变了可以据此迁移，
/// 读不懂的旧数据一律按"没有同步过"处理，不会影响任何前台功能。
class BackgroundSyncStateStore {
  BackgroundSyncStateStore(this._storage);

  /// 存档格式版本：结构有 breaking 变化时 +1，并在 [read] 里补迁移。
  static const int schemaVersion = 1;

  static const _schemaVersionKey = 'background_sync_schema_version';
  static const _lastRunAtKey = 'background_sync_last_run_at';
  static const _lastExamSyncAtKey = 'background_sync_last_exam_sync_at';
  static const _lastScoreSyncAtKey = 'background_sync_last_score_sync_at';
  static const _failureKey = 'background_sync_last_failure';
  static const _messageKey = 'background_sync_last_message';
  static const _newExamsKey = 'background_sync_new_exams';
  static const _newScoresKey = 'background_sync_new_scores';
  static const _studentIdKey = 'background_sync_student_id';

  final PreferencesService _storage;

  Future<BackgroundSyncSnapshot> read() async {
    final prefs = await _storage.open();
    // 版本对不上（来自更新前、或更老的格式）时按"没同步过"处理：
    // 后台同步只是提醒通道，状态丢了最坏的结果是"下次再跑一遍"，
    // 不会破坏任何考试 / 成绩数据。
    final version = int.tryParse(prefs.getString(_schemaVersionKey) ?? '');
    if (version != schemaVersion) {
      return const BackgroundSyncSnapshot();
    }
    return BackgroundSyncSnapshot(
      lastRunAt: _readDate(prefs.getString(_lastRunAtKey)),
      lastExamSyncAt: _readDate(prefs.getString(_lastExamSyncAtKey)),
      lastScoreSyncAt: _readDate(prefs.getString(_lastScoreSyncAtKey)),
      failure: _readFailure(prefs.getString(_failureKey)),
      message: prefs.getString(_messageKey) ?? '',
      newExams: int.tryParse(prefs.getString(_newExamsKey) ?? '') ?? 0,
      newScores: int.tryParse(prefs.getString(_newScoresKey) ?? '') ?? 0,
      studentId: prefs.getString(_studentIdKey),
    );
  }

  Future<void> write(BackgroundSyncSnapshot snapshot) async {
    final prefs = await _storage.open();
    await prefs.setString(_schemaVersionKey, '$schemaVersion');
    await _writeDate(_lastRunAtKey, snapshot.lastRunAt);
    await _writeDate(_lastExamSyncAtKey, snapshot.lastExamSyncAt);
    await _writeDate(_lastScoreSyncAtKey, snapshot.lastScoreSyncAt);
    await prefs.setString(_failureKey, snapshot.failure.name);
    await prefs.setString(_messageKey, snapshot.message);
    await prefs.setString(_newExamsKey, '${snapshot.newExams}');
    await prefs.setString(_newScoresKey, '${snapshot.newScores}');
    final studentId = snapshot.studentId;
    if (studentId == null || studentId.isEmpty) {
      await prefs.remove(_studentIdKey);
    } else {
      await prefs.setString(_studentIdKey, studentId);
    }
  }

  /// 清空与账号相关的同步状态（退出登录 / 换号时用）。
  ///
  /// 只清"同步到哪一步"这类状态，**不动**考试与成绩数据本体：
  /// 退出登录不该把用户已经看到的考试安排删掉。
  Future<void> clear() async {
    final prefs = await _storage.open();
    for (final key in const [
      _schemaVersionKey,
      _lastRunAtKey,
      _lastExamSyncAtKey,
      _lastScoreSyncAtKey,
      _failureKey,
      _messageKey,
      _newExamsKey,
      _newScoresKey,
      _studentIdKey,
    ]) {
      await prefs.remove(key);
    }
  }

  Future<void> _writeDate(String key, DateTime? value) async {
    final prefs = await _storage.open();
    if (value == null) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(key, value.toIso8601String());
  }

  DateTime? _readDate(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  BackgroundSyncFailure _readFailure(String? raw) {
    if (raw == null || raw.isEmpty) return BackgroundSyncFailure.none;
    return BackgroundSyncFailure.values
            .where((it) => it.name == raw)
            .firstOrNull ??
        BackgroundSyncFailure.unknown;
  }
}
