import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/models/semester_score_merge.dart';

const _semester = '2026-2027-1';

CourseBlockData _course({
  required String title,
  String baseName = '',
  String groupName = '',
  String courseCode = '',
  CourseDataSource source = CourseDataSource.remote,
}) {
  return CourseBlockData(
    title: title,
    baseName: baseName,
    groupName: groupName,
    courseCode: courseCode,
    credit: '2',
    teacher: '张老师',
    location: 'IV-101',
    dayIndex: 0,
    startSection: 0,
    sectionCount: 2,
    color: Colors.blue,
    activeWeeks: const [1],
    source: source,
  );
}

ScoreEntry _score({
  required String name,
  String code = '',
  String score = '',
  String semester = _semester,
}) {
  return ScoreEntry(
    semester: semester,
    courseCode: code,
    courseName: name,
    score: score,
    scoreFlag: '',
    credit: '2',
    totalHours: '32',
    assessmentMethod: '',
    courseAttribute: '',
    courseNature: '',
  );
}

void main() {
  group('mergeCurrentSemesterCourses', () {
    test('占位记录用基础课名，不再带分组后缀', () {
      final merged = mergeCurrentSemesterCourses(
        scores: const [],
        courses: [
          _course(
            title: '高等数学（Ⅰ）-B',
            baseName: '高等数学（Ⅰ）',
            groupName: 'B',
            courseCode: '1001',
          ),
          _course(title: '体育（Ⅲ）-橄榄球', baseName: '体育（Ⅲ）', groupName: '橄榄球'),
        ],
        semesterName: _semester,
      );
      expect(merged.map((entry) => entry.courseName), ['高等数学（Ⅰ）', '体育（Ⅲ）']);
    });

    test('课程号相同或基础课名相同都视为已有成绩', () {
      final merged = mergeCurrentSemesterCourses(
        scores: [
          _score(name: '高等数学（Ⅰ）', code: '1001', score: '88'),
          _score(name: '体育（Ⅲ）', code: 'PE01', score: '90'),
        ],
        courses: [
          _course(
            title: '高等数学（Ⅰ）-B',
            baseName: '高等数学（Ⅰ）',
            groupName: 'B',
            courseCode: '1001',
          ),
          _course(title: '体育（Ⅲ）-橄榄球', baseName: '体育（Ⅲ）', groupName: '橄榄球'),
        ],
        semesterName: _semester,
      );
      expect(merged, hasLength(2));
      expect(merged.every((entry) => entry.score.isNotEmpty), isTrue);
    });

    test('同名但课程号不同的课不会压掉本学期占位', () {
      final merged = mergeCurrentSemesterCourses(
        scores: [_score(name: '武器装备概论', code: 'HX000019', score: '80')],
        courses: [
          _course(title: '武器装备概论', baseName: '武器装备概论', courseCode: '01095101'),
        ],
        semesterName: _semester,
      );

      expect(merged, hasLength(2));
      expect(merged.last.courseCode, '01095101');
      expect(merged.last.score, isEmpty);
    });

    test('分组名包含基础课名时仍按原始基础课名去重', () {
      final merged = mergeCurrentSemesterCourses(
        scores: [_score(name: '高等数学', score: '80')],
        courses: [
          _course(title: '高等数学A', baseName: '高等数学', groupName: '高等数学A'),
        ],
        semesterName: _semester,
      );
      expect(merged.single.courseName, '高等数学');
      expect(merged.single.score, '80');
    });

    test('同一门课的多个课表时段只补一条占位', () {
      final merged = mergeCurrentSemesterCourses(
        scores: const [],
        courses: [
          _course(
            title: '高等数学（Ⅰ）-B',
            baseName: '高等数学（Ⅰ）',
            groupName: 'B',
            courseCode: '1001',
          ),
          _course(
            title: '高等数学（Ⅰ）-B',
            baseName: '高等数学（Ⅰ）',
            groupName: 'B',
            courseCode: '1001',
          ),
        ],
        semesterName: _semester,
      );
      expect(merged, hasLength(1));
    });

    test('非本学期成绩不参与去重，其他学期保持原样', () {
      final previous = _score(
        name: '高等数学（Ⅰ）',
        code: '1001',
        score: '60',
        semester: '2025-2026-2',
      );
      final merged = mergeCurrentSemesterCourses(
        scores: [previous],
        courses: [
          _course(
            title: '高等数学（Ⅰ）-B',
            baseName: '高等数学（Ⅰ）',
            groupName: 'B',
            courseCode: '1001',
          ),
        ],
        semesterName: _semester,
      );
      expect(merged, hasLength(2));
      expect(merged.last.semester, _semester);
      expect(merged.last.score, isEmpty);
    });
  });

  group('simulationKeysForEntry', () {
    final schedule = [
      _course(
        title: '高等数学（Ⅰ）-B',
        baseName: '高等数学（Ⅰ）',
        groupName: 'B',
        courseCode: '1001',
      ),
      _course(title: '体育（Ⅲ）-橄榄球', baseName: '体育（Ⅲ）', groupName: '橄榄球'),
    ];

    test('真实成绩行能找回旧版带分组名的模拟键', () {
      final official = _score(name: '体育（Ⅲ）', code: 'PE01', score: '90');
      final keys = simulationKeysForEntry(
        official,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: [official],
      );
      expect(keys.first, official.groupKey);
      expect(keys, contains('$_semester|name:体育（Ⅲ）-橄榄球'));
      expect(keys, contains('$_semester|name:体育（Ⅲ）'));
    });

    test('占位行同样包含旧版带分组名的模拟键', () {
      final placeholder = _score(name: '体育（Ⅲ）');
      final keys = simulationKeysForEntry(
        placeholder,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: const [],
      );
      expect(keys.first, placeholder.groupKey);
      expect(keys, contains('$_semester|name:体育（Ⅲ）-橄榄球'));
    });

    test('课程号缺失的占位行能通过课表课程号找回旧模拟键', () {
      final placeholder = _score(name: '高等数学（Ⅰ）');
      final keys = simulationKeysForEntry(
        placeholder,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: const [],
      );
      expect(keys.first, placeholder.groupKey);
      expect(keys, contains('$_semester|code:1001'));
      expect(keys, contains('$_semester|name:高等数学（Ⅰ）-B'));
    });

    test('同名但课程号不同的课程不会互相并入模拟键', () {
      final required = _score(name: '武器装备概论', code: '01095101', score: '50');
      final elective = _score(name: '武器装备概论', code: 'HX000019', score: '80');
      final keys = simulationKeysForEntry(
        required,
        scheduleCourses: [
          _course(title: '武器装备概论', baseName: '武器装备概论', courseCode: 'HX000019'),
        ],
        scheduleSemesterName: _semester,
        otherScores: [required, elective],
      );

      expect(keys, contains('$_semester|01095101'));
      expect(keys, isNot(contains('$_semester|code:HX000019')));
      expect(keys, isNot(contains('$_semester|HX000019')));
      expect(keys, isNot(contains('$_semester|name:武器装备概论')));
    });

    test('历史学期不套用当前学期课表的别名', () {
      final old = _score(name: '体育（Ⅲ）', code: 'PE01', semester: '2025-2026-2');
      final keys = simulationKeysForEntry(
        old,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: [old],
      );
      expect(keys, isNot(contains('2025-2026-2|name:体育（Ⅲ）-橄榄球')));
    });
  });

  test('模拟与真实循环：占位、真实成绩、已评教、真实成绩始终只有一条', () {
    final schedule = [
      _course(title: '体育（Ⅲ）-橄榄球', baseName: '体育（Ⅲ）', groupName: '橄榄球'),
    ];
    final oldSimulationKey = '$_semester|name:体育（Ⅲ）-橄榄球';

    // 1. 只有课表与本地模拟成绩（旧键）。
    var rows = mergeCurrentSemesterCourses(
      scores: const [],
      courses: schedule,
      semesterName: _semester,
    );
    expect(rows, hasLength(1));
    expect(rows.single.courseName, '体育（Ⅲ）');
    expect(
      simulationKeysForEntry(
        rows.single,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: const [],
      ),
      contains(oldSimulationKey),
    );

    // 2. 真实成绩出现。
    final real = _score(name: '体育（Ⅲ）', code: 'PE01', score: '88');
    rows = mergeCurrentSemesterCourses(
      scores: [real],
      courses: schedule,
      semesterName: _semester,
    );
    expect(rows, hasLength(1));
    expect(rows.single.score, '88');
    expect(
      simulationKeysForEntry(
        rows.single,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: [real],
      ),
      contains(oldSimulationKey),
    );

    // 3. 教务把成绩列替换为评教提示，保留最后一次真实成绩。
    final evaluation = carryRetainedScores(
      [_score(name: '体育（Ⅲ）', code: 'PE01', score: '已评教')],
      [real],
    ).single;
    rows = mergeCurrentSemesterCourses(
      scores: [evaluation],
      courses: schedule,
      semesterName: _semester,
    );
    expect(rows, hasLength(1));
    expect(rows.single.score, '已评教');
    expect(rows.single.displayScore, '88');
    expect(rows.single.retainedScore, '88');
    expect(
      simulationKeysForEntry(
        rows.single,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: [evaluation],
      ),
      contains(oldSimulationKey),
    );

    // 4. 真实成绩恢复，占位不回来，保留成绩也清掉。
    final restored = carryRetainedScores(
      [_score(name: '体育（Ⅲ）', code: 'PE01', score: '92')],
      [evaluation],
    ).single;
    rows = mergeCurrentSemesterCourses(
      scores: [restored],
      courses: schedule,
      semesterName: _semester,
    );
    expect(rows, hasLength(1));
    expect(rows.single.score, '92');
    expect(rows.single.displayScore, '92');
    expect(rows.single.retainedScore, isEmpty);
    expect(
      simulationKeysForEntry(
        rows.single,
        scheduleCourses: schedule,
        scheduleSemesterName: _semester,
        otherScores: [restored],
      ),
      contains(oldSimulationKey),
    );
  });
}
