import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/services/exam_score_alerts.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 内存版 PreferencesService：只实现提醒服务用到的几个读写。
class _FakePreferences implements PreferencesService {
  final Map<String, Object> _values = <String, Object>{};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  double? getDouble(String key) => _values[key] as double?;

  @override
  Future<bool> setString(String key, String value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }
}

ExamEntry _exam({
  String code = 'C001',
  String name = '高等数学',
  String time = '2026-01-10 09:00~11:00',
  String room = 'A101',
}) {
  return ExamEntry(
    semester: '2025-2026-1',
    courseCode: code,
    courseName: name,
    examTime: time,
    examRoom: room,
    seatNumber: '12',
  );
}

ScoreEntry _score({
  String semester = '2025-2026-1',
  String code = 'C001',
  String name = '高等数学',
  String score = '85',
}) {
  return ScoreEntry(
    semester: semester,
    courseCode: code,
    courseName: name,
    score: score,
    scoreFlag: '正常',
    credit: '4',
    totalHours: '64',
    assessmentMethod: '考试',
    courseAttribute: '必修',
    courseNature: '通识教育必修课',
  );
}

void main() {
  // 所有用例都站在 2026-01-01 这天看：下面的考试在这一天之后。
  final now = DateTime(2026, 1, 1);
  const term = '2025-2026-1';

  group('考试提醒', () {
    test('老用户：基线是本地缓存，缓存里的考试不提醒，只提醒新增', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      // 冷启动恢复缓存后建基线（缓存里已经有一场）。
      await service.seedBaseline(
        exams: [_exam()],
        scores: const [],
        currentSemester: term,
      );
      final pending = await service.pendingExams([
        _exam(),
        _exam(code: 'C002', name: '线性代数'),
      ]);
      expect(pending.length, 1);
      expect(pending.single.courseCode, 'C002');
    });

    test('新生：本地没有数据（基线为空），第一批考试全部提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: const [],
        scores: const [],
        currentSemester: null,
      );
      final pending = await service.pendingExams([
        _exam(),
        _exam(code: 'C002', name: '线性代数'),
      ]);
      expect(pending.length, 2);
    });

    test('已经考完的不提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: [_exam()],
        scores: const [],
        currentSemester: term,
      );
      final pending = await service.pendingExams([
        _exam(code: 'C003', time: '2025-12-20 09:00~11:00'),
      ]);
      expect(pending, isEmpty);
    });

    test('当天开考的整场都算未来（结束时刻之前都提醒）', () async {
      final service = ExamScoreAlertService(
        _FakePreferences(),
        now: () => DateTime(2026, 1, 10, 10),
      );
      await service.seedBaseline(
        exams: [_exam()],
        scores: const [],
        currentSemester: term,
      );
      final pending = await service.pendingExams([
        _exam(code: 'C004', time: '2026-01-10 09:00~11:00'),
      ]);
      expect(pending.length, 1);
    });

    test('时间解析不出来时按「未来」处理，宁可多提醒也不漏', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: [_exam()],
        scores: const [],
        currentSemester: term,
      );
      final pending = await service.pendingExams([
        _exam(code: 'C005', time: '待定'),
      ]);
      expect(pending.length, 1);
    });

    test('展示过之后不再提醒（markExamsShown）', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: [_exam()],
        scores: const [],
        currentSemester: term,
      );
      final fresh = await service.pendingExams([_exam(), _exam(code: 'C002')]);
      expect(fresh.length, 1);
      await service.markExamsShown(fresh);
      final again = await service.pendingExams([_exam(), _exam(code: 'C002')]);
      expect(again, isEmpty);
    });

    test('换考场会重新提醒（地点进了 key）', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: [_exam()],
        scores: const [],
        currentSemester: term,
      );
      final pending = await service.pendingExams([_exam(room: 'B203')]);
      expect(pending.length, 1);
    });
  });

  group('成绩提醒（只认当前学期）', () {
    test('老用户：基线是当前学期的缓存成绩，缓存里的不提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: const [],
        scores: [_score(code: 'NEW1')],
        currentSemester: term,
      );
      expect(
        await service.pendingScores(
          [_score(code: 'NEW1')],
          currentSemester: term,
        ),
        isEmpty,
      );
    });

    test('新生：基线为空，第一批当前学期成绩全部提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: const [],
        scores: const [],
        currentSemester: term,
      );
      final pending = await service.pendingScores(
        [_score(code: 'NEW1'), _score(code: 'NEW2', name: '大学物理')],
        currentSemester: term,
      );
      expect(pending.length, 2);
      // 提示过之后更新统计，之后只提醒增量。
      await service.markScoresShown(pending);
      final later = await service.pendingScores(
        [
          _score(code: 'NEW1'),
          _score(code: 'NEW2', name: '大学物理'),
          _score(code: 'NEW3', name: '大学英语'),
        ],
        currentSemester: term,
      );
      expect(later.length, 1);
      expect(later.single.courseCode, 'NEW3');
    });

    test('旧学期新增的成绩一律不提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: const [],
        scores: [_score(code: 'NEW1')],
        currentSemester: term,
      );
      final pending = await service.pendingScores(
        [
          _score(code: 'NEW1'),
          _score(semester: '2024-2025-2', code: 'OLD'),
          _score(semester: '2023-2024-1', code: 'OLDER'),
        ],
        currentSemester: term,
      );
      expect(pending, isEmpty);
    });

    test('学期名还没拿到时一条都不提醒（避免历年成绩轰炸）', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: const [],
        scores: const [],
        currentSemester: null,
      );
      expect(
        await service.pendingScores([_score()], currentSemester: null),
        isEmpty,
      );
      expect(
        await service.pendingScores([_score()], currentSemester: '  '),
        isEmpty,
      );
    });

    test('分数还没出的行不提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: const [],
        scores: [_score()],
        currentSemester: term,
      );
      final pending = await service.pendingScores(
        [_score(), _score(code: 'C002', score: '')],
        currentSemester: term,
      );
      expect(pending, isEmpty);
    });

    test('改分会再提醒一次（分数进了 key）', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: const [],
        scores: [_score()],
        currentSemester: term,
      );
      final pending = await service.pendingScores(
        [_score(score: '90')],
        currentSemester: term,
      );
      expect(pending.length, 1);
    });
  });

  group('seedBaseline', () {
    test('重复调用不会把已经登记过的记录洗掉', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: [_exam()],
        scores: [_score()],
        currentSemester: term,
      );
      // 第二次调用（例如再次冷启动）传了空数据：基线已经建过，直接返回。
      await service.seedBaseline(
        exams: const [],
        scores: const [],
        currentSemester: term,
      );
      expect(await service.pendingExams([_exam()]), isEmpty);
      expect(
        await service.pendingScores([_score()], currentSemester: term),
        isEmpty,
      );
    });
  });

  group('reset', () {
    test('清空后按「首次」重新建基线', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(
        exams: [_exam()],
        scores: [_score()],
        currentSemester: term,
      );
      await service.reset();
      // 清空后第一次调用会重新建基线（此时传的是空数据 → 基线为空）。
      expect(await service.pendingExams([]), isEmpty);
      expect(await service.pendingScores([], currentSemester: term), isEmpty);
      // 于是"下一批"数据会被当成新增。
      expect((await service.pendingExams([_exam()])).length, 1);
    });
  });

  group('parseExamTimeRange', () {
    test('解析「日期 + 起止时刻」', () {
      final range = parseExamTimeRange('2026-01-10 09:00~11:00');
      expect(range, isNotNull);
      expect(range!.start, DateTime(2026, 1, 10, 9));
      expect(range.end, DateTime(2026, 1, 10, 11));
    });

    test('全角符号也能解析', () {
      final range = parseExamTimeRange('2026-01-10 09：00～11：00');
      expect(range, isNotNull);
      expect(range!.start, DateTime(2026, 1, 10, 9));
    });

    test('只有日期时结束时刻取当天末尾', () {
      final range = parseExamTimeRange('2026-01-10');
      expect(range, isNotNull);
      expect(range!.start, DateTime(2026, 1, 10));
      expect(range.end, DateTime(2026, 1, 10, 23, 59, 59));
    });

    test('对不上格式返回 null', () {
      expect(parseExamTimeRange(''), isNull);
      expect(parseExamTimeRange('待定'), isNull);
    });
  });
}
