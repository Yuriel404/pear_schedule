/// 通识教育选修课的培养方案分类口径版本。
///
/// 各版本的分界按入学年级划分，与学校公布的分类汇总通知一致：
/// - 2022 版：2022 ~ 2025 级；
/// - 2026 版：2026 ~ 2029 级。
enum CourseCategoryVersion {
  v2022('2022', '2022版', 2022, 2026),
  v2026('2026', '2026版', 2026, 2030);

  const CourseCategoryVersion(
    this.storageValue,
    this.label,
    this.fromEnrollmentYear,
    this.untilEnrollmentYear,
  );

  /// 稳定的存档值（不随显示文案变化）。
  final String storageValue;

  /// 界面显示名。
  final String label;

  /// 适用入学年级的左边界（含）。
  final int fromEnrollmentYear;

  /// 适用入学年级的右边界（不含）。
  final int untilEnrollmentYear;

  /// 学号无法判断年级或超出两版适用范围时使用的版本。
  static const CourseCategoryVersion fallback = v2026;

  bool appliesToEnrollmentYear(int year) =>
      year >= fromEnrollmentYear && year < untilEnrollmentYear;

  /// 按入学年份选版本；不在任何一版适用区间内时返回 null。
  static CourseCategoryVersion? forEnrollmentYear(int year) {
    for (final version in values) {
      if (version.appliesToEnrollmentYear(year)) {
        return version;
      }
    }
    return null;
  }

  /// 把存档值还原成版本；未知值返回 null。
  static CourseCategoryVersion? fromStorage(String? raw) {
    final value = raw?.trim() ?? '';
    for (final version in values) {
      if (version.storageValue == value) {
        return version;
      }
    }
    return null;
  }
}

final RegExp _leadingLetters = RegExp(r'^[A-Za-z]+');
final RegExp _undergraduateId = RegExp(r'^9\d{3,}$');

/// 从学号推断本科入学年份。
///
/// 本科正式学号首位为 `9`，第 2、3 位是入学年份后两位（如 `925…` / `926…`
/// 分别对应 2025 / 2026 级）。开头的字母前缀（如 `JY9…`）先剥掉。
/// 非本科或格式不符时返回 null。
int? enrollmentYearFromStudentId(String? studentId) {
  final raw = (studentId ?? '').trim();
  if (raw.isEmpty) {
    return null;
  }
  final normalized = raw.toUpperCase().replaceFirst(_leadingLetters, '');
  if (!_undergraduateId.hasMatch(normalized)) {
    return null;
  }
  final yearPart = normalized.substring(1, 3);
  return 2000 + int.parse(yearPart);
}
