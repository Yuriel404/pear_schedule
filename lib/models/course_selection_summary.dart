import 'course_category_catalog.dart';
import 'score_entry.dart';

/// 教务「课程性质」里代表公选课的取值。
///
/// 分类表（xxk.json）覆盖的正是这一类。学校偶尔会调整性质名称，所以判定
/// 时还有一条兜底：性质不是这个值、但课程能在分类表里查到的，同样归入
/// 这一类（见 [resolveCourseNature]）。
const String generalElectiveNature = '通识教育选修课';

/// 课程性质为空时的兜底展示名。
const String unlabelledNature = '未标注性质';

/// 「选课情况汇总」里的一门已修课程。
class CourseSelectionCourse {
  const CourseSelectionCourse({required this.entry, required this.category});

  final ScoreEntry entry;

  /// 分类表命中的二级类别（人文素养类等）；仅「通识教育选修课」组内有值，
  /// null 表示分类表里没有对应该课程号/课程名的记录。
  final String? category;

  bool get isUnclassified => category == null;

  /// 是否**已通过**：这是「已获得学分」的唯一依据。
  ///
  /// 数值成绩按 >= 60 判断；等级制沿用 `parseScoreNumber` 的折算
  /// （优/良/中/及格 → 60 以上）。`不合格`、`缺考`、`缓考` 等无法折算的
  /// 文本一律视为未通过——宁可少算，也不把没拿到的学分算进去。
  bool get isPassed => isPassedScore(entry.score);

  /// 课程学分（不是已获得学分）；解析不出按 0 计。
  double get credit => parseCreditValue(entry.credit);
}

/// 「通识教育选修课」内部的二级分类（人文素养类 / 艺术审美类 / …）。
class CourseSelectionCategory {
  CourseSelectionCategory({
    required this.category,
    required List<CourseSelectionCourse> courses,
  }) : courses = List.unmodifiable(courses);

  final String? category;
  final List<CourseSelectionCourse> courses;

  bool get isUnclassified => category == null;

  String get label => category ?? CourseCategoryCatalog.unclassifiedLabel;

  int get courseCount => courses.length;

  int get passedCount => courses.where((course) => course.isPassed).length;

  double get totalCredits =>
      courses.fold<double>(0, (sum, course) => sum + course.credit);

  double get earnedCredits => courses
      .where((course) => course.isPassed)
      .fold<double>(0, (sum, course) => sum + course.credit);
}

/// 一级分组：按教务「课程性质」归类。
class CourseSelectionNatureGroup {
  CourseSelectionNatureGroup({
    required this.nature,
    required List<CourseSelectionCourse> courses,
    required List<CourseSelectionCategory> categories,
  }) : courses = List.unmodifiable(courses),
       categories = List.unmodifiable(categories);

  final String nature;
  final List<CourseSelectionCourse> courses;

  /// 仅「通识教育选修课」组有二级分类；其它性质为空列表。
  final List<CourseSelectionCategory> categories;

  bool get isGeneralElective => nature == generalElectiveNature;

  int get courseCount => courses.length;

  int get passedCount => courses.where((course) => course.isPassed).length;

  int get failedCount => courseCount - passedCount;

  /// 该性质的课程学分合计（含未通过课程）。
  double get totalCredits =>
      courses.fold<double>(0, (sum, course) => sum + course.credit);

  /// 该性质**已获得**的学分：只累加已通过课程。
  double get earnedCredits => courses
      .where((course) => course.isPassed)
      .fold<double>(0, (sum, course) => sum + course.credit);
}

/// 汇总结果。
///
/// 一级永远是课程性质，所有课程都有归属；「通识教育选修课」组内再按
/// 分类表细分。顶部「选修学分」只取通识教育选修课，不含专业选修课。
class CourseSelectionSummary {
  const CourseSelectionSummary({
    required this.groups,
    required this.catalogLoaded,
  });

  /// 按性质分组，顺序见 [compareNatureGroups]。
  final List<CourseSelectionNatureGroup> groups;

  /// 分类表是否成功加载。未加载时通识选修组内部全部落到「未分类」。
  final bool catalogLoaded;

  bool get isEmpty => groups.isEmpty;

  bool get hasGeneralElective => generalElectiveGroup != null;

  CourseSelectionNatureGroup? get generalElectiveGroup {
    for (final group in groups) {
      if (group.isGeneralElective) {
        return group;
      }
    }
    return null;
  }

  /// 通识教育选修课（不含专业选修）的已获学分。
  double get generalElectiveEarnedCredits =>
      generalElectiveGroup?.earnedCredits ?? 0;

  double get generalElectiveTotalCredits =>
      generalElectiveGroup?.totalCredits ?? 0;

  int get generalElectiveCount => generalElectiveGroup?.courseCount ?? 0;

  int get generalElectivePassedCount => generalElectiveGroup?.passedCount ?? 0;

  /// 通识选修内部已匹配到具体类别的门数。
  int get classifiedElectiveCount => generalElectiveGroup?.categories
          .where((category) => !category.isUnclassified)
          .fold<int>(0, (sum, category) => sum + category.courseCount) ??
      0;

  /// 通识选修内部未匹配到类别的门数。
  int get unclassifiedElectiveCount => generalElectiveGroup?.categories
          .where((category) => category.isUnclassified)
          .fold<int>(0, (sum, category) => sum + category.courseCount) ??
      0;

  /// 命中的二级类别数量（不含「未分类」）。
  int get electiveCategoryCount => generalElectiveGroup?.categories
          .where((category) => !category.isUnclassified)
          .length ??
      0;
}

/// 把成绩条目按「课程性质」做大类，并给通识选修做二级分类。
///
/// 口径（与页面「数据说明」保持一致）：
/// - 一级分组只认教务「课程性质」，所有课程都有归属，不存在丢弃；
/// - 性质为「通识教育选修课」→ 通识选修组；性质被学校改名、但课程号/名称
///   在分类表里能查到的，也归入通识选修组（兜底）；
/// - 分类表只给通识选修组做二级细分，匹配不到进该组的「未分类」；
/// - 「已获得学分」只累加已通过课程，「课程学分合计」含未通过课程；
/// - 顶部选修口径只取通识选修，专业选修课单独成组、不并入。
CourseSelectionSummary buildCourseSelectionSummary({
  required Iterable<ScoreEntry> entries,
  CourseCategoryCatalog? catalog,
}) {
  final grouped = <String, List<CourseSelectionCourse>>{};

  for (final entry in entries) {
    final matchedCategory = catalog?.categoryOf(
      courseCode: entry.courseCode,
      courseName: entry.courseName,
    );
    final nature = resolveCourseNature(
      courseNature: entry.courseNature,
      matchedCategory: matchedCategory,
    );
    grouped
        .putIfAbsent(nature, () => <CourseSelectionCourse>[])
        .add(
          CourseSelectionCourse(
            entry: entry,
            // 二级类别只对通识选修组有意义。
            category: nature == generalElectiveNature ? matchedCategory : null,
          ),
        );
  }

  final groups = [
    for (final entry in grouped.entries)
      CourseSelectionNatureGroup(
        nature: entry.key,
        courses: entry.value,
        categories: entry.key == generalElectiveNature
            ? _buildElectiveCategories(entry.value)
            : const [],
      ),
  ]..sort(compareNatureGroups);

  return CourseSelectionSummary(
    groups: List.unmodifiable(groups),
    catalogLoaded: catalog != null,
  );
}

/// 解析一门课属于哪个「课程性质」。
///
/// 优先用教务给的性质；只有当性质不是通识选修、但分类表能查到时，才按
/// 通识选修处理——这正是「学校把公选课性质改名」的兜底。
String resolveCourseNature({
  required String courseNature,
  String? matchedCategory,
}) {
  final raw = courseNature.trim();
  if (raw == generalElectiveNature) {
    return generalElectiveNature;
  }
  if (matchedCategory != null) {
    return generalElectiveNature;
  }
  return raw.isEmpty ? unlabelledNature : raw;
}

/// 已知性质固定顺序；未知性质按名称排在后面，未标注性质置底。
const List<String> _natureOrder = [
  generalElectiveNature,
  '通识教育课',
  '学科教育课',
  '专业教育课',
  '专业选修课',
];

int compareNatureGroups(
  CourseSelectionNatureGroup left,
  CourseSelectionNatureGroup right,
) {
  final leftIndex = _natureOrder.indexOf(left.nature);
  final rightIndex = _natureOrder.indexOf(right.nature);
  if (leftIndex != -1 || rightIndex != -1) {
    if (leftIndex == -1) {
      return 1;
    }
    if (rightIndex == -1) {
      return -1;
    }
    return leftIndex.compareTo(rightIndex);
  }
  if (left.nature == unlabelledNature || right.nature == unlabelledNature) {
    if (left.nature == right.nature) {
      return 0;
    }
    return left.nature == unlabelledNature ? 1 : -1;
  }
  return left.nature.compareTo(right.nature);
}

List<CourseSelectionCategory> _buildElectiveCategories(
  List<CourseSelectionCourse> courses,
) {
  final grouped = <String?, List<CourseSelectionCourse>>{};
  for (final course in courses) {
    grouped.putIfAbsent(course.category, () => []).add(course);
  }
  final categories = [
    for (final entry in grouped.entries)
      CourseSelectionCategory(category: entry.key, courses: entry.value),
  ]..sort(_compareCategories);
  return categories;
}

int _compareCategories(
  CourseSelectionCategory left,
  CourseSelectionCategory right,
) {
  // 「未分类」始终置底：它是兜底分组，不该按学分排到最前面。
  if (left.isUnclassified != right.isUnclassified) {
    return left.isUnclassified ? 1 : -1;
  }
  final byEarned = right.earnedCredits.compareTo(left.earnedCredits);
  if (byEarned != 0) {
    return byEarned;
  }
  final byCount = right.courseCount.compareTo(left.courseCount);
  if (byCount != 0) {
    return byCount;
  }
  return left.label.compareTo(right.label);
}

/// 成绩文本是否代表通过（>= 60 或明确的合格等级）。
bool isPassedScore(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return false;
  }
  final numeric = parseScoreNumber(trimmed);
  if (numeric != null) {
    return numeric >= 60;
  }
  // 少数课程只给「合格 / 通过」，`parseScoreNumber` 不认识这两种文本，
  // 但它们在语义上就是通过。
  return trimmed == '合格' || trimmed == '通过';
}

/// 解析学分文本（教务用 `0.5` 这类小数，偶见逗号小数点）。
double parseCreditValue(String raw) {
  final value = double.tryParse(raw.trim().replaceAll(',', '.'));
  if (value == null || value <= 0) {
    return 0;
  }
  return value;
}

/// 学分展示：整数不带小数点，小数最多保留一位（如 `0.5`、`3.5`）。
///
/// 学分是逐门累加的浮点数，`0.5 + 0.3` 这类组合会留下
/// `46.00000000000001` 的尾差；先按一位小数四舍五入再判断整数，
/// 否则界面上会出现「46.0 学分」。
String formatCredits(double value) {
  final rounded = (value * 10).round() / 10;
  if (rounded == rounded.roundToDouble()) {
    return rounded.toStringAsFixed(0);
  }
  return rounded.toStringAsFixed(1);
}
