import 'ids_login_failure_hint.dart';

/// IDS「单处登录提示」的静态文案与设置入口。
///
/// 这份提示的触发条件是：账号开启了「只能在一个浏览器上登录，只保留最新登录
/// 页面，其余将退出登录」，且另一台设备存在活跃会话。CAS 此时返回一个需要
/// 用户决定的页面；应用不自动替用户踢人，而是把两个选项摆出来。
class IdsSingleSessionHint {
  const IdsSingleSessionHint._();

  static const title = '单处登录提示';

  /// 弹窗正文前半段：说明当前功能与限制。
  static const introLead = '您的账号已启用单处登录功能，同一账号仅允许一个活跃登录会话。';

  /// 弹窗正文后半段：说明影响并推荐关闭，界面上加粗显示。
  static const introEmphasis = '该功能会影响梨课程的自动登录，推荐您关闭此功能。';

  /// 关闭单处登录的按钮文案。
  static const closeAction = '关闭单处登录';

  /// 继续登录的按钮文案，与 IDS 官网按钮保持一致。
  static const continueAction = '踢出以上会话并继续登录';

  /// 活跃会话列表标题：把「继续登录的副作用」与「会话列表」合并成一句。
  static const activeSessionsTitle = '继续登录将踢出以下活跃会话：';

  /// 手机版 IDS 偏好设置页（「其他设置」里的单处登录开关）。
  static const preferencesUrl = IdsLoginFailureHint.preferencesUrl;

  /// 页面结构变化、找不到 continue 表单时的兜底说明。
  static const continueUnavailable = '当前页面无法自动继续，请先关闭该设置后重试。';

  /// 表格解析失败时的兜底说明。
  static const noSessionDetail = '未能读取具体会话信息；继续登录仍会踢掉其他活跃会话。';
}
