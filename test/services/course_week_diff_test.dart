import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_adjustment.dart';
import 'package:njust_schedule/models/course_adjustment_resolver.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/course_week_change.dart';
import 'package:njust_schedule/services/course_week_change_copy.dart';
import 'package:njust_schedule/services/course_week_diff_service.dart';

/// 造一门课：默认第 1-3 周、周一 1-2 节、教三201。
CourseBlockData _course({
  String title = '高等数学',
  String teacher = '刘老师',
  String code = '',
  int day = 0,
  int start = 0,
  int count = 2,
  String location = '教三201',
  List<int> weeks = const [1, 2, 3],
  bool unconfirmed = false,
  CourseDataSource source = CourseDataSource.remote,
  String group = '',
  String id = '',
}) {
  return CourseBlockData(
    id: id,
    source: source,
    title: title,
    location: location,
    teacher: teacher,
    courseCode: code,
    groupName: group,
    dayIndex: day,
    startSection: start,
    sectionCount: count,
    color: const Color(0xFF8FD3C7),
    activeWeeks: weeks,
    weeksUnconfirmed: unconfirmed,
  );
}

CourseWeekDiff _diff(
  List<CourseBlockData> courses, {
  int target = 2,
  int baseline = 1,
  CourseWeekBaseline kind = CourseWeekBaseline.current,
  CourseAdjustmentResolver resolver = CourseAdjustmentResolver.none,
}) {
  return const CourseWeekDiffService().compute(
    courses: courses,
    targetWeek: target,
    baselineWeek: baseline,
    baseline: kind,
    resolver: resolver,
  );
}

void main() {
  group('判定：新增 / 结课', () {
    test('基准周没有、目标周有 → 新开课', () {
      final courses = [
        _course(title: '大学物理', weeks: [1, 2]),
        _course(title: '材料力学', weeks: [2, 3]),
      ];
      final diff = _diff(courses);

      expect(diff.isReliable, isTrue);
      expect(diff.added.map((item) => item.title), ['材料力学']);
      expect(diff.removed, isEmpty);
      expect(weekChangeSummary(diff), '新开课 材料力学');
    });

    test('基准周有、目标周没有 → 已结课', () {
      final courses = [
        _course(title: '大学物理', weeks: [1, 2]),
        _course(title: '材料力学', weeks: [1]),
      ];
      final diff = _diff(courses);

      expect(diff.removed.map((item) => item.title), ['材料力学']);
      expect(weekChangeSummary(diff), '材料力学 已结课');
    });

    test('门数不变但换了两门课：是 1 新增 + 1 结课，不是「调整」', () {
      final courses = [
        _course(title: '大学物理', weeks: [1]),
        _course(title: '材料力学', weeks: [2]),
      ];
      final diff = _diff(courses);

      expect(diff.added.single.title, '材料力学');
      expect(diff.removed.single.title, '大学物理');
      expect(diff.adjusted, isEmpty);
      expect(weekChangeSummary(diff), '新开课 材料力学；大学物理 已结课');
    });
  });

  group('判定：内容变化', () {
    test('时间平移 → 改到', () {
      final courses = [
        _course(title: '数据结构', weeks: [1], day: 0),
        _course(title: '数据结构', weeks: [2], day: 1),
      ];
      final diff = _diff(courses);

      expect(diff.adjusted.single.reason, CourseWeekAdjustReason.time);
      expect(weekChangeSummary(diff), '数据结构 改到 周二 1-2 节');
    });

    test('地点平移 → 换到', () {
      final courses = [
        _course(title: '大学英语', weeks: [1], location: '教一305'),
        _course(title: '大学英语', weeks: [2], location: '教二210'),
      ];
      final diff = _diff(courses);

      expect(diff.adjusted.single.reason, CourseWeekAdjustReason.place);
      expect(weekChangeSummary(diff), '大学英语 换到 教二210');
    });

    test('同课一周两段、少一段 → 少一次，不判结课', () {
      final courses = [
        _course(title: '体育', weeks: [1, 2], day: 0),
        _course(title: '体育', weeks: [1], day: 3, start: 6),
      ];
      final diff = _diff(courses);

      expect(diff.removed, isEmpty);
      expect(diff.adjusted.single.reason, CourseWeekAdjustReason.count);
      expect(weekChangeSummary(diff), '体育 下周少一次（原 周四 7-8 节）');
    });

    test('换老师（严格键变了、课名没变）→ 不误报结课与新开', () {
      final courses = [
        _course(title: '大学物理', teacher: '陈老师', weeks: [1]),
        _course(title: '大学物理', teacher: '李老师', weeks: [2]),
      ];
      final diff = _diff(courses);

      // 教师变更本身不播报（它不会让人走错教室），但也绝不能拆成
      // 「结课 + 新开」两条互相矛盾的消息。
      expect(diff.added, isEmpty);
      expect(diff.removed, isEmpty);
      expect(diff.adjusted, isEmpty);
    });

    test('换老师且时间也变了 → 归到调整，课名保持一门', () {
      final courses = [
        _course(title: '大学物理', teacher: '陈老师', weeks: [1], day: 0),
        _course(title: '大学物理', teacher: '李老师', weeks: [2], day: 2),
      ];
      final diff = _diff(courses);

      expect(diff.added, isEmpty);
      expect(diff.removed, isEmpty);
      expect(diff.adjusted.single.reason, CourseWeekAdjustReason.time);
      expect(weekChangeSummary(diff), '大学物理 改到 周三 1-2 节');
    });

    test('同名不同老师的第二门课出现 → 各自新增/结课，不张冠李戴', () {
      final courses = [
        _course(title: '体育', teacher: '王老师', weeks: [1, 2]),
        _course(title: '体育', teacher: '李老师', weeks: [1, 2]),
        _course(title: '体育', teacher: '赵老师', weeks: [2]),
      ];
      final diff = _diff(courses);

      expect(diff.added.map((item) => item.teacher), ['赵老师']);
      expect(diff.adjusted, isEmpty);
    });

    test('同名但课程号不同的两门课不会按课名配对', () {
      final courses = [
        _course(title: '武器装备概论', teacher: '陈老师', code: '01095101', weeks: [1]),
        _course(title: '武器装备概论', teacher: '李老师', code: 'HX000019', weeks: [2]),
      ];
      final diff = _diff(courses);

      expect(diff.added.single.courseCode, 'HX000019');
      expect(diff.removed.single.courseCode, '01095101');
      expect(diff.adjusted, isEmpty);
    });

    test('分班后缀变化不改变身份', () {
      final courses = [
        _course(title: '体育B', group: 'B', weeks: [1]),
        _course(title: '体育', group: '', weeks: [2]),
      ];
      final diff = _diff(courses);

      // 课名归一化后都是「体育」，属于同一门课 → 只有时间差（这里形态相同）
      expect(diff.added, isEmpty);
      expect(diff.removed, isEmpty);
    });
  });

  group('判定：参与范围', () {
    test('考试块不是课，不参与对比', () {
      final courses = [
        _course(title: '高等数学', weeks: [1, 2]),
        _course(
          title: '高等数学 期末考试',
          weeks: [2],
          source: CourseDataSource.exam,
        ),
      ];
      final diff = _diff(courses);

      expect(diff.added, isEmpty);
      expect(diff.removed, isEmpty);
    });

    test('自定义课程被删掉不算结课', () {
      final courses = [
        _course(
          title: '自习',
          weeks: [1],
          source: CourseDataSource.custom,
        ),
        _course(title: '高等数学', weeks: [1, 2]),
      ];
      final diff = _diff(courses);

      expect(diff.removed, isEmpty);
    });

    test('周次待确认的课视作每周都有，零变化', () {
      final courses = [
        _course(title: '待确认课程', weeks: const [], unconfirmed: true),
      ];
      final diff = _diff(courses);

      expect(diff.reliability, CourseWeekReliability.ok);
      expect(diff.hasChanges, isFalse);
    });

    test('本地调整造成的差异会标记来源', () {
      final course = _course(title: '数据库', weeks: [1, 2]);
      final adjustment = CourseAdjustment(
        id: 'a1',
        courseKey: courseKeyOf(course),
        dayIndex: 0,
        weeks: {2},
        startSection: 4,
        updatedAt: DateTime(2026, 11, 18),
      );
      final resolver = CourseAdjustmentResolver.fromMap({
        courseKeyOf(course): [adjustment],
      });
      final diff = _diff([course], resolver: resolver);

      final change = diff.adjusted.single;
      expect(change.fromLocalAdjustment, isTrue);
      expect(weekChangeSummary(diff), '数据库 改到 周一 5-6 节（本地调整）');
    });
  });

  group('可信度闸门', () {
    test('目标周没课但上一周有课 → 只说「下周没有排课」，绝不推「全部结课」', () {
      final courses = [_course(title: '高等数学', weeks: [1])];
      final diff = _diff(courses, target: 2, baseline: 1);

      expect(diff.reliability, CourseWeekReliability.targetEmpty);
      expect(diff.hasChanges, isFalse);
      // 不发通知：这条只是陈述事实，没有需要立刻行动的内容。
      expect(weekChangeSummary(diff), '');
      expect(weekChangeCardHeadline(diff), '下周没有排课');
      expect(weekChangeStatusText(diff), '第 2 周整周没有课程');
    });

    test('目标周与上一周都没课 → 没有可对比的内容', () {
      final courses = [_course(title: '高等数学', weeks: [1])];
      final diff = _diff(courses, target: 3, baseline: 2);

      expect(diff.reliability, CourseWeekReliability.baselineEmpty);
      expect(weekChangeSummary(diff), '');
    });

    test('第 1 周没有基准周', () {
      final courses = [_course(title: '高等数学', weeks: [1])];
      final diff = _diff(courses, target: 1, baseline: 0);

      expect(diff.reliability, CourseWeekReliability.baselineEmpty);
      expect(weekChangeSummary(diff), '');
      expect(weekChangeCardHeadline(diff), '还没有可对比的上一周');
    });

    test('越过学期末', () {
      final courses = [_course(title: '高等数学', weeks: [24, 25])];
      final diff = _diff(courses, target: 26, baseline: 25);

      expect(diff.reliability, CourseWeekReliability.afterSemester);
      expect(weekChangeCardHeadline(diff), '已到学期末');
    });

    test('开学前', () {
      final diff = _diff([_course(title: '高等数学')], target: 0, baseline: -1);

      expect(diff.reliability, CourseWeekReliability.beforeSemester);
      expect(weekChangeCardHeadline(diff), '开学后开始提醒');
    });
  });

  group('文案', () {
    test('多条新增：3 条内全列，超过用「等 N 门」', () {
      final courses = [
        for (var index = 0; index < 4; index++)
          _course(title: '课程$index', weeks: [2]),
        _course(title: '公共课', weeks: [1, 2]),
      ];
      final diff = _diff(courses);

      expect(diff.addedCount, 4);
      expect(weekChangeSummary(diff), '新开课 课程0 等 4 门');
    });

    test('多条结课：3 条内全列，超过用「等 N 门已结课」', () {
      final courses = [
        for (var index = 0; index < 4; index++)
          _course(title: '课程$index', weeks: [1]),
        _course(title: '公共课', weeks: [1, 2]),
      ];
      final diff = _diff(courses);

      expect(weekChangeSummary(diff), '课程0 等 4 门已结课');
    });

    test('三类混合用计数式摘要，顺序固定（新增→结课→调整）', () {
      final courses = [
        _course(title: '新增课', weeks: [2]),
        _course(title: '结课课', weeks: [1]),
        _course(title: '调整课', weeks: [1], day: 0),
        _course(title: '调整课', weeks: [2], day: 2),
      ];
      final diff = _diff(courses);

      expect(weekChangeSummary(diff), '下周课表：新增 1 门、结课 1 门、调整 1 门');
      expect(weekChangeCardHeadline(diff), '下周课表有变化');
    });

    test('无变化不发通知，卡片说明一切正常', () {
      final courses = [_course(title: '高等数学', weeks: [1, 2])];
      final diff = _diff(courses);

      expect(weekChangeSummary(diff), '');
      expect(weekChangeCardHeadline(diff), '下周与本周一致');
      expect(weekChangeCardSections(diff), isEmpty);
      expect(weekChangeStatusText(diff), '第 1 → 2 周：暂无变化');
    });

    test('卡片每节最多 3 条，其余用 hiddenCount 收敛', () {
      final courses = [
        for (var index = 0; index < 5; index++)
          _course(title: '课程$index', weeks: [2]),
        _course(title: '公共课', weeks: [1, 2]),
      ];
      final sections = weekChangeCardSections(_diff(courses));

      expect(sections.single.title, '新开课');
      expect(sections.single.items.length, weekChangeCardMaxItems);
      expect(sections.single.hiddenCount, 2);
    });

    test('卡片明细带时间、地点与教师', () {
      final courses = [
        _course(title: '大学物理', weeks: [2], day: 2, start: 6, location: '教二210'),
        _course(title: '公共课', weeks: [1, 2]),
      ];
      final line = weekChangeCardSections(_diff(courses)).single.items.single;

      expect(line.title, '新开课 大学物理');
      expect(line.detail, '周三 7-8 节 · 教二210 · 刘老师');
    });

    test('指纹只由变化项决定，顺序无关', () {
      final courses = [
        _course(title: 'A', weeks: [2]),
        _course(title: 'B', weeks: [2]),
        _course(title: '公共课', weeks: [1, 2]),
      ];
      final first = _diff(courses).fingerprintItems;
      final second = _diff(courses.reversed.toList()).fingerprintItems;

      expect(first, second);
      expect(first.length, 2);
    });
  });
}
