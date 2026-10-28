/// 统一身份认证账号对应的教务系统。
enum AccountType {
  undergraduate,
  graduate;

  /// 学号前面的字母前缀。
  ///
  /// 交换 / 联合培养等身份的学号不是纯数字（形如 `JY9……`），学校给的是
  /// 「字母前缀 + 正式学号」。前缀并不固定——除了 `JY`，也出现过其它字母开头的
  /// 学号，所以不能只认某一个字面量：把开头的字母整段剥掉，再用剩下的首位
  /// 数字判定。
  static final RegExp _leadingLetters = RegExp(r'^[A-Za-z]+');

  /// 由学号判定账号类型。
  ///
  /// 规则：剥掉开头的字母前缀后，首位是 `9` 为本科生，其余为研究生。这样
  /// `9123…`、`JY9123…`、`A9123…` 都是本科，`JY2123…`、`2021…` 都是研究生
  /// ——判定的是「前缀之后的正式学号」，前缀本身不代表身份。
  ///
  /// 判定是纯本地规则：登录前就要用它决定门户与验证码查询，也用于本地数据
  /// 按学号分档，因此必须是“学号唯一决定”的确定性结果，不能靠试探登录。
  static AccountType fromStudentId(String studentId) {
    final withoutPrefix = studentId
        .trim()
        .toUpperCase()
        .replaceFirst(_leadingLetters, '');
    return withoutPrefix.startsWith('9') ? undergraduate : graduate;
  }
}
