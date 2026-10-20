import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_location_filter.dart';

/// 高级搜索的筛选条件模型。
///
/// 这里覆盖的核心是「模型怎么变成教务表单的字段」：九个字段一个都不能少，
/// 缺少任何一个教务都会当成无效查询，而字段全空又会退化成全量查询
/// ——两条边界都由这里的用例钉住。
void main() {
  const options = CourseLocationFilterOptions(
    teachingDepartments: [
      CourseFilterOption(value: '003', label: '化学与化工学院'),
      CourseFilterOption(value: '0VfOo4Byom', label: '中法工程师学院 [065]'),
    ],
    offeringDepartments: [
      CourseFilterOption(value: '003', label: '化学与化工学院'),
      CourseFilterOption(value: '020', label: '学生工作处'),
    ],
    courseProperties: [
      CourseFilterOption(value: '1', label: '必修'),
      CourseFilterOption(value: '4', label: '公选'),
    ],
  );

  group('范围字段', () {
    test('都不用时是空串对：教务要求字段齐全，空串即不限', () {
      final fields = CourseLocationFilters.empty.weekRangeFields;
      expect(fields, const ['', '']);
      expect(CourseLocationFilters.empty.sectionRangeFields, const ['', '']);
    });

    test('只给起点按「从此往后」补到边界，只给终点同理', () {
      expect(
        CourseLocationFilters.empty.withWeekRange(start: 5).weekRangeFields,
        const ['5', '30'],
      );
      expect(
        CourseLocationFilters.empty.withWeekRange(end: 8).weekRangeFields,
        const ['1', '8'],
      );
      expect(
        CourseLocationFilters.empty.withSectionRange(end: 10).sectionRangeFields,
        const ['1', '10'],
      );
    });

    test('两端都给就原样提交', () {
      expect(
        CourseLocationFilters.empty.withWeekRange(
          start: 3,
          end: 7,
        ).weekRangeFields,
        const ['3', '7'],
      );
    });
  });

  group('启用计数与空判定', () {
    test('一条「范围」只算一个条件', () {
      expect(CourseLocationFilters.empty.isEmpty, isTrue);
      expect(CourseLocationFilters.empty.activeCount, 0);

      final filters = CourseLocationFilters.empty
          .withWeekRange(start: 3, end: 7)
          .withOfferingDepartment('003')
          .withCourseProperty('1');
      expect(filters.isEmpty, isFalse);
      expect(filters.activeCount, 3);
    });

    test('范围倒过来是不合法的组合', () {
      expect(CourseLocationFilters.empty.hasValidRanges, isTrue);
      expect(
        CourseLocationFilters.empty.withWeekRange(start: 9, end: 4).hasValidRanges,
        isFalse,
      );
      expect(
        CourseLocationFilters.empty.withSectionRange(
          start: 6,
          end: 2,
        ).hasValidRanges,
        isFalse,
      );
    });
  });

  group('摘要', () {
    test('用下拉选项把 value 翻译成人话', () {
      final filters = CourseLocationFilters.empty
          .withTeachingDepartment('0VfOo4Byom')
          .withOfferingDepartment('020')
          .withCourseProperty('4')
          .withWeekRange(start: 3, end: 7)
          .withSectionRange(start: 1, end: 2);
      final summaries = filters.summaries(options);
      expect(
        summaries.map((summary) => summary.label),
        const [
          '上课院系 中法工程师学院 [065]',
          '开课院系 学生工作处',
          '类型 公选',
          '第 3-7 周',
          '第 1-2 节',
        ],
      );
      expect(
        summaries.first.kind,
        CourseLocationFilterKind.teachingDepartment,
      );
    });

    test('选项还没抓到时退回显示 value，不让用户看不懂自己的选择', () {
      final filters = CourseLocationFilters.empty.withTeachingDepartment('003');
      expect(
        filters.summaries(CourseLocationFilterOptions.empty).single.label,
        '上课院系 003',
      );
    });
  });

  group('逐条删除', () {
    test('删掉一个不影响其余条件', () {
      final filters = CourseLocationFilters.empty
          .withTeachingDepartment('003')
          .withWeekRange(start: 3, end: 7);
      final cleared = filters.clear(CourseLocationFilterKind.teachingDepartment);
      expect(cleared.teachingDepartment, isNull);
      expect(cleared.weekRangeFields, const ['3', '7']);

      expect(
        filters.clear(CourseLocationFilterKind.weekRange).isEmpty,
        isFalse,
      );
      expect(filters.clear(CourseLocationFilterKind.weekRange).activeCount, 1);
    });

    test('空字符串当没选（下拉的「不限」回传空串）', () {
      final filters = CourseLocationFilters.empty.withTeachingDepartment('');
      expect(filters.isEmpty, isTrue);
    });
  });
}
