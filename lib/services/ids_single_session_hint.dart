import 'ids_login_failure_hint.dart';
import 'ids_single_session.dart';

/// IDS「单处登录提示」的静态文案与设置入口。
///
/// 这份提示的触发条件是：账号开启了「只能在一个浏览器上登录，只保留最新登录
/// 页面，其余将退出登录」，且另一台设备存在活跃会话。CAS 此时返回一个需要
/// 用户决定的页面；应用不自动替用户踢人，而是把两个选项摆出来。
class IdsSingleSessionHint {
  const IdsSingleSessionHint._();

  static const title = '单处登录提示';

  /// 正文第一段：说明当前限制（一句话，避免长段落）。
  static const introLead = '您的账号已启用单处登录功能，同一账号仅允许一个活跃登录会话。';

  /// 正文第二段：分两件事说明后果，界面上加粗。
  ///
  /// - 本次「踢出会话并继续登录」→ 其他设备的统一身份认证登录失效；
  /// - 用户日后在其他设备登录 → 梨课程的登录失效，可能影响自动登录。
  static const introEmphasis =
      '若选择踢出会话并继续登录，会导致您其他设备的统一身份认证登录失效。'
      '同时，您在其他设备继续登录，也会使得梨课程的登录失效，还可能影响自动登录功能。';

  /// 弹窗里的「记住选择」复选框标题。
  static const rememberLabel = '下次直接继续登录';

  /// 关闭单处登录的链接文案。
  static const closeAction = '关闭单处登录';

  /// 继续登录的按钮文案：比 IDS 原按钮短，给操作区留出空间。
  static const continueAction = '踢出并继续登录';

  /// 活跃会话列表标题：明确「继续登录」的直接后果。
  static const activeSessionsTitle = '继续登录将退出以下设备：';

  /// 活跃会话列表下方的固定备注。
  ///
  /// 梨课程自身的登录与自动同步也是一个统一身份认证会话，所以列表里
  /// 常常会出现它；用一句用户能理解的话说明「名额」被占用，不展开实现细节。
  static const sessionQuotaNote = '梨课程本身也会占用一个登录名额，请知晓';

  /// 会话卡片第一行：查到属地就显示属地，否则退回脱敏 IP。
  ///
  /// 第三方接口偶尔会把查询的 IP 原样回显（例如「43.153.81.212 广东省…」），
  /// 这里先剔除地址片段，保证界面上不会出现完整 IP；接口失败或查询中时
  /// [maskedIp] 已经足够让用户大致判断会话来源，不必再显示加载文案。
  static String ipLocationLabel(String? location, String maskedIp) {
    final cleaned = (location ?? '')
        .replaceAll(RegExp(r'\d{1,3}(?:\.\d{1,3}){3}'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isNotEmpty && !isIpAddressLike(cleaned)) {
      return 'IP 属地：$cleaned';
    }
    if (maskedIp.isNotEmpty) return 'IP $maskedIp';
    return 'IP 属地未知';
  }

  /// 手机版 IDS 偏好设置页（「其他设置」里的单处登录开关）。
  static const preferencesUrl = IdsLoginFailureHint.preferencesUrl;

  /// 页面结构变化、找不到 continue 表单时的兜底说明。
  static const continueUnavailable = '当前页面无法自动继续，请先关闭该设置后重试。';

  /// 表格解析失败时的兜底说明。
  static const noSessionDetail = '未能读取具体会话信息；继续登录仍会退出其他设备。';
}
