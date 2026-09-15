/// 统一身份认证账号对应的教务系统。
enum AccountType {
  undergraduate,
  graduate;

  static AccountType fromStudentId(String studentId) =>
      studentId.trim().startsWith('9') ? undergraduate : graduate;
}
