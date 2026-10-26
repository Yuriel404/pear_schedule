import 'course_location_entry.dart';

/// 教室课表（`kbcx/kbxx_classroom_ifr`）里的一个课程格。
///
/// 响应同样是 `#kbtable` 网格（7 天 × 6 个节次组），但**每行是一间教室**，
/// 单元格四段为：课程名 / 教师 / (周次) / 班级代码（逗号分隔）。
class ClassroomCourseEntry {
  const ClassroomCourseEntry({
    required this.roomName,
    required this.courseName,
    required this.teacher,
    required this.weeksText,
    required this.classNames,
    required this.dayIndex,
    required this.sectionGroupIndex,
  });

  /// 教室名（首列文本，如 `I-201`、`致真A101`）。
  final String roomName;
  final String courseName;
  final String teacher;

  /// 周次原文，例如 `2-6,8-10,13周`；可能为空。
  final String weeksText;
  final List<String> classNames;

  /// 0=周一…6=周日，由数据列序号 `(列序-1) ~/ 6` 得出。
  final int dayIndex;

  /// 节次组序号 0–5，由数据列序号 `(列序-1) % 6` 得出。
  final int sectionGroupIndex;

  /// 与学生课表一致的起始节下标（0 为第 1 节）。
  int get startSection =>
      CourseLocationEntry.startSectionForGroup(sectionGroupIndex);

  int get sectionCount =>
      CourseLocationEntry.sectionCountForGroup(sectionGroupIndex);

  /// 解析后的上课周次；为空表示教务没给出可用信息。
  List<int> get activeWeeks => CourseLocationEntry.parseWeeks(weeksText);

  String get displayWeeks => weeksText.isEmpty ? '周次未知' : weeksText;

  String get classesText => classNames.join('、');

  /// 列表里的次要信息：「李鹏 · 第 2-6,8-10,13 周」。
  String get teacherAndWeeks {
    final weeks = weeksText.isEmpty ? '周次未知' : _formatWeeks(weeksText);
    if (teacher.isEmpty) return weeks;
    return '$teacher · $weeks';
  }

  /// `2-6,8-10,13周` → `第 2-6、8-10、13 周`。
  static String _formatWeeks(String raw) {
    final body = raw
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('周次', '')
        .replaceAll('周', '')
        .trim();
    if (body.isEmpty) return '周次未知';
    return '第 ${body.replaceAll(',', '、')} 周';
  }
}

/// 教学楼（教务 `kbcx/getJxlByAjax` 返回的 `dm` / `dmmc`）。
class ClassroomBuilding {
  const ClassroomBuilding({required this.id, required this.name});

  final String id;
  final String name;
}
