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
      // 节次的一端补到的也是**大节边界**（第一组首 / 第五组尾）。
      expect(
        CourseLocationFilters.empty.withSectionRange(end: 2).sectionRangeFields,
        const ['1', '5'],
      );
      expect(
        CourseLocationFilters.empty
            .withSectionRange(start: 3)
            .sectionRangeFields,
        const ['6', '13'],
      );
    });

    test('节次按大节提交：jc1/jc2 永远落在节次组边界上', () {
      expect(
        CourseLocationFilters.empty
            .withSectionRange(start: 1, end: 1)
            .sectionRangeFields,
        const ['1', '3'],
      );
      expect(
        CourseLocationFilters.empty
            .withSectionRange(start: 4, end: 5)
            .sectionRangeFields,
        const ['8', '13'],
      );

      // 教务只认大节：组内的小节号（1-2、2-4 之类）会被当成整组处理，
      // 所以模型必须构造不出这种值。
      final starts = <int>{};
      final ends = <int>{};
      for (
        var start = CourseLocationFilters.minSectionGroup;
        start <= CourseLocationFilters.maxSectionGroup;
        start++
      ) {
        for (
          var end = start;
          end <= CourseLocationFilters.maxSectionGroup;
          end++
        ) {
          final fields = CourseLocationFilters.empty
              .withSectionRange(start: start, end: end)
              .sectionRangeFields;
          starts.add(int.parse(fields[0]));
          ends.add(int.parse(fields[1]));
        }
      }
      expect(starts, {1, 4, 6, 8, 11});
      expect(ends, {3, 5, 7, 10, 13});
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
          start: 3,
          end: 1,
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
          '第一大节至第二大节',
        ],
      );
      expect(
        summaries.first.kind,
        CourseLocationFilterKind.teachingDepartment,
      );
    });

    test('节次摘要只说大节，不写小节号', () {
      expect(
        CourseLocationFilters.empty
            .withSectionRange(start: 2, end: 2)
            .summaries(options)
            .single
            .label,
        '第二大节',
      );
      expect(
        CourseLocationFilters.empty
            .withSectionRange(start: 2)
            .summaries(options)
            .single
            .label,
        '第二大节起',
      );
      expect(
        CourseLocationFilters.empty
            .withSectionRange(end: 3)
            .summaries(options)
            .single
            .label,
        '第三大节止',
      );
      expect(CourseLocationFilters.sectionGroupLabel(5), '第五大节');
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
