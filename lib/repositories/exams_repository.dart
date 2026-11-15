import 'repository.dart';
import 'dart:convert';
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

  @override
  List<ExamEntry> get exams => List.unmodifiable(_exams);

  LocalExamsRepository(this._service, this._storage, {DemoSession? demoSession})
    : _demoSession = demoSession;
  final NjustJwcService _service;
  final PreferencesService _storage;
  final DemoSession? _demoSession;
  List<ExamEntry> _exams = const [];
  bool _isRefreshing = false;
  String? _lastError;
  @override
  bool get hasExamsCache => _exams.isNotEmpty;
  @override
  Future<void> restore() async {
    if (_demoSession?.active ?? false) {
      _exams = DemoData.exams(_demoSession!);
      notifyListeners();
      return;
    }
    final prefs = await _storage.open();
    _exams = _decodeExams(prefs.getString(storageKey));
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
      _exams = isGraduateAccount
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
    _exams = const [];
    _lastError = null;
    if (!(_demoSession?.active ?? false)) {
      await _persist();
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      storageKey,
      jsonEncode(_exams.map((entry) => entry.toJson()).toList()),
    );
  }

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
