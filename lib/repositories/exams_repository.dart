import 'repository.dart';
import 'dart:convert';
import 'dart:math';
import '../services/preferences_service.dart';
import '../services/demo_data.dart';
import '../services/demo_session.dart';
import '../services/njust_jwc_service.dart';
import '../models/exam_entry.dart';

abstract class ExamsRepository extends Repository {
  String? get lastError;
  bool get isRefreshing;
  List<ExamEntry> get exams;
  bool get hasExamsCache;
  Future<void> restore();

  /// [jitter] 默认 false：查考试是用户点出来的操作（切学期、手动刷新），
  /// 不该人为延后；只有后台静默补拉会显式传 true。
  ///
  /// [isGraduateAccount] 保留用于兼容既有调用方：本科与研究生考试都经
  /// [NjustJwcService.fetchExams] 取，具体走哪个门户由服务层按会话决定。
  Future<void> refresh({
    required String semesterName,
    required bool isGraduateAccount,
    bool jitter = false,
  });
  Future<void> clearRemoteState();

  // ---- 用户自建的考试 ----
  //
  // 教务只给「学校排的考试」。补考、竞赛、证书考试这些学生自己要记的，
  // 之前只能写在日历日程里，和考试页分家。这里让它们进同一张列表：
  // 同步（refresh）只替换教务来的那部分，自建的永远保留。

  /// 新增或更新一条自建考试（[ExamEntry.id] 为空表示新增，仓库负责生成 id）。
  Future<ExamEntry> saveCustomExam(ExamEntry exam);

  /// 删除一条自建考试。教务来的记录没有 id，调用前应判断 [ExamEntry.isCustom]。
  Future<void> deleteCustomExam(String id);

  // ---- 教务考试的本地修改 ----
  //
  // 教务给的考试经常改期、换考场，系统更新又不及时。允许用户改开考时间、
  // 教室、座位号并写备注：覆盖值按 [ExamEntry.identityKey] 存进来源列表，
  // 同步时保留；与教务值不一致时，界面必须把差异挑出来提醒。

  /// 保存一条教务考试的手动修改。
  Future<void> saveExamOverride(ExamEntry exam);

  /// 清除手动修改，恢复教务值。备注不受影响。
  Future<void> restoreExamAutoValues(ExamEntry exam);
}

class LocalExamsRepository extends ExamsRepository {
  /// 考试安排的本地缓存键。
  ///
  /// **公开**是为了让后台同步写回同一份存档（见 `lib/background/`）：前后台
  /// 必须共用一份数据，键名分散写两处迟早会写歪。
  static const storageKey = 'exam_entries';

  @override
  String? get lastError => _lastError;

  @override
  bool get isRefreshing => _isRefreshing;

  /// 教务来的 + 用户自建的。自建的排在后面由界面统一排序，这里只负责合并。
  @override
  List<ExamEntry> get exams =>
      List.unmodifiable([..._remoteExams, ..._visibleCustom()]);

  LocalExamsRepository(
    this._service,
    this._storage, {
    DemoSession? demoSession,
    String? Function()? accountKeyProvider,
    DateTime Function()? now,
  }) : _demoSession = demoSession,
       _accountKeyProvider = accountKeyProvider,
       _now = now ?? DateTime.now;

  /// 自建考试的存档键。教务来的那份仍存在 [storageKey]。
  static const customStorageKey = 'custom_exams';

  /// 当前学号。自建考试按它隔离：同一台设备换账号后不该看到别人的考试。
  final String? Function()? _accountKeyProvider;

  final NjustJwcService _service;
  final PreferencesService _storage;
  final DemoSession? _demoSession;

  /// 判断考试是否已结束用的时钟；测试可注入固定时间。
  final DateTime Function() _now;

  /// 教务来的考试。同步会替换它，但已考完且教务不再返回的会保留下来。
  List<ExamEntry> _remoteExams = const [];

  /// 用户自建的考试。同步永不触碰，只能由用户增删改。
  List<ExamEntry> _customExams = const [];
  bool _isRefreshing = false;
  String? _lastError;

  /// 远程请求代次；清缓存（换号）时递增，丢弃在途的旧账号结果。
  int _remoteEpoch = 0;
  @override
  bool get hasExamsCache =>
      _remoteExams.isNotEmpty || _visibleCustom().isNotEmpty;
  @override
  Future<void> restore() async {
    if (_demoSession?.active ?? false) {
      _remoteExams = DemoData.exams(_demoSession!);
      _customExams = const [];
      notifyListeners();
      return;
    }
    final prefs = await _storage.open();
    _remoteExams = _decodeExams(prefs.getString(storageKey));
    _customExams = _decodeExams(prefs.getString(customStorageKey));
    notifyListeners();
  }

  @override
  Future<void> refresh({
    required String semesterName,
    required bool isGraduateAccount,
    bool jitter = false,
  }) async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    _lastError = null;
    final epoch = _remoteEpoch;
    notifyListeners();
    final previous = _remoteExams;
    try {
      // 研究生门户的「学期考试信息查询」与本科教务返回同一套 ExamEntry；
      // 本科/研究生都从这里取，不再按账号类型跳过。
      final latest = await _service.fetchExams(
        semesterName: semesterName,
        jitter: jitter,
      );
      // 换号 / 清缓存后旧账号的考试不能写进当前账号。
      if (epoch != _remoteEpoch) return;
      final merged = mergeRetainedPastExams(
        previous: previous,
        latest: latest,
        semesterName: semesterName,
        now: _now(),
      );
      // 覆盖值按身份键先记一份：同步会用新数据整体替换来源列表，不先存就
      // 会在每次刷新后丢掉用户手动改过的内容。已考完被保留下来的旧记录本就
      // 来自 previous，再套一次旧内容也不会产生新数据。
      final previousLocal = <String, ExamEntry>{
        for (final exam in previous)
          if (exam.hasLocalContent) exam.identityKey: exam,
      };
      _remoteExams = [
        for (final exam in merged)
          _withPreservedOverride(exam, previousLocal[exam.identityKey]),
      ];
      await _persist();
    } catch (error) {
      if (epoch != _remoteEpoch) return;
      _lastError = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (epoch == _remoteEpoch) {
        _isRefreshing = false;
        notifyListeners();
      }
    }
  }

  /// 把旧记录里的本地内容套到同步后的新记录上。
  ///
  /// 只搬本地内容，其余字段一律用新拉到的值：教务改了时间或考场，要以新值为准，
  /// 差异交给界面提示，不在这里自动消解。
  ExamEntry _withPreservedOverride(ExamEntry fresh, ExamEntry? previous) {
    if (previous == null) {
      return fresh;
    }
    return fresh.copyWith(
      overrideExamTime: previous.overrideExamTime,
      overrideExamRoom: previous.overrideExamRoom,
      overrideSeatNumber: previous.overrideSeatNumber,
      note: previous.note,
    );
  }

  @override
  Future<void> saveExamOverride(ExamEntry exam) async {
    final index = _remoteExams.indexWhere(
      (item) => item.identityKey == exam.identityKey,
    );
    if (index < 0) {
      return;
    }
    _remoteExams = [..._remoteExams]..[index] = exam;
    await _persist();
    notifyListeners();
  }

  @override
  Future<void> restoreExamAutoValues(ExamEntry exam) async {
    final index = _remoteExams.indexWhere(
      (item) => item.identityKey == exam.identityKey,
    );
    if (index < 0) {
      return;
    }
    // 只清三个覆盖值，备注是用户自己写的，和教务无关，保留。
    _remoteExams = [..._remoteExams]
      ..[index] = _remoteExams[index].copyWith(clearOverrides: true);
    await _persist();
    notifyListeners();
  }

  /// 合并本次同步到的教务考试与本地已有的记录。
  ///
  /// 教务的考试列表只反映「现在还能查到的安排」：考试结束后，它可能把该场
  /// 从页面里撤掉。直接整表替换会让考过的考试凭空消失，所以这里保留那些
  /// 本次没返回、但已经考完的旧记录，用于在列表里弱化展示：
  ///
  /// - 本次返回的条目一律采用（时间、地点、座位以教务最新为准）；
  /// - 上次有、本次没有、且已结束的同场考试保留；
  /// - 尚未考完却从结果里消失的（取消、换场次）不保留；
  /// - 本次返回空列表而本地非空时保留本地整份数据，防止教务偶发空页把记录抹掉。
  ///
  /// 前后台同步共用这份合并逻辑（后台直接读写存档，见 `BackgroundSyncService`）。
  static List<ExamEntry> mergeRetainedPastExams({
    required List<ExamEntry> previous,
    required List<ExamEntry> latest,
    required String semesterName,
    required DateTime now,
  }) {
    if (latest.isEmpty && previous.isNotEmpty) {
      return List<ExamEntry>.unmodifiable(previous);
    }
    if (previous.isEmpty || latest.isEmpty) {
      return List<ExamEntry>.unmodifiable(latest);
    }
    final semester = semesterName.trim();
    final latestIdentities = {for (final exam in latest) _mergeIdentity(exam)};
    final retained = <ExamEntry>[
      for (final exam in previous)
        if (exam.semester.trim() == semester &&
            exam.isPast(now) &&
            !latestIdentities.contains(_mergeIdentity(exam)))
          exam,
    ];
    if (retained.isEmpty) {
      return List<ExamEntry>.unmodifiable(latest);
    }
    return List<ExamEntry>.unmodifiable([...latest, ...retained]);
  }

  /// 判断「同一场考试」的身份：课程号优先，没有课程号时退回课名。
  ///
  /// 与后台提醒的 `_examIdentity` 保持一致：同一门课的考试时间/地点调整属于
  /// 同一场，不能把旧时间那条也当成历史记录留下来。
  static String _mergeIdentity(ExamEntry exam) {
    final code = exam.courseCode.trim();
    return code.isEmpty ? exam.courseName.trim() : code;
  }

  @override
  Future<void> clearRemoteState() async {
    // 只清教务来的：自建考试是用户自己写的，退出登录不该把它删掉。
    _remoteEpoch++;
    _isRefreshing = false;
    _remoteExams = const [];
    _lastError = null;
    if (!(_demoSession?.active ?? false)) {
      await _persist();
    }
    notifyListeners();
  }

  /// 当前账号的键。没有账号信息时落到空串（未归属），与登录后的数据不混。
  String get _ownerKey => (_accountKeyProvider?.call() ?? '').trim();

  /// 只显示属于当前账号的自建考试。
  ///
  /// 存档里所有账号的条目都留着（换回来还在），但界面只看得见自己的：
  /// 共享设备上换号登录不该看到别人的补考安排。
  List<ExamEntry> _visibleCustom() {
    final owner = _ownerKey;
    return [
      for (final exam in _customExams)
        if (exam.ownerKey == owner) exam,
    ];
  }

  @override
  Future<ExamEntry> saveCustomExam(ExamEntry exam) async {
    final owner = _ownerKey;
    final name = exam.courseName.trim();
    if (name.isEmpty) {
      throw ArgumentError('考试名称不能为空');
    }
    final normalized = exam.copyWith(
      courseName: name,
      examTime: exam.examTime.trim(),
      examRoom: exam.examRoom.trim(),
      seatNumber: exam.seatNumber.trim(),
      isCustom: true,
      ownerKey: owner,
      // 学期留空：自建考试不属于任何一学期，界面按「时间」展示即可。
      semester: exam.semester.trim(),
    );

    final index = _customExams.indexWhere(
      (e) => e.id == normalized.id && e.id.isNotEmpty,
    );
    late final ExamEntry saved;
    if (index >= 0) {
      saved = normalized;
      _customExams = [..._customExams]..[index] = saved;
    } else {
      saved = normalized.copyWith(id: _newExamId());
      _customExams = [..._customExams, saved];
    }
    await _persistCustom();
    notifyListeners();
    return saved;
  }

  @override
  Future<void> deleteCustomExam(String id) async {
    if (id.isEmpty) return;
    final before = _customExams.length;
    _customExams = [
      for (final exam in _customExams)
        if (exam.id != id) exam,
    ];
    if (_customExams.length == before) return;
    await _persistCustom();
    notifyListeners();
  }

  /// 落盘教务来的那批（自建的走 [_persistCustom]，两者互不覆盖）。
  Future<void> _persist() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      storageKey,
      jsonEncode(_remoteExams.map((entry) => entry.toJson()).toList()),
    );
  }

  Future<void> _persistCustom() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      customStorageKey,
      jsonEncode(_customExams.map((entry) => entry.toJson()).toList()),
    );
  }

  /// 自建考试的 id：时间戳 + 随机后缀。只在本机用，不需要全局唯一，
  /// 但要保证「同一毫秒连点两次」不会撞。
  String _newExamId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final salt = _random.nextInt(1 << 20).toRadixString(16);
    return 'ex_${now}_$salt';
  }

  static final _random = Random();

  List<ExamEntry> _decodeExams(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (item) =>
                ExamEntry.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
