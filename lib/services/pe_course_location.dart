import '../models/course_block_data.dart';
import 'course_category_catalog.dart';

/// 体育课上课地点提示。
///
/// 教务给体育课排的默认场地（如「二运篮球场」「江阴运动场东跑道」）只是
/// 占位，实际由任课教师确定。这里只补说明，不改写课程自己的地点字段。
const String peCourseLocationNotice =
    '体育课上课地点由体育老师确定，请在第一节课前往操场，找到自己的体育老师；'
    '加入体育老师课程群后获取上课地点。';

/// 课名兜底只认没有歧义的开头：`体育`、`大学体育`、`体育课`、`体育与健康`、
/// `体育舞蹈`，后面必须是结尾或常见分隔符，避免把「体育经济学」这类理论课
/// 也当体育课。
final RegExp _peTitlePattern = RegExp(r'^(大学)?体育(课|与健康|舞蹈)?($|[（(\-—－\s])');

/// 是否**确信**这门课是体育课。
///
/// 判定优先级：
/// 1. 课程号在本地类别映射库里查得到：以映射结果为准，是「体育」才算；
/// 2. 映射库尚未加载完成或没有收录该课程号：退回保守的课名规则。
///
/// 考试条目不是课程，不参与判定。
bool isConfirmedPeCourse(
  CourseBlockData course, {
  CourseCategoryCatalog? catalog,
}) {
  if (course.source == CourseDataSource.exam) return false;
  final source = catalog ?? CourseCategoryCatalog.current;
  if (source != null && !source.isEmpty) {
    final category = source.categoryOfCode(course.courseCode);
    if (category != null) return category == '体育';
  }
  return _peTitlePattern.hasMatch(course.title.trim());
}
