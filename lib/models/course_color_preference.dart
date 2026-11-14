import 'course_block_data.dart';
import 'course_category_catalog.dart';

/// 单课程颜色偏好的稳定身份键。
///
/// 课程号最可靠；没有课程号时，自定义课程用本地 id，其余课程用来源 + 课程名
/// + 教师。这里不跨课程猜测，不用位置或节次参与身份，避免同一门课换教室后
/// 颜色丢失。
String courseColorIdentity(CourseBlockData course) {
  final code = course.courseCode.trim();
  if (code.isNotEmpty) return 'code:$code';
  if (course.source == CourseDataSource.custom && course.id.isNotEmpty) {
    return 'id:${course.id}';
  }
  return courseColorIdentityForName(
    courseName: course.title,
    teacher: course.teacher,
    source: course.source,
  );
}

String courseColorIdentityForName({
  required String courseName,
  String teacher = '',
  CourseDataSource source = CourseDataSource.remote,
}) {
  final name = normalizeCourseName(courseName);
  final normalizedTeacher = normalizeCourseName(teacher);
  return 'name:${source.name}:$name:$normalizedTeacher';
}
