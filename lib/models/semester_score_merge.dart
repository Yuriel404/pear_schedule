import 'course_block_data.dart';
import 'course_category_catalog.dart' show normalizeCourseName;
import 'score_entry.dart';

/// 课程号比较用的归一化形式：去掉空白并统一大小写。
String normalizeScoreCourseCode(String raw) =>
    raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// 两条记录是否指向同一门课。
///
/// 两边都有课程号时**只认课程号**：不同课程可能同名（必修 01095101 与
/// 通识选修 HX000019 都叫「武器装备概论」）。任一边缺课程号时（研究生成绩
/// 表、没解析出课程号的课表）才退回归一化课程名。
bool _sameCourse({
  required String courseCode,
  required String courseName,
  required String otherCode,
  required String otherName,
}) {
  final code = normalizeScoreCourseCode(courseCode);
  final other = normalizeScoreCourseCode(otherCode);
  if (code.isNotEmpty && other.isNotEmpty) {
    return code == other;
  }
  final name = normalizeCourseName(courseName);
  return name.isNotEmpty && name == normalizeCourseName(otherName);
}

/// 课表课程的基础课名（不带分班 / 分组后缀）。
///
/// 解析时留下的 [CourseBlockData.baseName] 是权威值；旧缓存没有这个字段时，
/// 从 `课程名-分组名` 的标题末尾剥掉分组后缀。
String scheduleCourseBaseName(CourseBlockData course) {
  final base = course.baseName.trim();
  if (base.isNotEmpty) return base;
  final title = course.title.trim();
  final group = course.groupName.trim();
  if (group.isNotEmpty) {
    final suffix = '-$group';
    if (title.endsWith(suffix) && title.length > suffix.length) {
      return title.substring(0, title.length - suffix.length).trim();
    }
  }
  return title;
}

/// 把当前学期课表里还没出分的课程补成占位成绩。
///
/// 匹配口径：
/// - 两边都有课程号时只看课程号是否相同；
/// - 任一边缺课程号时按归一化后的基础课名匹配。
///
/// 课表的标题带着分组名（`高等数学（Ⅰ）-B`、`体育（Ⅲ）-橄榄球`），教务
/// 成绩只有基础课名。占位行也使用基础课名，避免同一门课同时出现占位与真实
/// 两条记录；同一门课的多个课表时段按同一套身份只补一条。
List<ScoreEntry> mergeCurrentSemesterCourses({
  required List<ScoreEntry> scores,
  required List<CourseBlockData> courses,
  required String? semesterName,
}) {
  final semester = semesterName?.trim() ?? '';
  if (semester.isEmpty || courses.isEmpty) return scores;

  final seen = <({String code, String name})>[];
  for (final entry in scores) {
    if (entry.semester.trim() != semester) continue;
    seen.add((code: entry.courseCode, name: entry.courseName));
  }

  final additions = <ScoreEntry>[];
  for (final course in courses) {
    if (course.source != CourseDataSource.remote) continue;
    final baseName = scheduleCourseBaseName(course);
    final matched = seen.any(
      (other) => _sameCourse(
        courseCode: course.courseCode,
        courseName: baseName,
        otherCode: other.code,
        otherName: other.name,
      ),
    );
    if (matched) continue;
    seen.add((code: course.courseCode, name: baseName));
    additions.add(
      ScoreEntry(
        semester: semester,
        courseCode: course.courseCode.trim(),
        courseName: baseName,
        score: '',
        scoreFlag: '',
        credit: course.credit.trim(),
        totalHours: '',
        assessmentMethod: '',
        courseAttribute: '',
        courseNature: '',
        teacher: course.teacher.trim(),
      ),
    );
  }
  if (additions.isEmpty) return scores;
  return [...scores, ...additions];
}

/// 某条成绩行可能对应的模拟成绩键，按优先级从高到低排列。
///
/// 第一项恒为该行自己的 [ScoreEntry.groupKey]；后续是历史版本可能写下的
/// 别名：带分组名的课表标题、归一化课名、课程号大小写不同等。占位行、真实
/// 成绩行与教务切换成「请评教」期间的行都能通过同一组别名找到旧模拟成绩。
List<String> simulationKeysForEntry(
  ScoreEntry entry, {
  required List<CourseBlockData> scheduleCourses,
  required String? scheduleSemesterName,
  required Iterable<ScoreEntry> otherScores,
}) {
  final semester = entry.semester.trim();
  final keys = <String>[];
  final seen = <String>{};
  void add(String key) {
    if (key.isNotEmpty && seen.add(key)) keys.add(key);
  }

  add(entry.groupKey);

  final entryName = normalizeCourseName(entry.courseName);
  final entryCode = normalizeScoreCourseCode(entry.courseCode);

  // 同名不同课程号的课不能共用课名别名：那会把一门课的旧模拟成绩
  // 套到另一门同名课上。先收齐当前学期已知的课程号与课名对应关系，
  // 带课程号且课名有歧义的课程不再生成/读取课名别名。
  final codesByName = <String, Set<String>>{};
  void remember({required String code, required String name}) {
    final normalizedCode = normalizeScoreCourseCode(code);
    final normalizedName = normalizeCourseName(name);
    if (normalizedCode.isEmpty || normalizedName.isEmpty) return;
    codesByName
        .putIfAbsent(normalizedName, () => <String>{})
        .add(normalizedCode);
  }

  remember(code: entry.courseCode, name: entry.courseName);
  for (final other in otherScores) {
    if (identical(other, entry) || other.semester.trim() != semester) continue;
    remember(code: other.courseCode, name: other.courseName);
  }
  final scheduleMatches = (scheduleSemesterName?.trim() ?? '') == semester;
  if (scheduleMatches) {
    for (final course in scheduleCourses) {
      if (course.source != CourseDataSource.remote) continue;
      remember(code: course.courseCode, name: scheduleCourseBaseName(course));
    }
  }
  bool namesAllowedFor(String code, String name) {
    final normalizedCode = normalizeScoreCourseCode(code);
    if (normalizedCode.isEmpty) return true;
    final normalizedName = normalizeCourseName(name);
    return (codesByName[normalizedName]?.length ?? 0) <= 1;
  }

  void addIdentity({required String code, required String name}) {
    final trimmedCode = code.trim();
    if (trimmedCode.isNotEmpty) {
      add('$semester|code:$trimmedCode');
      final normalizedCode = normalizeScoreCourseCode(trimmedCode);
      if (normalizedCode.isNotEmpty) add('$semester|code:$normalizedCode');
    }
    final trimmedName = name.trim();
    if (trimmedName.isNotEmpty && namesAllowedFor(code, trimmedName)) {
      add('$semester|name:$trimmedName');
      final normalizedName = normalizeCourseName(trimmedName);
      if (normalizedName.isNotEmpty) add('$semester|name:$normalizedName');
    }
  }

  bool relatesTo({required String code, required String name}) {
    final normalizedCode = normalizeScoreCourseCode(code);
    if (entryCode.isNotEmpty && normalizedCode.isNotEmpty) {
      return entryCode == normalizedCode;
    }
    final normalizedName = normalizeCourseName(name);
    return entryName.isNotEmpty &&
        normalizedName.isNotEmpty &&
        entryName == normalizedName;
  }

  addIdentity(code: entry.courseCode, name: entry.courseName);

  for (final other in otherScores) {
    if (identical(other, entry)) continue;
    if (other.semester.trim() != semester) continue;
    if (!relatesTo(code: other.courseCode, name: other.courseName)) continue;
    addIdentity(code: other.courseCode, name: other.courseName);
  }

  if (!scheduleMatches) return keys;
  for (final course in scheduleCourses) {
    if (course.source != CourseDataSource.remote) continue;
    final baseName = scheduleCourseBaseName(course);
    if (!relatesTo(code: course.courseCode, name: baseName)) continue;
    addIdentity(code: course.courseCode, name: baseName);
    final title = course.title.trim();
    if (title.isNotEmpty && namesAllowedFor(course.courseCode, baseName)) {
      // 老版本把带分组后缀的 title 直接当 courseName 写进模拟键。
      add('$semester|name:$title');
      final normalizedTitle = normalizeCourseName(title);
      if (normalizedTitle.isNotEmpty) {
        add('$semester|name:$normalizedTitle');
      }
    }
  }
  return keys;
}
