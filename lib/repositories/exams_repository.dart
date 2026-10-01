import 'repository.dart';
import 'dart:convert';
import '../services/preferences_service.dart';
import '../services/njust_jwc_service.dart';
import '../models/exam_entry.dart';

abstract class ExamsRepository extends Repository {
  String? get lastError;
  bool get isRefreshing;
  List<ExamEntry> get exams;
  bool get hasExamsCache;
  Future<void> restore();
  Future<void> refresh({
    required String semesterName,
    required bool isGraduateAccount,
    bool jitter = true,
  });
  Future<void> clearRemoteState();
}

class LocalExamsRepository extends ExamsRepository {
  @override
  String? get lastError => _lastError;

  @override
  bool get isRefreshing => _isRefreshing;

  @override
  List<ExamEntry> get exams => List.unmodifiable(_exams);

  LocalExamsRepository(this._service, this._storage);
  final NjustJwcService _service;
  final PreferencesService _storage;
  List<ExamEntry> _exams = const [];
  bool _isRefreshing = false;
  String? _lastError;
  @override
  bool get hasExamsCache => _exams.isNotEmpty;
  @override
  Future<void> restore() async {
    final prefs = await _storage.open();
    _exams = _decodeExams(prefs.getString('exam_entries'));
    notifyListeners();
  }

  @override
  Future<void> refresh({
    required String semesterName,
    required bool isGraduateAccount,
    bool jitter = true,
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
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await _storage.open();
    await prefs.setString(
      'exam_entries',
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
