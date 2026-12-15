import 'week_spec.dart';

/// 按课程名查询（`kbcx/kbxx_kc_ifr`）命中的一个上课格子。
///
/// 响应里的 `#kbtable` 每行一门课程，后面跟着「7 天 × **被查询的**节次组」若干
/// 数据列：无筛选 42 列，只查一个大节只有 7 列。列的含义必须从表头读出来，
/// 不能按固定 42 列硬算。
///
/// 命中格子是 `<div class="kbcontent1">`，按 `<br>` 拆段后为
/// 班级[、] / 教师 + 周次（同一段） / 地点（**可能为空**）。
class CourseLocationEntry {
  /// 一周 7 天。表头第二行的数据列数 = 7 × 本次查询的节次组数。
  static const int daysPerWeek = 7;

  /// 教务把一天切成的节次组数（无筛选时才有这么多组）。
  ///
  /// 只在表头读不出来时用作换算回退，不要拿它假设响应一定有 42 列。
  static const int sectionsPerDay = 6;

  const CourseLocationEntry({
    required this.courseName,
    required this.classNames,
    required this.teacher,
    required this.location,
    required this.weeksText,
    required this.dayIndex,
    required this.sectionGroupIndex,
  });

  final String courseName;

  /// 上课班级；合班课是多个班（教务原文为逗号分隔）。
  final List<String> classNames;
  final String teacher;

  /// 上课地点：网课类课程可能为空，界面需要按 [hasLocation] 区分。
  final String location;

  /// 周次原文，例如 `4-5,7-15周`。
  final String weeksText;

  /// 0=周一…6=周日。由表头列映射得出，**不是**按列序硬算：列数随筛选变化。
  final int dayIndex;

  /// 节次组序号 0–5（`010203` / `0405` / `0607` / `080910` / `111213` / `14`）。
  ///
  /// 同样来自表头标签，所以只查一个大节时也不会被算成「第 0 组」以外的值。
  final int sectionGroupIndex;

  bool get hasLocation => location.isNotEmpty;

  /// 诊断日志用的完整字段快照。
  Map<String, dynamic> toJson() => {
    'courseName': courseName,
    'classNames': classNames,
    'teacher': teacher,
    'location': location,
    'weeksText': weeksText,
    'dayIndex': dayIndex,
    'sectionGroupIndex': sectionGroupIndex,
    'startSection': startSection,
    'sectionCount': sectionCount,
    'activeWeeks': activeWeeks,
  };

  /// 合班课的班级展示文案。
  String get classesText => classNames.join('、');

  /// 与学生课表一致的起始节下标（0 为第 1 节）。
  int get startSection => startSectionForGroup(sectionGroupIndex);

  int get sectionCount => sectionCountForGroup(sectionGroupIndex);

  /// 解析后的上课周次；为空表示教务没给出可用信息。
  List<int> get activeWeeks => parseWeeks(weeksText);

  bool get hasKnownWeeks => activeWeeks.isNotEmpty;

  String get displayWeeks => weeksText.isEmpty ? '周次未知' : weeksText;

  /// 课表面板上的时间文案，例如「周五 8-10 节」。
  String timeText(List<String> dayLabels) {
    final day = dayLabels[dayIndex.clamp(0, dayLabels.length - 1)];
    final start = startSection + 1;
    final end = startSection + sectionCount;
    return start == end ? '$day 第 $start 节' : '$day 第 $start-$end 节';
  }

  /// 教务把一天切成 6 个节次组，这里换成与学生课表一致的节下标。
  ///
  /// 取自 `kbxx_kc_ifr` 的表头 `010203 / 0405 / 0607 / 080910 / 111213 / 14`，
  /// 合计正好覆盖 `data/schedule_data.dart` 的 14 行（含「网课」行）。
  static int startSectionForGroup(int index) {
    switch (index) {
      case 0:
        return 0; // 1-3 节
      case 1:
        return 3; // 4-5 节
      case 2:
        return 5; // 6-7 节
      case 3:
        return 7; // 8-10 节
      case 4:
        return 10; // 11-13 节
      default:
        return 13; // 第 14 节（中午）
    }
  }

  static int sectionCountForGroup(int index) {
    switch (index) {
      case 0:
        return 3;
      case 1:
        return 2;
      case 2:
        return 2;
      case 3:
        return 3;
      case 4:
        return 3;
      default:
        return 1;
    }
  }

  /// 周次段（连同尾部的「周」）→ 周次列表：`4-5,7-15周` → [4,5,7..15]。
  static List<int> parseWeeks(String raw) {
    final normalized = raw
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('周次', '')
        .replaceAll('周', '');
    final parsed = WeekSpec.parse(normalized, minWeek: 1, maxWeek: 30);
    if (!parsed.isValid) {
      return const [];
    }
    return parsed.weeks.toList()..sort();
  }
}
