/// 单课程颜色的作用范围。
///
/// 用户改一门课的颜色时，真实意图通常有三种：这门课以后都这样、只是这一周
/// 特殊、或者只有这一次（比如临时换到别的教室）。以前只有「这门课」一级，
/// 想临时标记一次只能改全局、事后又忘了还原，最后颜色和数据对不上。
enum CourseColorScope {
  /// 这门课在所有周次、所有实例上都用这个颜色。
  course('course', '这门课'),

  /// 只在这一教学周生效，下一周自动回到「这门课」的设定。
  week('week', '这一周'),

  /// 只在这一周的这一节课生效（同一天同一门课的连堂算一次）。
  instance('instance', '这一次');

  const CourseColorScope(this.storageValue, this.label);

  final String storageValue;
  final String label;

  static CourseColorScope fromStorage(String? raw) {
    for (final value in values) {
      if (value.storageValue == raw) return value;
    }
    return course;
  }
}

/// 覆盖记录的作用域前缀。
///
/// 存档格式是一个扁平的 `Map<String, int>`，键带作用域前缀，课程身份键放在
/// **最后一段**：课程名里出现分隔符时，`split` 之后把剩余段 `join` 回去就能
/// 还原身份键，不会因为课程名含 `|` 而解析失败。前面几段全是数字，没有歧义。
const _scopeCoursePrefix = 'c';
const _scopeWeekPrefix = 'w';
const _scopeInstancePrefix = 'i';
const _keySeparator = '|';

/// 生成存档键。缺少定位信息的作用域会抛错——这里宁可早点炸，也不要在
/// 界面上给用户一个「点了没反应」的按钮。
String courseColorOverrideKey({
  required String identity,
  required CourseColorScope scope,
  int? week,
  int? dayIndex,
  int? startSection,
}) {
  final id = identity.trim();
  assert(id.isNotEmpty, '课程身份键不能为空');
  switch (scope) {
    case CourseColorScope.course:
      return '$_scopeCoursePrefix$_keySeparator$id';
    case CourseColorScope.week:
      if (week == null) {
        throw ArgumentError.notNull('week');
      }
      return '$_scopeWeekPrefix$_keySeparator$week$_keySeparator$id';
    case CourseColorScope.instance:
      if (week == null || dayIndex == null || startSection == null) {
        throw ArgumentError('instance 作用域需要 week / dayIndex / startSection');
      }
      return '$_scopeInstancePrefix$_keySeparator$week$_keySeparator'
          '$dayIndex$_keySeparator$startSection$_keySeparator$id';
  }
}

/// 判断一个存档键是不是带作用域前缀的新格式。
bool _hasScopePrefix(String key) {
  if (key.length < 2 || key[1] != _keySeparator) return false;
  final prefix = key[0];
  return prefix == _scopeCoursePrefix ||
      prefix == _scopeWeekPrefix ||
      prefix == _scopeInstancePrefix;
}

/// 把旧存档（裸身份键 → 颜色）升级成新格式。
///
/// 旧版只有「这门课」一级，所以裸键一律视为 course 作用域，行为完全不变。
Map<String, int> migrateLegacyCourseColorOverrides(Map<String, int> legacy) {
  if (legacy.isEmpty) return const {};
  final migrated = <String, int>{};
  legacy.forEach((key, value) {
    final id = key.trim();
    if (id.isEmpty) return;
    migrated[_hasScopePrefix(id)
            ? id
            : '$_scopeCoursePrefix$_keySeparator$id'] =
        value;
  });
  return migrated;
}

/// 按优先级解析某门课此刻应该用哪个颜色值：
/// 这一次 > 这一周 > 这门课，都没有则返回 null（交给配色集映射）。
int? resolveCourseColorOverrideValue(
  Map<String, int> overrides,
  String identity, {
  int? week,
  int? dayIndex,
  int? startSection,
}) {
  if (overrides.isEmpty) return null;
  final id = identity.trim();
  if (id.isEmpty) return null;

  if (week != null && dayIndex != null && startSection != null) {
    final value =
        overrides[courseColorOverrideKey(
          identity: id,
          scope: CourseColorScope.instance,
          week: week,
          dayIndex: dayIndex,
          startSection: startSection,
        )];
    if (value != null) return value;
  }
  if (week != null) {
    final value =
        overrides[courseColorOverrideKey(
          identity: id,
          scope: CourseColorScope.week,
          week: week,
        )];
    if (value != null) return value;
  }
  return overrides[courseColorOverrideKey(
    identity: id,
    scope: CourseColorScope.course,
  )];
}

/// 取出某门课在某个作用域下已保存的颜色值（用于界面回显和「恢复」按钮）。
int? scopedCourseColorOverrideValue(
  Map<String, int> overrides,
  String identity, {
  required CourseColorScope scope,
  int? week,
  int? dayIndex,
  int? startSection,
}) {
  if (overrides.isEmpty) return null;
  final id = identity.trim();
  if (id.isEmpty) return null;
  try {
    return overrides[courseColorOverrideKey(
      identity: id,
      scope: scope,
      week: week,
      dayIndex: dayIndex,
      startSection: startSection,
    )];
  } on ArgumentError {
    return null;
  }
}

/// 统计某门课一共有多少条覆盖记录，用于「清除全部」这类动作。
List<String> courseColorOverrideKeysFor(
  Map<String, int> overrides,
  String identity,
) {
  final id = identity.trim();
  if (id.isEmpty) return const [];
  return [
    for (final key in overrides.keys)
      if (key == '$_scopeCoursePrefix$_keySeparator$id' ||
          key.endsWith('$_keySeparator$id'))
        key,
  ];
}

/// 这门课是否在任何作用域下被单独指定过颜色。
bool hasAnyCourseColorOverride(Map<String, int> overrides, String identity) =>
    courseColorOverrideKeysFor(overrides, identity).isNotEmpty;
