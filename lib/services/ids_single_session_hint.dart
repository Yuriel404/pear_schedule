import 'ids_login_failure_hint.dart';

/// IDS「单处登录提示」的静态文案与设置入口。
///
/// 这份提示的触发条件是：账号开启了「只能在一个浏览器上登录，只保留最新登录
/// 页面，其余将退出登录」，且另一台设备存在活跃会话。CAS 此时返回一个需要
/// 用户决定的页面；应用不自动替用户踢人，而是把两个选项摆出来。
class IdsSingleSessionHint {
  const IdsSingleSessionHint._();

  static const title = '单处登录提示';

  /// 账号当前开启的 IDS 偏好设置原话。
  static const settingName = '只能在一个浏览器上登录，只保留最新登录页面，其余将退出登录';

  /// 系统实际返回的页面说明。
  static const systemResponse = '统一身份认证返回了「单处登录提示」页面：当前账号在另一台设备上仍处于登录状态。';

  /// 选项一：去偏好设置关闭单处登录。链接与登录失败排查卡片共用同一地址。
  static const preferencesUrl = IdsLoginFailureHint.preferencesUrl;

  static const closeSettingStep = '前往统一身份认证「个人中心 → 偏好设置」，关闭该选项后再试。';

  /// 选项二：继续登录的副作用说明。
  static const continueStep = '继续登录（会踢出其他设备上的会话）。';

  /// 页面结构变化、找不到 continue 表单时的兜底说明。
  static const continueUnavailable = '当前页面无法自动继续，请先关闭该设置后重试。';
}
