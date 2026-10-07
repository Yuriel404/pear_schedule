import 'course_block_data.dart';

class ScheduleResult {
  const ScheduleResult({
    required this.studentName,
    required this.semesterName,
    required this.courses,
    required this.semesterNames,
    this.courseTeachers = const {},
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
}
