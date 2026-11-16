import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/score_entry.dart';

ScoreEntry _entry({
  String semester = '2022-2023-1',
  String code = '11123301',
  String name = '高等数学（Ⅰ）',
  String score = '48',
  String hours = '80',
  String credit = '5',
}) {
  return ScoreEntry(
    semester: semester,
    courseCode: code,
    courseName: name,
    score: score,
    scoreFlag: '',
    credit: credit,
    totalHours: hours,
    assessmentMethod: '考试',
    courseAttribute: '必修',
    courseNature: '学科教育课',
  );
}

void main() {
  group('collapseScoreEntries', () {
    test('同一课程的正考 / 补考 / 重修合并成一条，取最高分', () {
      final collapsed = collapseScoreEntries([
        _entry(score: '48', hours: '80'),
        _entry(score: '72', hours: '0'),
        _entry(score: '51', hours: '80'),
      ]);
      expect(collapsed, hasLength(1));
      expect(collapsed.single.score, '72');
      expect(collapsed.single.recordCount, 3);
      // 学分只保留一份，避免统计重复累加。
      expect(collapsed.single.credit, '5');
    });

    test('同课程不同学期不会被合并', () {
      final collapsed = collapseScoreEntries([
        _entry(semester: '2022-2023-1', score: '48'),
        _entry(semester: '2023-2024-1', score: '72'),
      ]);
      expect(collapsed, hasLength(2));
      expect(collapsed.every((entry) => entry.recordCount == 1), isTrue);
    });

    test('课程号为空时按课程名合并（研究生成绩表）', () {
      final collapsed = collapseScoreEntries([
        _entry(code: '', name: '自然辩证法', score: '80'),
        _entry(code: '', name: '自然辩证法', score: '85'),
      ]);
      expect(collapsed, hasLength(1));
      expect(collapsed.single.score, '85');
      expect(collapsed.single.recordCount, 2);
    });

    test('等级制按折算分数比较，选优不选良', () {
      final collapsed = collapseScoreEntries([
        _entry(score: '良'),
        _entry(score: '优'),
      ]);
      expect(collapsed.single.score, '优');
    });

    test('全是无法折算的成绩时保留组内第一条', () {
      final collapsed = collapseScoreEntries([
        _entry(score: '缺考'),
        _entry(score: '缓考'),
      ]);
      expect(collapsed.single.score, '缺考');
      expect(collapsed.single.recordCount, 2);
    });
  });

  group('模拟成绩副本', () {
    test('groupKey 不含分数，改分后仍是同一门课', () {
      final original = _entry(score: '70');
      final simulated = original.withSimulatedScore('95');
      expect(simulated.groupKey, original.groupKey);
      expect(original.score, '70');
      expect(simulated.score, '95');
    });

    test('课程号缺失时 groupKey 退回课程名', () {
      final entry = _entry(code: '', name: '自然辩证法');
      expect(entry.groupKey, '2022-2023-1|name:自然辩证法');
    });

    test('模拟副本保留学分与记录次数，只改分数', () {
      final original = _entry(score: '60', credit: '3').withRecordCount(2);
      final simulated = original.withSimulatedScore(' 88 ');
      expect(simulated.score, '88');
      expect(simulated.credit, '3');
      expect(simulated.recordCount, 2);
      // 折算用于统计的绩点跟着模拟分数走。
      expect(parseScoreNumber(simulated.score), 88);
    });
  });
}
