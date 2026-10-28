/// IDS 登录失败排查提醒（纯本地静态文案，不发任何网络请求）。
///
/// ## 模块设计说明
///
/// ### 背景
/// 南京理工大学统一身份认证（IDS，ids.njust.edu.cn）的「个人中心 → 偏好设置」
/// 页面里有「只能在一个浏览器上登录，只保留最新登录页面，其余将退出登录」
/// 选项。部分用户勾选后，登录会被 IDS 以「账号密码错误」「账户未激活」等
/// 误导性文案拒绝（即使账号密码正确）。
///
/// ### 触发时机
/// 登录失败、且错误文案命中 [matches] 的关键词（密码错误 / 未激活）时，
/// 登录页在红色错误文字下方展示 [reminders] 排查提醒。错误文案来自 IDS
/// 登录页 `#formErrorTip` 节点（由 `NjustJwcService._idsLoginErrorMessage`
/// 提取），措辞可能微调，因此按子串匹配而非全等。
///
/// ### 为什么只做静态提醒、不做自动检测
/// 偏好设置页必须持有 IDS 登录态才能访问（未登录访问会被重定向回登录页）。
/// 登录失败场景下没有可用会话，自动探测必然失败，因此不做任何网络探测，
/// 只引导用户自行前往页面检查。
///
/// ### 隐私保护边界
/// - 本模块不访问网络、不读写任何用户数据与设置；
/// - 取消勾选必须由用户本人在浏览器中完成，应用绝不代为修改任何设置。
class IdsLoginFailureHint {
  const IdsLoginFailureHint._();

  /// IDS 主页：用于检查账户是否可用。
  static const idsHomeUrl = 'https://ids.njust.edu.cn';

  /// 找回密码（手机版 SPA 路由）：忘了密码时不必先登录，直接从这里重置。
  static const retrievePasswordUrl =
      'https://ids.njust.edu.cn/retrieve-password/passwordMobile/index.html'
      '#/home';

  /// 「个人中心 → 偏好设置」页（手机版 SPA 路由）。
  ///
  /// APK 用户以手机为主；手机版页面直接定位到「其他设置」里的单处登录开关，
  /// 比桌面版个人中心更适合在手机上打开。
  static const preferencesUrl =
      'https://ids.njust.edu.cn/personalInfo/personalMobile/index.html'
      '#/otherSetting';

  /// 错误文案包含这些子串即展示提醒。
  static const _keywords = <String>['密码错误', '未激活'];

  /// 判断登录错误文案是否需要附带 IDS 排查提醒。
  ///
  /// 刻意不匹配「验证码」「会话」「网络」类错误：
  /// - 「登录失败，请检查账号、密码或验证码」不含「密码错误」，不会命中；
  /// - 「统一身份认证需要验证码」不会命中；
  /// - 「会话已失效」类错误由上层判定并走重登流程，不走本提示。
  static bool matches(String? errorMessage) {
    if (errorMessage == null || errorMessage.isEmpty) return false;
    return _keywords.any(errorMessage.contains);
  }

  /// 展示在红色错误文字下方的排查提醒（按条展示）。
  static const List<String> reminders = <String>[
    '请在 ids.njust.edu.cn 检查账户是否可用（已激活、未冻结、未锁定）。',
    '请前往统一身份认证「个人中心 → 偏好设置」，检查是否开启了「只能在一个'
        '浏览器上登录，只保留最新登录页面，其余将退出登录」选项；若已开启，'
        '请自行取消勾选后再试。',
  ];
}
