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
  }) : _demoSession = demoSession,
       _accountKeyProvider = accountKeyProvider;

  /// 自建考试的存档键。教务来的那份仍存在 [storageKey]。
  static const customStorageKey = 'custom_exams';

  /// 当前学号。自建考试按它隔离：同一台设备换账号后不该看到别人的考试。
  final String? Function()? _accountKeyProvider;

  final NjustJwcService _service;
  final PreferencesService _storage;
  final DemoSession? _demoSession;

  /// 教务来的考试。同步会整体替换它。
  List<ExamEntry> _remoteExams = const [];

  /// 用户自建的考试。同步永不触碰，只能由用户增删改。
  List<ExamEntry> _customExams = const [];
  bool _isRefreshing = false;
  String? _lastError;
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
    notifyListeners();
    try {
      _remoteExams = isGraduateAccount
          ? const []
          : await _service.fetchExams(
              semesterName: semesterName,
              jitter: jitter,
            );
      await _persist();
    } catch (error) {
      _lastError = error.toString().replaceFirst('Exception: ', '');
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  @override
  Future<void> clearRemoteState() async {
    // 只清教务来的：自建考试是用户自己写的，退出登录不该把它删掉。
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
