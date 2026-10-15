/// 学号规则与校验。
///
/// 学校规则：学号长度为固定 [requiredLength] 位，字符为数字或字母。
/// 为应对未来扩招导致的位数变化，达到或超过该位数都视为“完整”，
/// 只有明显不足时才提示用户，并暂缓向学校发起查询。
///
/// 后续若学号规则调整，只需修改 [requiredLength] 或 [allowedPattern]。
class StudentId {
  const StudentId._();

  /// 学校当前规定的学号位数。
  static const int requiredLength = 12;

  /// 允许的学号字符：数字与字母（学校已允许含字母的学号）。
  static final RegExp allowedPattern = RegExp(r'^[0-9A-Za-z]+$');

  static String normalize(String raw) => raw.trim();

  static bool hasValidCharacters(String value) =>
      allowedPattern.hasMatch(value);

  /// 是否已达到学校规定的位数（或更长），且字符合法。
  static bool isComplete(String raw) {
    final value = normalize(raw);
    return hasValidCharacters(value) && value.length >= requiredLength;
  }

  static StudentIdStatus status(String raw) {
    final value = normalize(raw);
    if (value.isEmpty) return StudentIdStatus.empty;
    return isComplete(value)
        ? StudentIdStatus.complete
        : StudentIdStatus.incomplete;
  }
}

/// 学号输入状态：决定界面提示与是否向学校发起查询。
enum StudentIdStatus {
  /// 还没输入。
  empty,

  /// 有输入但不足学校规定的位数，或含有数字/字母以外的字符。
  incomplete,

  /// 达到或超过规定位数。
  complete;

  bool get isComplete => this == StudentIdStatus.complete;
}
