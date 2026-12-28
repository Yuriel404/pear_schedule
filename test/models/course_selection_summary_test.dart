import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_category_catalog.dart';
import 'package:njust_schedule/models/course_selection_summary.dart';
import 'package:njust_schedule/models/score_entry.dart';

ScoreEntry _score({
  String courseCode = '',
  String courseName = '课程',
  String score = '85',
  String credit = '2',
  String courseNature = '学科教育课',
  String semester = '2024-2025-1',
}) {
  return ScoreEntry(
    semester: semester,
    courseCode: courseCode,
    courseName: courseName,
    score: score,
    scoreFlag: '',
    credit: credit,
    totalHours: '',
    assessmentMethod: '',
    courseAttribute: '',
    courseNature: courseNature,
  );
}

CourseCategoryCatalog _catalog() => CourseCategoryCatalog.tryParse([
  {'course_code': 'A1', 'course_name': '甲选修', 'category': '自然科技类'},
  {'course_code': 'B1', 'course_name': '乙选修', 'category': '艺术审美类'},
])!;

void main() {
  group('选课情况汇总', () {
    test('一级按课程性质分组，所有课程都有归属', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(courseNature: '通识教育课', courseCode: 'T1'),
          _score(courseNature: '学科教育课', courseCode: 'S1'),
          _score(courseNature: '专业教育课', courseCode: 'M1'),
          _score(courseNature: '专业选修课', courseCode: 'E1'),
          _score(courseNature: '通识教育选修课', courseCode: 'G1'),
        ],
        catalog: _catalog(),
      );

      expect(summary.groups.length, 5);
      expect(
        summary.groups.map((group) => group.nature).toList(),
        ['通识教育选修课', '通识教育课', '学科教育课', '专业教育课', '专业选修课'],
      );
      expect(
        summary.groups.fold<int>(0, (sum, group) => sum + group.courseCount),
        5,
      );
    });

    test('通识选修组内按分类表细分，未匹配进未分类且置底', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'A1',
            score: '88',
            credit: '2',
          ),
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'B1',
            score: '90',
            credit: '1',
          ),
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'C1',
            courseName: '未收录选修',
            score: '80',
            credit: '0.5',
          ),
          _score(courseNature: '专业教育课', courseCode: 'M1', credit: '3'),
        ],
        catalog: _catalog(),
      );

      final elective = summary.generalElectiveGroup!;
      expect(elective.courseCount, 3);
      expect(elective.categories.length, 3);
      expect(elective.categories.last.isUnclassified, isTrue);
      expect(summary.classifiedElectiveCount, 2);
      expect(summary.unclassifiedElectiveCount, 1);
      expect(summary.electiveCategoryCount, 2);
      // 其他性质组没有二级分类。
      expect(
        summary.groups
            .firstWhere((group) => group.nature == '专业教育课')
            .categories,
        isEmpty,
      );
    });

    test('性质被改名但分类表能查到 → 仍归入通识教育选修课', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(courseNature: '专业选修课', courseCode: 'A1', score: '90'),
        ],
        catalog: _catalog(),
      );

      expect(summary.groups.length, 1);
      expect(summary.groups.single.nature, '通识教育选修课');
      expect(summary.groups.single.categories.single.category, '自然科技类');
      expect(summary.generalElectiveEarnedCredits, 2);
    });

    test('同名必修课不因分类表里的通识选修被误归入通识选修', () {
      final catalog = CourseCategoryCatalog.tryParse([
        {
          'course_code': 'HX000019',
          'course_name': '武器装备概论',
          'category': '自然科技类',
        },
      ])!;
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(
            courseNature: '专业教育课',
            courseCode: '01095101',
            courseName: '武器装备概论',
            score: '50',
            credit: '1',
            semester: '2026-2027-1',
          ),
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'HX000019',
            courseName: '武器装备概论',
            score: '80',
            credit: '2',
          ),
        ],
        catalog: catalog,
      );

      final major = summary.groups.firstWhere(
        (group) => group.nature == '专业教育课',
      );
      expect(major.courseCount, 1);
      expect(major.courses.single.entry.courseCode, '01095101');
      expect(major.failedCount, 1);

      final elective = summary.generalElectiveGroup!;
      expect(elective.courseCount, 1);
      expect(elective.courses.single.entry.courseCode, 'HX000019');
      expect(elective.courses.single.category, '自然科技类');
      expect(summary.generalElectiveEarnedCredits, 2);
    });

    test('专业选修课不并入通识选修汇总', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(courseNature: '专业选修课', courseCode: 'E1', credit: '5'),
          _score(courseNature: '通识教育选修课', courseCode: 'A1', credit: '2'),
        ],
        catalog: _catalog(),
      );

      expect(summary.generalElectiveEarnedCredits, 2);
      expect(summary.generalElectiveCount, 1);
      final majorElective = summary.groups.firstWhere(
        (group) => group.nature == '专业选修课',
      );
      expect(majorElective.earnedCredits, 5);
    });

    test('未通过课程只计入课程数与课程学分，不计入已获学分', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'A1',
            score: '85',
            credit: '2',
          ),
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'B1',
            score: '50',
            credit: '3',
          ),
        ],
        catalog: _catalog(),
      );

      expect(summary.generalElectiveCount, 2);
      expect(summary.generalElectivePassedCount, 1);
      expect(summary.generalElectiveTotalCredits, 5);
      expect(summary.generalElectiveEarnedCredits, 2);
    });

    test('等级制按折算判断通过，无法识别的文本按未通过', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'A1',
            score: '良',
            credit: '2',
          ),
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'B1',
            score: '不合格',
            credit: '1',
          ),
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'C1',
            score: '缺考',
            credit: '1',
          ),
        ],
        catalog: _catalog(),
      );

      expect(summary.generalElectivePassedCount, 1);
      expect(summary.generalElectiveEarnedCredits, 2);
    });

    test('「合格」文本视为通过', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'A1',
            score: '合格',
            credit: '1',
          ),
        ],
        catalog: _catalog(),
      );

      expect(summary.generalElectiveEarnedCredits, 1);
    });

    test('分类表未加载时，通识选修课仍按性质成组、内部全部未分类', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(
            courseNature: '通识教育选修课',
            courseCode: 'A1',
            courseName: '甲选修',
            score: '90',
            credit: '2',
          ),
          _score(courseNature: '专业教育课', courseCode: 'M1'),
        ],
        catalog: null,
      );

      final elective = summary.generalElectiveGroup!;
      expect(elective.courseCount, 1);
      expect(elective.categories.single.isUnclassified, isTrue);
      expect(summary.catalogLoaded, isFalse);
      expect(summary.groups.length, 2);
    });

    test('性质为空 → 未标注性质，且排在最后', () {
      final summary = buildCourseSelectionSummary(
        entries: [
          _score(courseNature: '', courseCode: 'X1'),
          _score(courseNature: '学科教育课', courseCode: 'S1'),
          _score(courseNature: '自定义性质', courseCode: 'Z1'),
        ],
        catalog: null,
      );

      expect(
        summary.groups.map((group) => group.nature).toList(),
        ['学科教育课', '自定义性质', '未标注性质'],
      );
    });

    test('跨学期重修通过只算一门、只算一次学分', () {
      // 24-25-1 挂两次（正考 45 / 补考 42），24-25-2 重修 60 通过。
      final summary = buildCourseSelectionSummary(
        entries: collapseScoreEntriesByCourse([
          _score(
            courseCode: 'P1',
            courseName: '大学物理（Ⅱ）',
            score: '45',
            credit: '3.5',
            courseNature: '通识教育课',
            semester: '2024-2025-1',
          ),
          _score(
            courseCode: 'P1',
            courseName: '大学物理（Ⅱ）',
            score: '42',
            credit: '3.5',
            courseNature: '通识教育课',
            semester: '2024-2025-1',
          ),
          _score(
            courseCode: 'P1',
            courseName: '大学物理（Ⅱ）',
            score: '60',
            credit: '3.5',
            courseNature: '通识教育课',
            semester: '2024-2025-2',
          ),
        ]),
        catalog: null,
      );

      final group = summary.groups.single;
      expect(group.courseCount, 1);
      expect(group.passedCount, 1);
      expect(group.failedCount, 0);
      // 学分只能出现一次，否则「课程学分合计」会被重修那次撑大。
      expect(group.totalCredits, 3.5);
      expect(group.earnedCredits, 3.5);
    });

    test('跨学期重修仍未通过时，计一门未通过', () {
      final summary = buildCourseSelectionSummary(
        entries: collapseScoreEntriesByCourse([
          _score(
            courseCode: 'P2',
            courseName: '高等数学（Ⅱ）',
            score: '34',
            credit: '6',
            courseNature: '通识教育课',
            semester: '2023-2024-2',
          ),
          _score(
            courseCode: 'P2',
            courseName: '高等数学（Ⅱ）',
            score: '31',
            credit: '6',
            courseNature: '通识教育课',
            semester: '2024-2025-1',
          ),
        ]),
        catalog: null,
      );

      final group = summary.groups.single;
      expect(group.courseCount, 1);
      expect(group.failedCount, 1);
      expect(group.totalCredits, 6);
      expect(group.earnedCredits, 0);
    });

    test('学分格式：整数不带小数，小数保留一位', () {
      expect(formatCredits(2), '2');
      expect(formatCredits(0.5), '0.5');
      expect(formatCredits(3.5), '3.5');
      expect(formatCredits(0), '0');
      // 逐门累加会留下浮点尾差，展示时按一位小数收敛。
      expect(formatCredits(46.00000000000001), '46');
      expect(formatCredits(0.1 + 0.2), '0.3');
    });
  });
}
