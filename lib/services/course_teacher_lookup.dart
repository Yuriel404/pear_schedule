import '../models/course_block_data.dart';
import '../models/course_category_catalog.dart';
import '../models/exam_entry.dart';

/// 查某场考试的任课教师。
///
/// 先按「学期 + 课程号」查课表同步攒下的对照表，命中即返回；研究生考试没有
/// 课程号，因此再拿当前学期课表按归一化课程名匹配一次。查不到返回 null。
String? lookupExamTeacher({
  required String? Function(String semester, String courseCode) teacherOfCode,
  required String? currentSemester,
  required Iterable<CourseBlockData> currentCourses,
  required ExamEntry exam,
}) {
  final byCode = teacherOfCode(exam.semester, exam.courseCode);
  if (byCode != null) return byCode;

  final semester = exam.semester.trim();
  final current = currentSemester?.trim() ?? '';
  if (semester.isEmpty || semester != current) return null;
  final target = normalizeCourseName(exam.courseName);
  if (target.isEmpty) return null;
  for (final course in currentCourses) {
    if (normalizeCourseName(course.title) != target) continue;
    final teacher = course.teacher.trim();
    if (teacher.isNotEmpty && teacher != '未知') return teacher;
  }
  return null;
}
