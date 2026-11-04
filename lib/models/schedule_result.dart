import 'course_block_data.dart';
import 'schedule_xls_models.dart';

class ScheduleResult {
  const ScheduleResult({
    required this.studentName,
    required this.semesterName,
    required this.courses,
    required this.semesterNames,
    this.courseTeachers = const {},
    this.practiceCourses = const [],
  });

  final String studentName;
  final String semesterName;
  final List<CourseBlockData> courses;
  final List<String> semesterNames;

  /// 课程号 → 任课教师，取自课表页的**列表**表格（`#dataList`）。
  ///
  /// 课表网格（`#kbtable`）里的教师可能缺失（被写成「未知」），但这张表里
  /// 教师与课程号同行、每门课都有——成绩页补教师靠的就是它。
  final Map<String, String> courseTeachers;

  /// 集中实践课，只出现在课表打印导出（`xskb_print.do`）里。
  ///
  /// 实践课没有具体节次（只有周次与学时），不应混进按节次摆放的课时网格；
  /// 界面单独展示时用这份，按打印导出解析失败回退网格时为空。
  final List<XlsPracticeCourse> practiceCourses;
}
