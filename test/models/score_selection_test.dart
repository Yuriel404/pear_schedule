import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/models/score_selection.dart';

ScoreEntry _entry({
  String semester = '2023-2024-2',
  String code = '11123301',
  String name = '高等数学（Ⅰ）',
  String score = '48',
  String hours = '80',
  String credit = '5',
  String nature = '学科教育课',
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
    courseNature: nature,
  );
}

/// 每次都当作「第一次见到这些课程」来同步（模拟冷启动）。
ScoreSelection _freshSync(
  Iterable<ScoreEntry> records, {
  bool Function(ScoreEntry entry)? selectByDefault,
}) {
  final selection = ScoreSelection();
  selection.sync(
    assignScoreRecordIds(records),
    selectByDefault: selectByDefault ?? (_) => true,
  );
  return selection;
}

void main() {
  group('默认勾选最高分', () {
    test('同一学期考了三次，只勾折算分最高的那条', () {
      final records = assignScoreRecordIds([
        _entry(score: '48', hours: '80'),
        _entry(score: '72', hours: '0'),
        _entry(score: '51', hours: '80'),
      ]);
      final selection = _freshSync(records);
      expect(records.where(selection.isSelected).single.score, '72');
    });

    test('跨学期重修也只看这门课整体，勾的是及格那次', () {
      final records = assignScoreRecordIds([
        _entry(semester: '2023-2024-2', score: '45'),
        _entry(semester: '2024-2025-1', score: '78'),
      ]);
      final selection = _freshSync(records);
      final selected = records.where(selection.isSelected).toList();
      expect(selected, hasLength(1));
      expect(selected.single.semester, '2024-2025-1');
    });

    test('默认不勾通识选修 / 英语类课程', () {
      final records = assignScoreRecordIds([
        _entry(name: '大学英语（一）', score: '82'),
        _entry(code: 'B1', name: '中国近代史纲要', score: '90', nature: '通识教育选修课'),
        _entry(code: 'C1', name: '线性代数', score: '88'),
      ]);
      final selection = ScoreSelection()
        ..sync(
          records,
          selectByDefault: (entry) =>
              !(entry.courseNature.trim() == '通识教育选修课' ||
                  entry.courseName.contains('英语')),
        );
      expect(records.where(selection.isSelected).single.courseName, '线性代数');
    });
  });

  group('手动改选只能勾一个', () {
    test('勾低分会自动取消高分那条', () {
      final records = assignScoreRecordIds([
        _entry(score: '48', hours: '80'),
        _entry(score: '72', hours: '0'),
      ]);
      final selection = _freshSync(records);
      final low = records.firstWhere((entry) => entry.score == '48');
      selection.select(low);

      final selected = records.where(selection.isSelected).toList();
      expect(selected, hasLength(1));
      expect(selected.single.score, '48');

      // 再勾回高分，低分同样自动取消。
      final high = records.firstWhere((entry) => entry.score == '72');
      selection.select(high);
      expect(records.where(selection.isSelected).single.score, '72');
    });

    test('取消勾选后这门课整体不计入', () {
      final records = assignScoreRecordIds([_entry(score: '48')]);
      final selection = _freshSync(records);
      selection.deselect(records.single);
      expect(records.where(selection.isSelected), isEmpty);
    });

    test('用户取消过之后，刷新不会自动勾回来', () {
      final records = assignScoreRecordIds([
        _entry(score: '48'),
        _entry(score: '72', semester: '2024-2025-1'),
      ]);
      final selection = _freshSync(records);
      records.forEach(selection.deselect);
      selection.sync(records, selectByDefault: (_) => true);
      expect(records.where(selection.isSelected), isEmpty);
    });

    test('刷新时新出现的课程照样自动勾最高分', () {
      final selection = _freshSync(assignScoreRecordIds([_entry(score: '48')]));
      final refreshed = assignScoreRecordIds([
        _entry(score: '48'),
        _entry(code: 'B1', name: '大学物理', score: '86'),
      ]);
      selection.sync(refreshed, selectByDefault: (_) => true);
      // 老课程保持原勾选，新课程按最高分补上。
      expect(
        refreshed.where(selection.isSelected).map((entry) => entry.courseName),
        containsAll(<String>['高等数学（Ⅰ）', '大学物理']),
      );
    });
  });

  group('记录身份', () {
    test('勾好的那条在刷新后仍是同一条（行序变了也不串）', () {
      final before = assignScoreRecordIds([
        _entry(score: '48', hours: '80'),
        _entry(score: '72', hours: '0'),
      ]);
      final selection = _freshSync(before);
      final high = before.firstWhere((entry) => entry.score == '72');
      expect(selection.isSelected(high), isTrue);

      final after = assignScoreRecordIds([
        _entry(score: '72', hours: '0'),
        _entry(score: '48', hours: '80'),
      ]);
      selection.sync(after, selectByDefault: (_) => true);
      expect(
        after.where(selection.isSelected).single.score,
        '72',
      );
    });
  });
}
