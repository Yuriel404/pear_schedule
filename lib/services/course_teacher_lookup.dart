import '../models/course_block_data.dart';
import '../models/course_category_catalog.dart';
import '../models/exam_entry.dart';
import '../models/semester_score_merge.dart';

/// 查某场考试的任课教师。
///
/// 先按「学期 + 课程号」查课表同步攒下的对照表，命中即返回。考试与当前
/// 学期课表双方都有课程号时只认课程号；研究生考试等缺课程号的情况，才按
/// 归一化课程名匹配。查不到返回 null。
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
  final examCode = normalizeScoreCourseCode(exam.courseCode);
  for (final course in currentCourses) {
    final courseCode = normalizeScoreCourseCode(course.courseCode);
    final sameCourse = examCode.isNotEmpty && courseCode.isNotEmpty
        ? examCode == courseCode
        : target.isNotEmpty && normalizeCourseName(course.title) == target;
    if (!sameCourse) continue;
    final teacher = course.teacher.trim();
    if (teacher.isNotEmpty && teacher != '未知') return teacher;
  }
  return null;
}
