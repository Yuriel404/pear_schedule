import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/models/exam_score_carousel_item.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/services/exam_score_alerts.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 内存版 PreferencesService：只实现轮播存档用到的方法。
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
  String flag = '',
  String hours = '64',
}) {
  return ScoreEntry(
    semester: semester,
    courseCode: code,
    courseName: name,
    score: score,
    scoreFlag: flag,
    credit: '4',
    totalHours: hours,
    assessmentMethod: '考试',
    courseAttribute: '必修',
    courseNature: '通识教育必修课',
  );
}

void main() {
  final now = DateTime(2026, 1, 1);

  group('轮播新增考试', () {
    test('首次建立基线不提示，之后新增的考试进入轮播', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      final first = await service.newExamsForCarousel(
        [_exam()],
        studentId: '20250001',
      );
      expect(first, isEmpty);

      final added = await service.newExamsForCarousel(
        [_exam(), _exam(code: 'C002', name: '线性代数')],
        studentId: '20250001',
      );
      expect(added.length, 1);
      expect(added.single.courseCode, 'C002');
    });

    test('已展示的考试不再进入轮播', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.newExamsForCarousel([_exam()], studentId: '20250001');
      final added = await service.newExamsForCarousel(
        [_exam(), _exam(code: 'C002', name: '线性代数')],
        studentId: '20250001',
      );
      await service.markCarouselExamsShown(added, studentId: '20250001');

      final again = await service.newExamsForCarousel(
        [_exam(), _exam(code: 'C002', name: '线性代数')],
        studentId: '20250001',
      );
      expect(again, isEmpty);
    });

    test('已考完的考试不进轮播', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.newExamsForCarousel([_exam()], studentId: '20250001');
      final added = await service.newExamsForCarousel([
        _exam(),
        _exam(code: 'C009', time: '2025-12-20 09:00~11:00'),
      ], studentId: '20250001');
      expect(added, isEmpty);
    });

    test('不同学号各自记各自的基线，互不串档', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.newExamsForCarousel([_exam()], studentId: 'A');
      final addedForB = await service.newExamsForCarousel(
        [_exam(), _exam(code: 'C002', name: '线性代数')],
        studentId: 'B',
      );
      expect(addedForB, isEmpty);

      final addedForA = await service.newExamsForCarousel(
        [_exam(), _exam(code: 'C002', name: '线性代数')],
        studentId: 'A',
      );
      expect(addedForA.length, 1);
      expect(addedForA.single.courseCode, 'C002');
    });

    test('弹窗（pendingExams）关掉不会吞掉轮播内容', () async {
      final prefs = _FakePreferences();
      final service = ExamScoreAlertService(prefs, now: () => now);
      await service.seedBaseline(exams: [_exam()]);
      await service.newExamsForCarousel([_exam()], studentId: '20250001');

      final pending = await service.pendingExams([
        _exam(),
        _exam(code: 'C002', name: '线性代数'),
      ]);
      await service.markExamsShown(pending);

      final carousel = await service.newExamsForCarousel([
        _exam(),
        _exam(code: 'C002', name: '线性代数'),
      ], studentId: '20250001');
      expect(carousel.length, 1);
      expect(carousel.single.courseCode, 'C002');
    });
  });

  group('轮播新增成绩', () {
    test('首次建立基线不提示，之后新增的成绩进入轮播', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      final first = await service.newScoresForCarousel(
        [_score()],
        studentId: '20250001',
      );
      expect(first, isEmpty);

      final added = await service.newScoresForCarousel(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: '20250001',
      );
      expect(added.length, 1);
      expect(added.single.courseCode, 'C002');
      expect(added.single.score, '91');
    });

    test('同一门课补考出分也进入轮播', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.newScoresForCarousel([_score(score: '55')], studentId: 'A');
      final added = await service.newScoresForCarousel([
        _score(score: '55'),
        _score(score: '68', flag: '补考'),
      ], studentId: 'A');
      expect(added.length, 1);
      expect(added.single.score, '68');
    });

    test('已展示的成绩不再进入轮播', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.newScoresForCarousel([_score()], studentId: 'A');
      final added = await service.newScoresForCarousel(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );
      await service.markCarouselScoresShown(added, studentId: 'A');
      final again = await service.newScoresForCarousel(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );
      expect(again, isEmpty);
    });

    test('成绩大幅减少时不当作新增，也不推进快照', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      final base = [
        for (var i = 0; i < 10; i++)
          _score(code: 'C$i', name: '课程$i', score: '80'),
      ];
      await service.newScoresForCarousel(base, studentId: 'A');
      final truncated = base.take(4).toList()
        ..add(_score(code: 'C99', name: '新课程', score: '90'));
      final added = await service.newScoresForCarousel(truncated, studentId: 'A');
      expect(added, isEmpty);
    });

    test('弹窗（pendingScoreChanges）关掉不会吞掉轮播内容', () async {
      final prefs = _FakePreferences();
      final service = ExamScoreAlertService(prefs, now: () => now);
      await service.newScoresForCarousel([_score()], studentId: 'A');
      await service.pendingScoreChanges([_score()], studentId: 'A');

      final changes = await service.pendingScoreChanges(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );
      expect(changes.length, 1);
      await service.markScoreChangesHandled(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );

      final carousel = await service.newScoresForCarousel(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );
      expect(carousel.length, 1);
      expect(carousel.single.courseCode, 'C002');
    });

    test('轮播已展示过的考试与成绩可通过 reviewedForCarousel 重新查看', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      // 首次建立基线，不返回新增
      await service.newExamsForCarousel([_exam()], studentId: 'A');
      await service.newScoresForCarousel([_score()], studentId: 'A');
      final newExams = await service.newExamsForCarousel(
        [_exam(), _exam(code: 'C002', name: '线性代数')],
        studentId: 'A',
      );
      expect(newExams.length, 1);
      await service.markCarouselExamsShown(newExams, studentId: 'A');
      final newScores = await service.newScoresForCarousel(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );
      expect(newScores.length, 1);
      await service.markCarouselScoresShown(newScores, studentId: 'A');

      final reviewed = await service.reviewedForCarousel(
        [_exam(), _exam(code: 'C002', name: '线性代数')],
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );
      expect(reviewed.exams.map((e) => e.courseCode), ['C001', 'C002']);
      expect(reviewed.scores.map((s) => s.courseCode), ['C002']);
    });

    test('不同学号的已读档案互不串用', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.newScoresForCarousel([_score()], studentId: 'A');
      final added = await service.newScoresForCarousel(
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'A',
      );
      await service.markCarouselScoresShown(added, studentId: 'A');
      final other = await service.reviewedForCarousel(
        [_exam()],
        [_score(), _score(code: 'C002', name: '线性代数', score: '91')],
        studentId: 'B',
      );
      expect(other.scores, isEmpty);
    });
  });

  group('轮播条目文案', () {
    test('新增考试条目带课程名与考场时间', () {
      final item = ExamScoreCarouselItem.fromExam(_exam());
      expect(item.isExam, isTrue);
      expect(item.typeLabel, '考试通知');
      expect(item.contentLines, [item.courseName, item.detail]);
      expect(item.courseName, '高等数学');
      expect(item.detail, contains('A101'));
      expect(item.detail, contains('2026-01-10'));
    });

    test('新增成绩条目带课程名与分数', () {
      final item = ExamScoreCarouselItem.fromScore(_score(score: '91'));
      expect(item.isExam, isFalse);
      expect(item.typeLabel, '成绩提醒');
      expect(item.contentLines, ['高等数学', '91']);
      expect(item.courseName, '高等数学');
      expect(item.detail, '91');
    });

    test('同一场考试在不同轮次生成相同 key，可据此去重与登记', () {
      final a = ExamScoreCarouselItem.fromExam(_exam());
      final b = ExamScoreCarouselItem.fromExam(_exam());
      expect(a.key, b.key);
    });
  });
}
