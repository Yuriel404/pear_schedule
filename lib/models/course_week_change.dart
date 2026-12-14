import 'course_block_data.dart';

/// 一次「下一周 vs 基准周」对比的结果模型。
///
/// 这里只有数据，不含任何文案与 IO：判定与措辞分开，才能各自单测，
/// 也才能让设置页预览、系统通知、课表卡片三处说同一件事（见
/// `course_week_change_copy.dart`）。

/// 对比基准周的口径。
enum CourseWeekBaseline {
  /// 与刚上完的那一周比（目标周 - 1）。
  current,

  /// 跳过本周，与上上周比（目标周 - 2）。
  previous;

  static CourseWeekBaseline fromStorage(String? raw) => raw == 'previous'
      ? CourseWeekBaseline.previous
      : CourseWeekBaseline.current;

  String get storageValue => name;

  /// 基准周相对目标周的偏移（周数）。
  int get offset => this == CourseWeekBaseline.previous ? 2 : 1;
}

/// 变化的类型。
enum CourseWeekChangeKind { added, removed, adjusted }

/// 已存在课程「有变化」时，变化落在哪一维。
enum CourseWeekAdjustReason {
  /// 周几 / 节次变了。
  time,

  /// 教室变了。
  place,

  /// 时间与地点都变了。
  timeAndPlace,

  /// 上课次数变了（多一次 / 少一次）。
  count,
}

/// 数据可信度。非 [ok] 时**不允许**产出任何播报。
///
/// 误报「已结课」是这个功能唯一的致命伤：用户白跑一趟空教室，就再也不会
/// 相信这些提醒。所以先判可信、再判差异。
enum CourseWeekReliability {
  ok,

  /// 没有学期开始日期，算不出周次。
  noSemester,

  /// 目标周还在开学之前。
  beforeSemester,

  /// 目标周已越过学期末。
  afterSemester,

  /// 目标周整周没有课，而上一周有课——「下周没有排课」。
  ///
  /// 课表是一次性拉回来的，这一周没有课就是没有课；不做「是不是没同步」的猜测。
  targetEmpty,

  /// 目标周与上一周都没有课，没有可对比的内容（第 1 周最常见）。
  baselineEmpty,
}

/// 一门课在某一周的一次上课形态。
class CourseWeekOccurrence {
  const CourseWeekOccurrence({
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.location,
  });

  /// 0 = 周一，与 [CourseBlockData.dayIndex] 同义。
  final int dayIndex;

  /// 0 基起始小节。
  final int startSection;
  final int sectionCount;
  final String location;

  /// 1 基结束小节，仅用于展示。
  int get endSection => startSection + sectionCount;

  String get key => '$dayIndex|$startSection|$sectionCount|$location';

  @override
  bool operator ==(Object other) =>
      other is CourseWeekOccurrence && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// 一条变化。
class CourseWeekChange {
  const CourseWeekChange({
    required this.kind,
    required this.courseKey,
    required this.title,
    required this.teacher,
    this.courseCode = '',
    this.target = const [],
    this.baseline = const [],
    this.reason,
    this.fromLocalAdjustment = false,
  });

  final CourseWeekChangeKind kind;

  /// 判定配对时用的身份键（严格键或退化键），只用于去重与调试。
  final String courseKey;
  final String title;
  final String teacher;
  final String courseCode;

  /// 目标周的形态（[CourseWeekChangeKind.removed] 时为空）。
  final List<CourseWeekOccurrence> target;

  /// 基准周的形态（[CourseWeekChangeKind.added] 时为空）。
  final List<CourseWeekOccurrence> baseline;

  /// 仅 [CourseWeekChangeKind.adjusted] 有值。
  final CourseWeekAdjustReason? reason;

  /// 这条差异完全由用户自己的本地调整造成（不是教务改了课表）。
  final bool fromLocalAdjustment;

  /// 目标周相对基准周多出来的形态，用于「多一次」文案与明细。
  List<CourseWeekOccurrence> get gained {
    final base = baseline.map((item) => item.key).toSet();
    return [
      for (final item in target)
        if (!base.contains(item.key)) item,
    ];
  }

  /// 基准周有、目标周没有的形态。
  List<CourseWeekOccurrence> get lost {
    final now = target.map((item) => item.key).toSet();
    return [
      for (final item in baseline)
        if (!now.contains(item.key)) item,
    ];
  }
}

/// 一次对比的完整结果。
class CourseWeekDiff {
  const CourseWeekDiff({
    required this.targetWeek,
    required this.baselineWeek,
    required this.baseline,
    required this.reliability,
    this.added = const [],
    this.removed = const [],
    this.adjusted = const [],
  });

  final int targetWeek;
  final int baselineWeek;
  final CourseWeekBaseline baseline;
  final CourseWeekReliability reliability;

  final List<CourseWeekChange> added;
  final List<CourseWeekChange> removed;
  final List<CourseWeekChange> adjusted;

  bool get isReliable => reliability == CourseWeekReliability.ok;
  bool get hasChanges =>
      added.isNotEmpty || removed.isNotEmpty || adjusted.isNotEmpty;
  bool get isEmpty => !hasChanges;

  int get addedCount => added.length;
  int get removedCount => removed.length;
  int get adjustedCount => adjusted.length;

  /// 变化项的稳定指纹：用于「同一次变化只播报一次」。
  ///
  /// 不 hash，直接留可读原文——几百字节，能直接看懂、能回滚，不值得为它
  /// 引入依赖。
  List<String> get fingerprintItems {
    final items = <String>[
      for (final change in added) 'added|${change.courseKey}',
      for (final change in removed) 'removed|${change.courseKey}',
      for (final change in adjusted)
        'adjusted|${change.courseKey}|${change.reason?.name ?? ''}'
            '|${change.target.map((item) => item.key).join(',')}',
    ];
    items.sort();
    return items;
  }
}

/// 变化项的构造入口，供判定服务使用（对外只需要读）。
CourseWeekChange buildWeekChange({
  required CourseWeekChangeKind kind,
  required CourseBlockData sample,
  required String courseKey,
  List<CourseWeekOccurrence> target = const [],
  List<CourseWeekOccurrence> baseline = const [],
  CourseWeekAdjustReason? reason,
  bool fromLocalAdjustment = false,
}) {
  return CourseWeekChange(
    kind: kind,
    courseKey: courseKey,
    title: sample.title,
    teacher: sample.teacher,
    courseCode: sample.courseCode,
    target: List.unmodifiable(target),
    baseline: List.unmodifiable(baseline),
    reason: reason,
    fromLocalAdjustment: fromLocalAdjustment,
  );
}
