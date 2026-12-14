import 'course_adjustment.dart';
import 'course_block_data.dart';

/// 本地调整的命中与套用规则。
///
/// 这套规则以前只存在于 `ScheduleViewModel._effective` 里。周次变化提醒要
/// 在「用户实际看到的课表」上做对比，就必须复用同一份规则——两份实现早晚会
/// 长歪，最后表现为「课表显示的是新时间，提醒说的是教务原时间」。
///
/// 因此把命中逻辑抽到这里，ViewModel 与 diff 服务都只调它。
class CourseAdjustmentResolver {
  const CourseAdjustmentResolver(this._lookup);

  /// 从「课程键 → 调整列表」的存档构造（与 `ScheduleRepository.adjustmentsFor`
  /// 的底层结构一致）。
  factory CourseAdjustmentResolver.fromMap(
    Map<String, List<CourseAdjustment>> adjustments,
  ) {
    return CourseAdjustmentResolver(
      (course) =>
          adjustments[courseKeyOf(course)] ?? const <CourseAdjustment>[],
    );
  }

  /// 不做任何调整：用于「教务原貌」对比与测试。
  static const CourseAdjustmentResolver none = CourseAdjustmentResolver(
    _noAdjustments,
  );

  final List<CourseAdjustment> Function(CourseBlockData course) _lookup;

  static List<CourseAdjustment> _noAdjustments(CourseBlockData course) =>
      const <CourseAdjustment>[];

  /// 命中规则：星期一致且周次匹配；指定周次的调整优先于全学期调整，
  /// 多条命中时取最近编辑的一条。
  CourseAdjustment? match(CourseBlockData course, int? week) {
    final candidates =
        _lookup(course)
            .where((item) => item.dayIndex == course.dayIndex)
            .where(
              (item) =>
                  week == null ? item.isPermanent : item.appliesToWeek(week),
            )
            .toList()
          ..sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
    if (candidates.isEmpty) return null;
    final specific = candidates.where((item) => !item.isPermanent).toList();
    return specific.isEmpty ? candidates.first : specific.first;
  }

  /// 套用调整后的课程形态。
  ///
  /// 只对教务返回的课程生效：考试块与自定义课程不参与调整。
  CourseBlockData effective(CourseBlockData course, int? week) {
    if (course.source != CourseDataSource.remote) return course;
    final adjustment = match(course, week);
    if (adjustment == null) return course;
    final startSection = adjustment.startSection ?? course.startSection;
    final sectionCount = adjustment.sectionCount ?? course.sectionCount;
    // 调课只改节次，钟点锚点没法跟着换算：留着它会让卡片停在原来的时刻，
    // 调课看起来没生效。改了节次就丢掉锚点，回到按节次摆放。
    final moved =
        startSection != course.startSection ||
        sectionCount != course.sectionCount;
    return course.copyWith(
      startSection: startSection,
      sectionCount: sectionCount,
      clearClockAnchor: moved,
      location: adjustment.changesLocation
          ? adjustment.location!.trim()
          : course.location,
    );
  }
}
