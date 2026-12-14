/// 周次变化提醒**用户可见文案的唯一来源**。
///
/// 系统通知、课表卡片、设置页的状态行说的是同一件事，措辞必须从一处出：
/// 三处各写一套，迟早会出现「通知说新增 2 门、卡片说新增 1 门」这种事。
///
/// 分三层：
/// - L1 标题：恒定，便于在通知栏里连续识别；
/// - L2 摘要：手机通知正文，折叠后只剩这一行，必须自带结论；
/// - L3 清单：卡片与详情页，完整句子 + 时间地点。
library;

import '../data/schedule_data.dart';
import '../models/course_week_change.dart';

// ---------------------------------------------------------------------------
// L1 标题
// ---------------------------------------------------------------------------

/// 通知标题。前缀与考试 / 成绩通知保持一致（`梨课程-`）。
String weekChangeNotificationTitle() => '梨课程-下周课表变化';

/// 卡片标题：说清这一周有哪几类变化，不重复「下周课表变化」这种废话。
String weekChangeCardHeadline(CourseWeekDiff diff) {
  if (!diff.isReliable) return weekChangeCardEmptyHeadline(diff);
  if (diff.isEmpty) return '下周与本周一致';

  final kinds = [
    diff.addedCount > 0,
    diff.removedCount > 0,
    diff.adjustedCount > 0,
  ].where((item) => item).length;

  if (kinds > 1) return '下周课表有变化';
  if (diff.addedCount > 0) return '下周有新开课';
  if (diff.removedCount > 0) return '下周有课结束';
  return '下周有课调整';
}

/// 数据不可信时的卡片标题：只说明「为什么没有结论」，不做任何判定。
String weekChangeCardEmptyHeadline(CourseWeekDiff diff) {
  switch (diff.reliability) {
    case CourseWeekReliability.noSemester:
      return '还没设置开学日期';
    case CourseWeekReliability.beforeSemester:
      return '开学后开始提醒';
    case CourseWeekReliability.afterSemester:
      return '已到学期末';
    case CourseWeekReliability.targetEmpty:
      return '下周没有排课';
    case CourseWeekReliability.baselineEmpty:
      return '还没有可对比的上一周';
    case CourseWeekReliability.ok:
      return '下周与本周一致';
  }
}

// ---------------------------------------------------------------------------
// L2 摘要（通知正文）
// ---------------------------------------------------------------------------

/// 通知正文。不可信或没有变化时返回空串——**空串即不发通知**。
String weekChangeSummary(CourseWeekDiff diff) {
  if (!diff.isReliable || diff.isEmpty) return '';

  final added = diff.addedCount;
  final removed = diff.removedCount;
  final adjusted = diff.adjustedCount;

  // 有调整参与时，三类都列出来会超过两行、折叠后只剩半句；
  // 改用计数式摘要，规模一眼可见，明细点进卡片看。
  if (adjusted > 0) {
    if (added == 0 && removed == 0) {
      if (adjusted == 1) return weekChangeSentence(diff.adjusted.single);
      return '${diff.adjusted.first.title} 等 $adjusted 门课有调整';
    }
    return '下周课表：${_countParts(added: added, removed: removed, adjusted: adjusted)}';
  }

  if (added > 0 && removed == 0) {
    if (added == 1) return weekChangeSentence(diff.added.single);
    if (added <= 3) {
      return '新开课 ${_titles(diff.added)}';
    }
    return '新开课 ${diff.added.first.title} 等 $added 门';
  }

  if (removed > 0 && added == 0) {
    if (removed == 1) return weekChangeSentence(diff.removed.single);
    if (removed <= 3) {
      return '${_titles(diff.removed)} 已结课';
    }
    return '${diff.removed.first.title} 等 $removed 门已结课';
  }

  // 同时有新增和结课：发一条、说一件事，不让两条通知互相覆盖。
  if (added == 1 && removed == 1) {
    return '新开课 ${diff.added.single.title}；'
        '${diff.removed.single.title} 已结课';
  }
  return '下周课表：${_countParts(added: added, removed: removed)}';
}

String _countParts({int added = 0, int removed = 0, int adjusted = 0}) {
  final parts = <String>[
    if (added > 0) '新增 $added 门',
    if (removed > 0) '结课 $removed 门',
    if (adjusted > 0) '调整 $adjusted 门',
  ];
  // keep 参数顺序：新增 → 结课 → 调整
  return parts.isEmpty ? '暂无变化' : parts.join('、');
}

String _titles(List<CourseWeekChange> changes) =>
    changes.map((change) => change.title).join('、');

// ---------------------------------------------------------------------------
// 单句（也用于卡片明细）
// ---------------------------------------------------------------------------

/// 一条变化的一句话。
String weekChangeSentence(CourseWeekChange change) {
  final suffix = change.fromLocalAdjustment ? '（本地调整）' : '';
  switch (change.kind) {
    case CourseWeekChangeKind.added:
      return '新开课 ${change.title}$suffix';
    case CourseWeekChangeKind.removed:
      return '${change.title} 已结课$suffix';
    case CourseWeekChangeKind.adjusted:
      return '${_adjustSentenceBody(change)}$suffix';
  }
}

String _adjustSentenceBody(CourseWeekChange change) {
  switch (change.reason) {
    case CourseWeekAdjustReason.time:
      final pair = _firstChangedPair(change);
      final slot = pair == null ? '' : occurrenceSlotLabel(pair.$1);
      return slot.isEmpty
          ? '${change.title} 上课时间有调整'
          : '${change.title} 改到 $slot';
    case CourseWeekAdjustReason.place:
      final pair = _firstPlacePair(change);
      final place = pair == null ? '' : pair.$1.location;
      return place.isEmpty
          ? '${change.title} 教室有调整'
          : '${change.title} 换到 $place';
    case CourseWeekAdjustReason.timeAndPlace:
      final slotPair = _firstChangedPair(change);
      final slot = slotPair == null ? '' : occurrenceSlotLabel(slotPair.$1);
      final place = _firstPlacePair(change)?.$1.location ?? '';
      final body = [slot, place].where((item) => item.isNotEmpty).join(' · ');
      return body.isEmpty
          ? '${change.title} 上课时间有调整'
          : '${change.title} 改到 $body';
    case CourseWeekAdjustReason.count:
      final gained = change.gained;
      final lost = change.lost;
      if (gained.isNotEmpty && lost.isEmpty) {
        return '${change.title} 下周多一次（${occurrenceSlotLabel(gained.first)}）';
      }
      if (lost.isNotEmpty && gained.isEmpty) {
        return '${change.title} 下周少一次（原 ${occurrenceSlotLabel(lost.first)}）';
      }
      return '${change.title} 上课时间有调整';
    case null:
      return '${change.title} 有调整';
  }
}

/// 第一对「时间不同」的形态：[目标, 基准]。
(CourseWeekOccurrence, CourseWeekOccurrence)? _firstChangedPair(
  CourseWeekChange change,
) {
  final target = change.target;
  final baseline = change.baseline;
  final length = target.length < baseline.length
      ? target.length
      : baseline.length;
  for (var index = 0; index < length; index++) {
    final left = target[index];
    final right = baseline[index];
    if (left.dayIndex != right.dayIndex ||
        left.startSection != right.startSection ||
        left.sectionCount != right.sectionCount) {
      return (left, right);
    }
  }
  return null;
}

/// 第一对「地点不同」的形态：[目标, 基准]。
(CourseWeekOccurrence, CourseWeekOccurrence)? _firstPlacePair(
  CourseWeekChange change,
) {
  final target = change.target;
  final baseline = change.baseline;
  final length = target.length < baseline.length
      ? target.length
      : baseline.length;
  for (var index = 0; index < length; index++) {
    if (target[index].location != baseline[index].location) {
      return (target[index], baseline[index]);
    }
  }
  return null;
}

/// `周一 1-2 节`（1 基，与课表一致）。地点为空时也能安全使用。
String occurrenceSlotLabel(CourseWeekOccurrence occurrence) {
  final day =
      occurrence.dayIndex >= 0 && occurrence.dayIndex < scheduleDays.length
      ? scheduleDays[occurrence.dayIndex]
      : '';
  final start = occurrence.startSection + 1;
  final end = occurrence.startSection + occurrence.sectionCount;
  final slot = start == end ? '第 $start 节' : '$start-$end 节';
  return day.isEmpty ? slot : '$day $slot';
}

// ---------------------------------------------------------------------------
// L3 卡片清单
// ---------------------------------------------------------------------------

/// 卡片里的一节（新增 / 已结课 / 有调整）。
class WeekChangeSection {
  const WeekChangeSection({
    required this.title,
    required this.items,
    required this.total,
  });

  final String title;
  final List<WeekChangeLine> items;

  /// 该类变化的总数；大于 [items] 长度时卡片显示「还有 N 项」。
  final int total;

  int get hiddenCount => total - items.length;
  bool get isEmpty => total == 0;
}

/// 卡片里的一行：标题是句子，明细是时间地点。
class WeekChangeLine {
  const WeekChangeLine({required this.title, required this.detail});

  final String title;
  final String detail;
}

/// 卡片最多展示的条数（每节各算）。超出用「还有 N 项」收敛，
/// **不截断课程名**——「毛泽东思想和中国特色社会主义理论体系概…」
/// 这种残句比不写更让人困惑。
const int weekChangeCardMaxItems = 3;

List<WeekChangeSection> weekChangeCardSections(CourseWeekDiff diff) {
  if (!diff.isReliable || diff.isEmpty) return const [];

  WeekChangeSection section(
    String title,
    List<CourseWeekChange> changes,
    String Function(CourseWeekChange) detail,
  ) {
    return WeekChangeSection(
      title: title,
      total: changes.length,
      items: [
        for (final change in changes.take(weekChangeCardMaxItems))
          WeekChangeLine(
            title: weekChangeSentence(change),
            detail: detail(change),
          ),
      ],
    );
  }

  // 顺序固定：新增 → 结课 → 调整。读起来就是「多了什么、少了什么、改了什么」。
  return [
    section('新开课', diff.added, _addedDetail),
    section('已结课', diff.removed, _removedDetail),
    section('有调整', diff.adjusted, _adjustedDetail),
  ].where((item) => !item.isEmpty).toList(growable: false);
}

String _addedDetail(CourseWeekChange change) {
  final parts = <String>[
    for (final item in change.target) occurrenceSlotLabel(item),
    for (final item in change.target)
      if (item.location.isNotEmpty) item.location,
    if (change.teacher.isNotEmpty) change.teacher,
  ];
  // 同一门课多段时，教室/教师只留一份，避免「教三201 · 教三201」。
  final deduped = <String>[];
  for (final part in parts) {
    if (!deduped.contains(part)) deduped.add(part);
  }
  return deduped.join(' · ');
}

String _removedDetail(CourseWeekChange change) {
  final parts = <String>[
    for (final item in change.baseline) '原 ${occurrenceSlotLabel(item)}',
    for (final item in change.baseline)
      if (item.location.isNotEmpty) item.location,
  ];
  final deduped = <String>[];
  for (final part in parts) {
    if (!deduped.contains(part)) deduped.add(part);
  }
  return deduped.join(' · ');
}

String _adjustedDetail(CourseWeekChange change) {
  switch (change.reason) {
    case CourseWeekAdjustReason.time:
      final pair = _firstChangedPair(change);
      if (pair == null) return '';
      return '${occurrenceSlotLabel(pair.$2)} → ${occurrenceSlotLabel(pair.$1)}';
    case CourseWeekAdjustReason.place:
      final pair = _firstPlacePair(change);
      if (pair == null) return '';
      return '${pair.$2.location} → ${pair.$1.location}';
    case CourseWeekAdjustReason.timeAndPlace:
      final slotPair = _firstChangedPair(change);
      final placePair = _firstPlacePair(change);
      final parts = <String>[
        if (slotPair != null)
          '${occurrenceSlotLabel(slotPair.$2)} → ${occurrenceSlotLabel(slotPair.$1)}',
        if (placePair != null)
          '${placePair.$2.location} → ${placePair.$1.location}',
      ];
      return parts.join('；');
    case CourseWeekAdjustReason.count:
      final gained = change.gained;
      final lost = change.lost;
      final parts = <String>[
        for (final item in gained) '多 ${occurrenceSlotLabel(item)}',
        for (final item in lost) '少 ${occurrenceSlotLabel(item)}',
      ];
      return parts.join('；');
    case null:
      return '';
  }
}

// ---------------------------------------------------------------------------
// 设置页状态行
// ---------------------------------------------------------------------------

/// 设置页里那行「现在是什么情况」，也是开发时排查误报的第一现场。
String weekChangeStatusText(CourseWeekDiff diff) {
  switch (diff.reliability) {
    case CourseWeekReliability.noSemester:
      return '还没设置开学日期，设置后才能计算周次';
    case CourseWeekReliability.beforeSemester:
      return '还没开学，开学后开始提醒';
    case CourseWeekReliability.afterSemester:
      return '已到学期末，暂不提醒';
    case CourseWeekReliability.targetEmpty:
      return '第 ${diff.targetWeek} 周整周没有课程';
    case CourseWeekReliability.baselineEmpty:
      return '第 ${diff.targetWeek} 周没有可对比的上一周';
    case CourseWeekReliability.ok:
      break;
  }
  final range = '第 ${diff.baselineWeek} → ${diff.targetWeek} 周';
  if (diff.isEmpty) return '$range：暂无变化';
  return '$range：${_countParts(added: diff.addedCount, removed: diff.removedCount, adjusted: diff.adjustedCount)}';
}
