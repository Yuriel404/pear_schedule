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

  group('记录身份与最高分', () {
    test('每条记录都有独立 id，同内容的重复记录靠序号区分', () {
      final indexed = assignScoreRecordIds([
        _entry(score: '48'),
        _entry(score: '72', hours: '0'),
        _entry(score: '72', hours: '0'),
      ]);
      expect(indexed.map((entry) => entry.recordId).toSet(), hasLength(3));
    });

    test('刷新后换了行序，同一条成绩的 id 不变', () {
      final before = assignScoreRecordIds([
        _entry(score: '48', hours: '80'),
        _entry(score: '72', hours: '0'),
      ]);
      final after = assignScoreRecordIds([
        _entry(score: '72', hours: '0'),
        _entry(score: '48', hours: '80'),
      ]);
      expect(
        after.firstWhere((entry) => entry.score == '72').recordId,
        before.firstWhere((entry) => entry.score == '72').recordId,
      );
    });

    test('跨学期重修也属于同一门课（courseKey 不含学期）', () {
      final first = _entry(semester: '2023-2024-2', score: '45');
      final retake = _entry(semester: '2024-2025-1', score: '78');
      expect(first.courseKey, retake.courseKey);
      expect(first.groupKey, isNot(retake.groupKey));
    });

    test('highestScoreEntry 取折算分最高的那条，等级制同样认', () {
      final best = highestScoreEntry([_entry(score: '良'), _entry(score: '优')]);
      expect(best.score, '优');
    });

    test('highestScoreEntry 全折算不出来时取第一条', () {
      final best = highestScoreEntry([
        _entry(score: '缺考'),
        _entry(score: '缓考'),
      ]);
      expect(best.score, '缺考');
    });
  });

  group('collapseScoreEntriesByCourse', () {
    test('跨学期重修通过：只留一条，取及格分，学分只算一份', () {
      final collapsed = collapseScoreEntriesByCourse([
        _entry(semester: '2024-2025-1', score: '45', credit: '3.5'),
        _entry(semester: '2024-2025-1', score: '42', credit: '3.5'),
        _entry(semester: '2024-2025-2', score: '60', credit: '3.5'),
      ]);
      expect(collapsed, hasLength(1));
      expect(collapsed.single.score, '60');
      expect(collapsed.single.semester, '2024-2025-2');
      expect(collapsed.single.credit, '3.5');
      // 整门课的原始记录数，含跨学期那几次。
      expect(collapsed.single.recordCount, 3);
    });

    test('跨学期都没通过：仍合并成一条，取较高分', () {
      final collapsed = collapseScoreEntriesByCourse([
        _entry(semester: '2023-2024-2', score: '34'),
        _entry(semester: '2023-2024-2', score: '27'),
        _entry(semester: '2024-2025-1', score: '31'),
      ]);
      expect(collapsed, hasLength(1));
      expect(collapsed.single.score, '34');
      expect(collapsed.single.recordCount, 3);
    });

    test('不同课程不会被合并', () {
      final collapsed = collapseScoreEntriesByCourse([
        _entry(code: 'A1', name: '甲', score: '70'),
        _entry(code: 'B1', name: '乙', score: '80'),
      ]);
      expect(collapsed, hasLength(2));
    });

    test('课程号缺失时不跨学期合并（研究生成绩表同名讲座很多）', () {
      final collapsed = collapseScoreEntriesByCourse([
        _entry(code: '', name: '自然辩证法', semester: '第 1 学期', score: '55'),
        _entry(code: '', name: '自然辩证法', semester: '第 2 学期', score: '82'),
      ]);
      expect(collapsed, hasLength(2));
    });

    test('同分时保留先修读的那条', () {
      final collapsed = collapseScoreEntriesByCourse([
        _entry(semester: '2024-2025-1', score: '60'),
        _entry(semester: '2025-2026-1', score: '60'),
      ]);
      expect(collapsed.single.semester, '2024-2025-1');
    });
  });

  group('跨学期重修标注', () {
    final all = [
      _entry(semester: '2024-2025-1', score: '45'),
      _entry(semester: '2024-2025-1', score: '42'),
      _entry(semester: '2024-2025-2', score: '60'),
    ];

    test('挂科那条能找到后来通过的那次', () {
      final failed = all.first;
      final pass = findLaterPassedAttempt(all, failed);
      expect(pass?.semester, '2024-2025-2');
      expect(pass?.score, '60');
    });

    test('已经通过的那条不再标注', () {
      expect(findLaterPassedAttempt(all, all.last), isNull);
    });

    test('一直没有通过的不标注', () {
      final failedOnly = [
        _entry(semester: '2023-2024-2', score: '34'),
        _entry(semester: '2024-2025-1', score: '31'),
      ];
      expect(findLaterPassedAttempt(failedOnly, failedOnly.first), isNull);
    });

    test('只有更早学期的通过记录时不算「后来通过」', () {
      final list = [
        _entry(semester: '2024-2025-1', score: '70'),
        _entry(semester: '2025-2026-1', score: '58'),
      ];
      expect(findLaterPassedAttempt(list, list.last), isNull);
    });

    test('重修得来的及格标记为「重修」，第一次就通过的不标', () {
      expect(isRetakePass(all, all.last), isTrue);
      expect(isRetakePass(all, all.first), isFalse);
      final firstTry = [_entry(score: '70')];
      expect(isRetakePass(firstTry, firstTry.single), isFalse);
    });
  });

  group('compareSemesterNames', () {
    test('本科学期按数值比较，负数表示更晚', () {
      expect(compareSemesterNames('2025-2026-1', '2024-2025-2'), lessThan(0));
      expect(
        compareSemesterNames('2024-2025-1', '2024-2025-2'),
        greaterThan(0),
      );
      expect(compareSemesterNames('2024-2025-1', '2024-2025-1'), 0);
    });

    test('研究生「第 N 学期」按数字而不是字符串比较', () {
      expect(compareSemesterNames('第 10 学期', '第 2 学期'), lessThan(0));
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

  group('请评教占位与原始成绩', () {
    test('原始值保留请评教，展示值回退到本地最后成绩', () {
      final placeholder = _entry(score: '成绩请评教').withRetainedScore('93');
      expect(placeholder.score, '成绩请评教');
      expect(placeholder.retainedScore, '93');
      expect(placeholder.displayScore, '93');
      expect(parseScoreNumber(placeholder.displayScore), 93);
    });

    test('原始成绩随成绩存档序列化并恢复', () {
      final placeholder = _entry(score: '成绩请评教').withRetainedScore('93');
      final restored = ScoreEntry.fromJson(placeholder.toJson());
      expect(restored.score, '成绩请评教');
      expect(restored.retainedScore, '93');
      expect(restored.displayScore, '93');
    });
  });
}
