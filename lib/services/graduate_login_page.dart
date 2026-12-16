/// 研究生综合管理信息系统自己的账号密码登录页。
///
/// 实测（2026-12-09 02:47，WebVPN 通道下）：`yjs.njust.edu.cn` 的业务页在“只拿到
/// CAS 票据、没有系统自身应用会话”时不会报错，而是 302 到
///
/// ```
/// Location: /gstudent/ReLogin.aspx?ReturnUrl=/Gstudent/Course/StuCourseQuery.aspx?...
/// ```
///
/// 跟随跳转后该页自身返回 **200**、正文 12–16 KB，就是系统自己的“用户 / 密码 /
/// 验证码”登录页。状态码与体积都正常，上层会继续按课表页解析，最后因为没有课表
/// 表格，把页面上的“用 户 密 码 验证码 登录”当成“教务系统提示”报给用户，把
/// 会话问题说成业务提示。
///
/// 注册 `ASP.NET_SessionId` 与 `MOD_AUTH_CAS` 只发生在门户授权入口
/// （`ulogin.aspx?gid_=`）里，直接打开业务页拿不到。所以命中本页必须按会话失效
/// 处理，交给静默重登重建门户会话。
library;

/// 见文件头说明。
class GraduateLoginPage {
  const GraduateLoginPage._();

  /// 正文是否来自系统自己的账号密码登录页。
  ///
  /// 两处标记都只在登录页出现：
  /// - `ReLogin.aspx`：重登录页路径，出现在表单 action 与校验脚本里；
  /// - 带验证码的密码框：`ctl00$contentParent$PassWord` 与 `ValidateCode`。
  ///
  /// 正常业务页（课表、成绩、考试）既不含密码框，也不提 `ReLogin`。
  static bool matches(String? body) {
    final text = body ?? '';
    if (text.isEmpty) return false;
    final lower = text.toLowerCase();
    if (lower.contains('relogin.aspx')) return true;
    return lower.contains('type="password"') && lower.contains('validatecode');
  }
}
