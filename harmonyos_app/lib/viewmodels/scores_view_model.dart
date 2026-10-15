import '../repositories/course_teacher_repository.dart';
import '../repositories/scores_repository.dart';
import 'session_actions.dart';
import '../models/cet_score_entry.dart';
import '../models/score_entry.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';

class ScoresViewModel extends ViewModel {
  final ScoresRepository _scores;
  final SessionActions _session;
  final CourseTeacherRepository _courseTeachers;
  ScoresViewModel(
    this._account,
    this._scores,
    this._session,
    this._courseTeachers,
  ) : super([_session, _account, _scores, _courseTeachers]) {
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
  CetScoreEntry? get cetScore => _scores.cetScore;
  bool get hasScoresCache => _scores.hasScoresCache;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  List<ScoreEntry> get scores => _scores.scores;
  bool get isLoading => _account.isLoading || _session.running;
  Set<String> _selectedEntryKeys = <String>{};
  Set<String> _knownEntryKeys = <String>{};
  bool _includeCetScore = true;
  bool get includeCetScore => _includeCetScore;
  set includeCetScore(bool value) {
    if (_includeCetScore == value) return;
    _includeCetScore = value;
    notifyListeners();
  }

  void _syncSelectedEntries({bool notify = true}) {
    final validKeys = {for (final entry in scores) _scoreEntryKey(entry)};
    if (_setEquals(_knownEntryKeys, validKeys)) {
      return;
    }
    final previousKeys = _knownEntryKeys;
    _knownEntryKeys = validKeys;
    final nextSelected = _selectedEntryKeys.intersection(validKeys);
    for (final entry in scores) {
      if (!previousKeys.contains(_scoreEntryKey(entry)) &&
          _shouldSelectScoreByDefault(entry)) {
        nextSelected.add(_scoreEntryKey(entry));
      }
    }
    if (_setEquals(_selectedEntryKeys, nextSelected)) {
      return;
    }
    if (!notify || isDisposed) {
      _selectedEntryKeys = nextSelected;
      return;
    }
    updateState(() {
      _selectedEntryKeys = nextSelected;
    });
  }

  bool _setEquals(Set<String> left, Set<String> right) {
    if (left.length != right.length) {
      return false;
    }
    for (final item in left) {
      if (!right.contains(item)) {
        return false;
      }
    }
    return true;
  }

  bool isSelected(ScoreEntry entry) {
    return _selectedEntryKeys.contains(_scoreEntryKey(entry));
  }

  void setEntrySelected(ScoreEntry entry, bool selected) {
    if (isDisposed) {
      return;
    }
    final key = _scoreEntryKey(entry);
    updateState(() {
      if (selected) {
        _selectedEntryKeys.add(key);
      } else {
        _selectedEntryKeys.remove(key);
      }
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

    for (final entry in entries) {
      if (!isSelected(entry)) {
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

  int compareSemesterDescending(String left, String right) {
    final graduateLeft = RegExp(r'^第\s*(\d+)\s*学期$').firstMatch(left.trim());
    final graduateRight = RegExp(r'^第\s*(\d+)\s*学期$').firstMatch(right.trim());
    if (graduateLeft != null || graduateRight != null) {
      final leftValue = graduateLeft == null
          ? 0
          : int.tryParse(graduateLeft.group(1)!) ?? 0;
      final rightValue = graduateRight == null
          ? 0
          : int.tryParse(graduateRight.group(1)!) ?? 0;
      if (leftValue != rightValue) {
        return rightValue.compareTo(leftValue);
      }
      return right.compareTo(left);
    }

    final leftParts = left.split('-').map(int.tryParse).toList();
    final rightParts = right.split('-').map(int.tryParse).toList();
    for (var i = 0; i < 3; i++) {
      final leftValue = i < leftParts.length ? (leftParts[i] ?? 0) : 0;
      final rightValue = i < rightParts.length ? (rightParts[i] ?? 0) : 0;
      if (leftValue != rightValue) {
        return rightValue.compareTo(leftValue);
      }
    }
    return right.compareTo(left);
  }

  @override
  void onDataChanged() {
    _syncSelectedEntries();
    super.onDataChanged();
  }
}

double? parseScoreNumber(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  switch (trimmed) {
    case '优':
      return 90;
    case '优-':
      return 87;
    case '良+':
      return 83;
    case '良':
      return 80;
    case '良-':
      return 76;
    case '中+':
      return 73;
    case '中':
      return 70;
    case '中-':
      return 66;
    case '及格':
      return 60;
    default:
      return double.tryParse(trimmed.replaceAll(',', '.'));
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

String _scoreEntryKey(ScoreEntry entry) {
  return [
    entry.semester,
    entry.courseCode,
    entry.courseName,
    entry.score,
    entry.credit,
    entry.courseAttribute,
    entry.courseNature,
  ].join('|');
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
