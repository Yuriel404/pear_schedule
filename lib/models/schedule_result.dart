import 'course_block_data.dart';

class ScheduleResult {
  const ScheduleResult({
    required this.studentName,
    required this.semesterName,
    required this.courses,
    required this.semesterNames,
  });

  final String studentName;
  final String semesterName;
  final List<CourseBlockData> courses;
  final List<String> semesterNames;
}
