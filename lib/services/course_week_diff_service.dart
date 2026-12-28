import '../models/course_adjustment.dart';
import '../models/course_adjustment_resolver.dart';
import '../models/course_block_data.dart';
import '../models/course_week_change.dart';
import '../models/semester_score_merge.dart' show normalizeScoreCourseCode;

/// 某个教学周内「哪些课、什么形态」的聚合结果，供对比与展示使用。
class WeekCourseEntry {
  const WeekCourseEntry({
    required this.course,
    required this.strictKey,
    required this.looseName,
    required this.occurrences,
  });

  final CourseBlockData course;

  /// `courseKeyOf(course)`：教务课程号优先，否则「课名|教师」。
  final String strictKey;

  /// 仅课名的归一化键，用于「换了老师 / 多出分班后缀」时的二次配对。
  final String looseName;

  final List<CourseWeekOccurrence> occurrences;
}

/// 周次对比的纯函数实现。
///
/// 刻意不碰时钟、不碰存储、不发通知：周次由调用方传入，课程由调用方给齐。
/// 这样判定矩阵可以在单测里穷举，也不必为了测一个边界去造平台插件。
class CourseWeekDiffService {
  const CourseWeekDiffService({this.maxWeek = defaultMaxWeek});

  /// 与课表页一致的最大教学周。
  static const int defaultMaxWeek = 25;

  final int maxWeek;

  /// 把某一周的课程展开成 `身份键 → 上课形态集合`。
  ///
  /// 规则：
  /// - 考试块不是课，排除；
  /// - `weeksUnconfirmed` 的课按「每周都有」处理（与课表页一致），
  ///   因此天然不会产生新增 / 结课；
  /// - 同一门课一周上多次时合并成多个 occurrence，不拆成多门课。
  Map<String, WeekCourseEntry> buildWeek(
    List<CourseBlockData> courses,
    int week, {
    CourseAdjustmentResolver resolver = CourseAdjustmentResolver.none,
  }) {
    final result = <String, WeekCourseEntry>{};
    final occurrences = <String, Map<String, CourseWeekOccurrence>>{};

    for (final course in courses) {
      if (course.source == CourseDataSource.exam) continue;
      if (!_activeInWeek(course, week)) continue;

      final effective = resolver.effective(course, week);
      final strictKey = courseKeyOf(effective);
      final occurrence = CourseWeekOccurrence(
        dayIndex: effective.dayIndex,
        startSection: effective.startSection,
        sectionCount: effective.sectionCount,
        location: effective.location.trim(),
      );

      final bucket = occurrences.putIfAbsent(strictKey, () => {});
      bucket[occurrence.key] = occurrence;
      result[strictKey] ??= WeekCourseEntry(
        course: effective,
        strictKey: strictKey,
        looseName: looseCourseName(effective),
        occurrences: const [],
      );
    }

    return {
      for (final entry in result.entries)
        entry.key: WeekCourseEntry(
          course: entry.value.course,
          strictKey: entry.value.strictKey,
          looseName: entry.value.looseName,
          occurrences: _sorted(occurrences[entry.key]!.values),
        ),
    };
  }

  /// 计算一次对比。
  CourseWeekDiff compute({
    required List<CourseBlockData> courses,
    required int targetWeek,
    required int baselineWeek,
    required CourseWeekBaseline baseline,
    CourseAdjustmentResolver resolver = CourseAdjustmentResolver.none,
  }) {
    CourseWeekDiff failed(CourseWeekReliability reliability) => CourseWeekDiff(
      targetWeek: targetWeek,
      baselineWeek: baselineWeek,
      baseline: baseline,
      reliability: reliability,
    );

    if (targetWeek < 1) {
      return failed(CourseWeekReliability.beforeSemester);
    }
    if (baselineWeek < 1) {
      // 第 1 周没有可比的上一周：判不出新增，也就没有必要去猜。
      return failed(CourseWeekReliability.baselineEmpty);
    }
    if (targetWeek > maxWeek) {
      return failed(CourseWeekReliability.afterSemester);
    }

    final targetMap = buildWeek(courses, targetWeek, resolver: resolver);
    if (targetMap.isEmpty) {
      // 目标周整周没课。课表是一次性拉回来的，不存在「只同步到第 N 周」——
      // 这一周没有课就是没有课。但仍要看上一周：上一周有课、这一周没有，
      // 才值得说一句「下周没有排课」；两周都空说明本来就没课，没什么可讲。
      final previousMap = buildWeek(
        courses,
        targetWeek - 1,
        resolver: resolver,
      );
      if (previousMap.isEmpty) {
        return failed(CourseWeekReliability.baselineEmpty);
      }
      return failed(CourseWeekReliability.targetEmpty);
    }
    final baselineMap = buildWeek(courses, baselineWeek, resolver: resolver);
    if (baselineMap.isEmpty) {
      return failed(CourseWeekReliability.baselineEmpty);
    }

    // 判断「这条差异是不是用户自己改的」时，需要教务原貌的两周形态。
    final rawTarget = buildWeek(courses, targetWeek);
    final rawBaseline = buildWeek(courses, baselineWeek);

    final added = <CourseWeekChange>[];
    final removed = <CourseWeekChange>[];
    final adjusted = <CourseWeekChange>[];

    final pairedTarget = <String>{};
    final pairedBaseline = <String>{};

    void pair(WeekCourseEntry left, WeekCourseEntry right) {
      pairedTarget.add(left.strictKey);
      pairedBaseline.add(right.strictKey);
      if (_sameOccurrences(left.occurrences, right.occurrences)) return;
      adjusted.add(
        buildWeekChange(
          kind: CourseWeekChangeKind.adjusted,
          sample: left.course,
          courseKey: left.strictKey,
          target: left.occurrences,
          baseline: right.occurrences,
          reason: _reasonOf(left.occurrences, right.occurrences),
          fromLocalAdjustment: _equalOrNull(
            rawTarget[left.strictKey]?.occurrences,
            rawBaseline[right.strictKey]?.occurrences,
          ),
        ),
      );
    }

    // 第一轮：严格键（课程号 / 课名+教师）配对。
    for (final entry in targetMap.entries) {
      final counterpart = baselineMap[entry.key];
      if (counterpart != null) pair(entry.value, counterpart);
    }

    // 第二轮：仅课名配对。教务换老师、加分班后缀时严格键会变，不兜这一层
    // 用户会同时收到「XX 已结课」和「新开课 XX」两条互相矛盾的消息。
    final looseTarget = <String, List<WeekCourseEntry>>{};
    for (final entry in targetMap.values) {
      if (pairedTarget.contains(entry.strictKey)) continue;
      looseTarget.putIfAbsent(entry.looseName, () => []).add(entry);
    }
    for (final entry in baselineMap.values) {
      if (pairedBaseline.contains(entry.strictKey)) continue;
      final candidates = looseTarget[entry.looseName];
      if (candidates == null || candidates.length != 1) continue;
      // 同名多门（不同老师）时不配对：宁可各报新增/结课，也不张冠李戴。
      final counterpart = candidates.single;
      if (counterpart.looseName != entry.looseName) continue;
      // 两边都有课程号但不同（例如必修课与通识选修课同名）时不是同一门课，
      // 不能因为换了老师或数据源缺教师就按课名硬配。
      if (_differentKnownCodes(counterpart.course, entry.course)) continue;
      pair(counterpart, entry);
    }

    for (final entry in targetMap.values) {
      if (pairedTarget.contains(entry.strictKey)) continue;
      added.add(
        buildWeekChange(
          kind: CourseWeekChangeKind.added,
          sample: entry.course,
          courseKey: entry.strictKey,
          target: entry.occurrences,
        ),
      );
    }

    for (final entry in baselineMap.values) {
      if (pairedBaseline.contains(entry.strictKey)) continue;
      // 用户删掉自己的自定义课程，不等于「这门课结课了」，不该播报。
      if (entry.course.source == CourseDataSource.custom) continue;
      removed.add(
        buildWeekChange(
          kind: CourseWeekChangeKind.removed,
          sample: entry.course,
          courseKey: entry.strictKey,
          baseline: entry.occurrences,
        ),
      );
    }

    return CourseWeekDiff(
      targetWeek: targetWeek,
      baselineWeek: baselineWeek,
      baseline: baseline,
      reliability: CourseWeekReliability.ok,
      added: _sortedChanges(added),
      removed: _sortedChanges(removed),
      adjusted: _sortedChanges(adjusted),
    );
  }

  /// 两边课程号都非空且不同 → 明确是两门不同的课。
  static bool _differentKnownCodes(
    CourseBlockData left,
    CourseBlockData right,
  ) {
    final leftCode = normalizeScoreCourseCode(left.courseCode);
    final rightCode = normalizeScoreCourseCode(right.courseCode);
    return leftCode.isNotEmpty && rightCode.isNotEmpty && leftCode != rightCode;
  }

  static bool _activeInWeek(CourseBlockData course, int week) {
    if (course.weeksUnconfirmed) return true;
    return course.activeWeeks.contains(week);
  }

  static List<CourseWeekOccurrence> _sorted(
    Iterable<CourseWeekOccurrence> items,
  ) {
    final list = items.toList()
      ..sort((left, right) {
        final byDay = left.dayIndex.compareTo(right.dayIndex);
        if (byDay != 0) return byDay;
        return left.startSection.compareTo(right.startSection);
      });
    return List.unmodifiable(list);
  }

  static bool _sameOccurrences(
    List<CourseWeekOccurrence> left,
    List<CourseWeekOccurrence> right,
  ) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  /// 两个可空形态集合是否相等；任一边缺失都不算「本来就相同」。
  static bool _equalOrNull(
    List<CourseWeekOccurrence>? left,
    List<CourseWeekOccurrence>? right,
  ) {
    if (left == null || right == null) return false;
    return _sameOccurrences(left, right);
  }

  static CourseWeekAdjustReason _reasonOf(
    List<CourseWeekOccurrence> target,
    List<CourseWeekOccurrence> baseline,
  ) {
    if (target.length != baseline.length) return CourseWeekAdjustReason.count;

    var timeChanged = false;
    var placeChanged = false;
    for (var index = 0; index < target.length; index++) {
      final left = target[index];
      final right = baseline[index];
      if (left.dayIndex != right.dayIndex ||
          left.startSection != right.startSection ||
          left.sectionCount != right.sectionCount) {
        timeChanged = true;
      }
      if (left.location != right.location) placeChanged = true;
    }
    if (timeChanged && placeChanged) return CourseWeekAdjustReason.timeAndPlace;
    if (timeChanged) return CourseWeekAdjustReason.time;
    return CourseWeekAdjustReason.place;
  }

  static List<CourseWeekChange> _sortedChanges(List<CourseWeekChange> changes) {
    final list = [...changes]
      ..sort((left, right) {
        final leftSlot = _firstSlot(left);
        final rightSlot = _firstSlot(right);
        final byDay = leftSlot.$1.compareTo(rightSlot.$1);
        if (byDay != 0) return byDay;
        final bySection = leftSlot.$2.compareTo(rightSlot.$2);
        if (bySection != 0) return bySection;
        return left.title.compareTo(right.title);
      });
    return List.unmodifiable(list);
  }

  static (int, int) _firstSlot(CourseWeekChange change) {
    final pool = change.target.isNotEmpty ? change.target : change.baseline;
    if (pool.isEmpty) return (99, 99);
    return (pool.first.dayIndex, pool.first.startSection);
  }
}

/// 仅课名的归一化键：去空白、剥掉分班后缀、忽略大小写。
///
/// 分班名（如 `B`、`橄榄球`）会被拼进 `title`，它每学期都可能变，
/// 不能让它决定「是不是同一门课」。
String looseCourseName(CourseBlockData course) {
  var name = course.title.replaceAll(RegExp(r'\s+'), '');
  final group = course.groupName.replaceAll(RegExp(r'\s+'), '');
  if (group.isNotEmpty && name.endsWith(group) && name.length > group.length) {
    name = name.substring(0, name.length - group.length);
  }
  return name.toLowerCase();
}
