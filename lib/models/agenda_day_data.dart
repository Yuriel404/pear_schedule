import 'agenda_entry.dart';
import 'course_block_data.dart';

/// 某一天渲染所需的数据包。
///
/// 三日 / 周 / 月视图和日视图都从这里取数，视图组件不再直接依赖仓库或
/// 课表 ViewModel，测试时可以注入固定数据。
class AgendaDayData {
  const AgendaDayData({
    required this.date,
    this.timedEntries = const [],
    this.allDayEntries = const [],
    this.previousNightEntries = const [],
    this.courses = const [],
  });

  final DateTime date;

  /// 当天带时刻的日程与待办（不含已完成的待办由视图按需过滤）。
  final List<AgendaEntry> timedEntries;

  /// 全天日程、没有时刻的待办和没有钟点锚点的网课由视图另行处理。
  final List<AgendaEntry> allDayEntries;

  /// 前一天跨零点延续到当天的日程。
  final List<AgendaEntry> previousNightEntries;

  /// 当天实际要上的课。
  final List<CourseBlockData> courses;
}

typedef AgendaDayLoader = AgendaDayData Function(DateTime date);

/// 拖拽改期 / 调时 / 改时长后的回调。
///
/// [startMinute] 与 [endMinute] 都是相对 [date] 当天的分钟数；跨零点日程的
/// 结束时刻允许超过 1440。
typedef AgendaEntryRescheduleCallback =
    void Function(
      AgendaEntry entry,
      DateTime date,
      int startMinute,
      int endMinute,
    );
