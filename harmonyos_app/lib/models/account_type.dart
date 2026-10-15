/// 统一身份认证账号对应的教务系统。
enum AccountType {
  undergraduate,
  graduate;

  /// 交换 / 联合培养本科生学号的前缀。
  ///
  /// 这类学号不是纯数字（形如 `JY9……`），前缀后面才是正式学号。此前只看
  /// 首字符，字母开头会被判成研究生，导致考试安排、四六级成绩、教务周历
  /// 这些本科专属数据全部读不到。
  static const String _undergraduateIdPrefix = 'JY';

  /// 由学号判定账号类型。
  ///
  /// 规则：剥掉 [_undergraduateIdPrefix] 后首位是 9 为本科生，其余为研究生。
  /// 这样 `9123…` 与 `JY9123…` 都判为本科，`JY` 后接非 9（若将来出现这类
  /// 研究生学号）仍按研究生处理，不把前缀本身当成身份。
  ///
  /// 判定是纯本地规则：登录前就要用它决定门户与验证码查询，也用于本地数据
  /// 按学号分档，因此必须是“学号唯一决定”的确定性结果，不能靠试探登录。
  static AccountType fromStudentId(String studentId) {
    final id = studentId.trim().toUpperCase();
    final withoutPrefix = id.startsWith(_undergraduateIdPrefix)
        ? id.substring(_undergraduateIdPrefix.length)
        : id;
    return withoutPrefix.startsWith('9') ? undergraduate : graduate;
  }
}
