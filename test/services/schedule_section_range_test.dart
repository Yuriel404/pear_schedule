import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/schedule_xls_models.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';

/// 教务课表页有三份数据（页面网格 / 明细列表 / 打印导出），各自只覆盖一部分
/// 信息。这里钉住合一时用到的两条硬规则：
///
/// 1. 节次以明细列表（table data）为准——打印导出只画大节，照它算会把
///    08:50 的课当成 08:00 的早八；
/// 2. 明细列表的多段写法收成一段，集中实践「1-10 节」就是直接铺满。
void main() {
  group('unionSectionRange', () {
    test('单段精确写法原样返回：第一大节里的 2-3 节不前移到第 1 节', () {
      expect(NjustJwcService.unionSectionRange([(2, 3)]), (2, 3));
    });

    test('第二大节里实到第 5 节（11:30）：不退回 10:40', () {
      expect(NjustJwcService.unionSectionRange([(5, 5)]), (5, 5));
    });

    test('集中实践「1-10 节」：直接铺满，不截断成 1-3 节', () {
      expect(NjustJwcService.unionSectionRange([(1, 10)]), (1, 10));
    });

    test('单双周拆成两段（1-2 节 / 2-3 节）：收成 1-3 节', () {
      expect(NjustJwcService.unionSectionRange([(1, 2), (2, 3)]), (1, 3));
    });

    test('多段乱序也按最小起点、最大终点收拢', () {
      expect(NjustJwcService.unionSectionRange([(6, 7), (4, 5)]), (4, 7));
    });

    test('空档多段（1-1 节 / 3-3 节）：中间的空节一起算进去', () {
      expect(NjustJwcService.unionSectionRange([(1, 1), (3, 3)]), (1, 3));
    });
  });

  group('CourseBlockData.sectionRangeUnconfirmed', () {
    CourseBlockData build({bool unconfirmed = true}) => CourseBlockData(
      title: '电路',
      location: 'IV-C101',
      teacher: '某老师',
      dayIndex: 0,
      startSection: 0,
      sectionCount: 3,
      color: const Color(0xFF8FD3C7),
      activeWeeks: const [1, 2, 3],
      sectionRangeUnconfirmed: unconfirmed,
    );

    test('默认是 false，老数据读回来不会变成待确认', () {
      final json = build(unconfirmed: false).toJson();
      expect(json.containsKey('sectionRangeUnconfirmed'), isFalse);
      expect(CourseBlockData.fromJson(json).sectionRangeUnconfirmed, isFalse);
    });

    test('JSON 往返保留标记', () {
      final restored = CourseBlockData.fromJson(build().toJson());
      expect(restored.sectionRangeUnconfirmed, isTrue);
    });

    test('copyWith 改备注不会把标记洗掉', () {
      final copied = build().copyWith(note: '带作业');
      expect(copied.sectionRangeUnconfirmed, isTrue);
    });

    test('copyWith 也不会洗掉周次待确认', () {
      final course = CourseBlockData(
        title: '电路',
        location: 'IV-C101',
        teacher: '某老师',
        dayIndex: 0,
        startSection: 0,
        sectionCount: 3,
        color: const Color(0xFF8FD3C7),
        activeWeeks: const [1],
        weeksUnconfirmed: true,
      );
      expect(course.copyWith(note: '带作业').weeksUnconfirmed, isTrue);
    });
  });

  group('三源合一', () {
    final service = NjustJwcService();

    XlsScheduleLesson lesson({
      required String name,
      int dayIndex = 0,
      int bigSectionIndex = 0,
      List<int> weeks = const [1],
      String classroom = '',
      String teacher = '',
    }) => XlsScheduleLesson(
      courseName: name,
      teacher: teacher,
      classroom: classroom,
      weekRaw: '',
      weeks: weeks,
      dayIndex: dayIndex,
      bigSectionIndex: bigSectionIndex,
    );

    test('明细表的 2-3 节覆盖导出的大节：08:50 不再是早八，字段互相补齐', () {
      final blocks = service.debugMergeScheduleSources(
        xlsLessons: [
          lesson(name: '电路', classroom: 'IV-106', weeks: const [1, 2, 3]),
        ],
        sectionRangesByKey: {
          '电路|星期一|第一大节': [(2, 3)],
        },
        courseInfoByName: {'电路': (courseCode: '21420102', credit: '3')},
        gridItems: [
          (
            name: '电路',
            day: '星期一',
            bigSection: '第一大节',
            weeks: '1-16(周)',
            classroom: 'IV-106',
            teacher: '张老师',
            groupName: '',
          ),
        ],
      );

      expect(blocks, hasLength(1));
      final block = blocks.single;
      expect(block.startSection, 1); // 第 2 节 → 08:50
      expect(block.sectionCount, 2); // 第 2-3 节
      expect(block.teacher, '张老师'); // 导出没有教师 → 网格补
      expect(block.courseCode, '21420102'); // 只有明细列表有
      expect(block.credit, '3');
      expect(block.activeWeeks, [1, 2, 3]); // 导出的精确周次优先于网格
      expect(block.sectionRangeUnconfirmed, isFalse);
    });

    test('集中实践 1-10 节直接铺满，覆盖到的四个大节格子只出一块', () {
      final blocks = service.debugMergeScheduleSources(
        xlsLessons: [
          // 打印导出按大节画格子，1-10 节会占满前四个大节（第五大节是
          // 11-13 节，不在范围内，教务不会画）。
          for (var big = 0; big < 4; big++)
            lesson(
              name: '高分子成型综合实验',
              bigSectionIndex: big,
              weeks: const [3, 4],
              teacher: '应宗荣',
            ),
        ],
        sectionRangesByKey: {
          '高分子成型综合实验|星期一|第一大节': [(1, 10)],
        },
      );

      expect(blocks, hasLength(1));
      expect(blocks.single.startSection, 0);
      expect(blocks.single.sectionCount, 10);
      expect(blocks.single.activeWeeks, [3, 4]);
    });

    test('明细列表没有这个时段：按大节起点显示并标记节次待确认', () {
      final blocks = service.debugMergeScheduleSources(
        xlsLessons: [lesson(name: '大学物理', dayIndex: 1, bigSectionIndex: 1)],
      );

      expect(blocks, hasLength(1));
      expect(blocks.single.startSection, 3); // 第 4 节
      expect(blocks.single.sectionCount, 2);
      expect(blocks.single.sectionRangeUnconfirmed, isTrue);
    });

    test('打印导出缺失：节次照明细表、周次照网格', () {
      final blocks = service.debugMergeScheduleSources(
        sectionRangesByKey: {
          '电路|星期二|第二大节': [(4, 5)],
        },
        gridItems: [
          (
            name: '电路',
            day: '星期二',
            bigSection: '第二大节',
            weeks: '9-12(周)',
            classroom: 'IV-B303',
            teacher: '刘琳',
            groupName: '',
          ),
        ],
      );

      expect(blocks, hasLength(1));
      expect(blocks.single.startSection, 3); // 第 4 节
      expect(blocks.single.sectionCount, 2);
      expect(blocks.single.activeWeeks, [9, 10, 11, 12]);
      expect(blocks.single.weeksUnconfirmed, isFalse);
      expect(blocks.single.location, 'IV-B303');
    });

    test('明细给 1-9 节：导出画的第 8-10 节格子只有一半在内，也要并进同一块', () {
      // 整格判定（要求 8-10 完全落在 1-9 内）会拒绝吸收，于是同一段课裂成
      // 「1-9 节」和「8-10 节」两块，后一块还顶着大节默认节次。
      final blocks = service.debugMergeScheduleSources(
        xlsLessons: [
          for (var big = 0; big < 4; big++)
            lesson(name: '工程训练', bigSectionIndex: big, weeks: const [5]),
        ],
        sectionRangesByKey: {
          '工程训练|星期一|第一大节': [(1, 9)],
        },
      );

      expect(blocks, hasLength(1));
      expect(blocks.single.startSection, 0);
      expect(blocks.single.sectionCount, 9);
    });

    test('只有网格数据的格子也并进明细那一段：不会多出一块假课', () {
      // 打印导出模板不画某些格子（常见于跨全天的集中实践），这时骨架里只剩
      // 网格键，节次只能照大节默认算——并进明细时段才是对的。
      final blocks = service.debugMergeScheduleSources(
        sectionRangesByKey: {
          '工程训练|星期一|第一大节': [(1, 10)],
        },
        gridItems: [
          for (final section in const ['第一大节', '第二大节', '第三大节'])
            (
              name: '工程训练',
              day: '星期一',
              bigSection: section,
              weeks: '5-6(周)',
              classroom: '工培中心',
              teacher: '王老师',
              groupName: '',
            ),
        ],
      );

      expect(blocks, hasLength(1));
      expect(blocks.single.sectionCount, 10);
      expect(blocks.single.activeWeeks, [5, 6]); // 周次从网格读
      expect(blocks.single.location, '工培中心');
    });

    test('同一天上午一节、下午一节：明细只给上午时，下午不会被并掉', () {
      final blocks = service.debugMergeScheduleSources(
        xlsLessons: [
          lesson(name: '电路', bigSectionIndex: 0),
          lesson(name: '电路', bigSectionIndex: 2),
        ],
        sectionRangesByKey: {
          '电路|星期一|第一大节': [(2, 3)],
        },
      );

      expect(blocks, hasLength(2));
      final morning = blocks.firstWhere((block) => block.startSection == 1);
      expect(morning.sectionCount, 2); // 明细表说了算：第 2-3 节
      final afternoon = blocks.firstWhere((block) => block.startSection == 5);
      expect(afternoon.sectionCount, 2); // 第 6-7 节，退回大节默认
    });

    // 「分组名」就是教务的分班信息（高等数学（Ⅰ）B 班、体育（Ⅲ）橄榄球）。
    // 只有课表网格放大后的完整格子有它，打印导出与明细列表都没有——这正是
    // 主数据源换成打印导出后分班后缀整片消失的原因。
    test('分班信息（分组名）从网格补回标题：高等数学（Ⅰ）-B', () {
      final blocks = service.debugMergeScheduleSources(
        xlsLessons: [lesson(name: '高等数学（Ⅰ）', bigSectionIndex: 0)],
        gridItems: [
          (
            name: '高等数学（Ⅰ）',
            day: '星期一',
            bigSection: '第一大节',
            weeks: '5-13(周)',
            classroom: 'I-302',
            teacher: '陈卫民',
            groupName: 'B',
          ),
        ],
      );

      expect(blocks.single.title, '高等数学（Ⅰ）-B');
    });

    test('分组名是完整课程名时不重复拼：不出现「高等数学-高等数学A」', () {
      final blocks = service.debugMergeScheduleSources(
        xlsLessons: [lesson(name: '高等数学', bigSectionIndex: 0)],
        gridItems: [
          (
            name: '高等数学',
            day: '星期一',
            bigSection: '第一大节',
            weeks: '5-13(周)',
            classroom: 'I-302',
            teacher: '陈卫民',
            groupName: '高等数学A',
          ),
        ],
      );

      expect(blocks.single.title, '高等数学A');
    });

    test('课程名已带分组后缀时原样保留，不拼成两遍', () {
      // 这一条只验拼接规则本身：打印导出与网格的课程名不一致时两源本来就会
      // 各出一块（键按名字对齐），那是另一个问题，不该由拼接函数背。
      expect(
        NjustJwcService.composeCourseTitle(
          name: '体育（Ⅲ）-橄榄球',
          groupName: '橄榄球',
        ),
        '体育（Ⅲ）-橄榄球',
      );
      expect(
        NjustJwcService.composeCourseTitle(name: '电路', groupName: ''),
        '电路',
      );
      expect(
        NjustJwcService.composeCourseTitle(name: '电路', groupName: '电路'),
        '电路',
      );
    });
  });
}
