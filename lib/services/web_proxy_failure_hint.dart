/// 网页代理失败时，把技术错误翻译成用户看得懂的提示。
///
/// 为什么需要它：Web 端访问教务系统的**唯一**通道是我们自建的代理服务，而代理
/// 是一台固定出口 IP 的机器。一旦学校把这个 IP 屏蔽 / 冻结，用户看到的现象只是
/// 「登录失败」「页面打不开」，很容易被当成应用坏了——实际原因在服务端，用户在
/// 应用内怎么重试都不会好。这类问题必须说清「不是你密码错了」，并给一个反馈入口，
/// 否则用户只会反复重试或者直接放弃。
///
/// 除了错误文案分类，本模块还负责从响应正文里识别「学校直接返回拦截页」的情况
/// （典型是登录地址不再返回登录表单，而是一段「IP 被冻结」说明），见
/// [describeBlockedBody]。
///
/// 做法与 [IdsLoginFailureHint] 一致：纯本地关键字判断 + 静态提醒文案，
/// 不访问网络、不读写任何用户数据。
library;

/// 代理失败的类别。
enum WebProxyFailureKind {
  /// 不像代理问题（交给其它提示处理）。
  none,

  /// 访问出口（Web 端为代理出口）被学校屏蔽 / 冻结（错误文案里带了相关字样）。
  blocked,

  /// 代理不可达或服务端报错（连接失败、502 / 504、超时等）。
  unreachable,

  /// 拿到了响应，但页面结构不符合预期——可能是学校页面改版，
  /// 也可能是访问被拦截后返回了一个我们不认识的中转页。
  parseFailed,
}

/// 见文件头说明。
class WebProxyFailureHint {
  const WebProxyFailureHint._();

  /// 反馈入口：网页版反馈页（内含最新的反馈群信息）。
  ///
  /// 不再硬编码群号：群号会变，写进客户端就得发版才能更新，且容易被旧版本
  /// 长期带出错误信息。统一跳反馈页，联系方式由网页侧维护。
  ///
  /// 服务层不 import views，所以这里单独放一份常量；**改链接时两处都要改**
  /// （另一处在 `lib/views/feedback_group_page.dart`）。
  static const String feedbackUrl = 'https://m.njust.store/contact';

  /// 「代理出口被学校拦了」的关键字。
  ///
  /// 学校拦截时返回的文案不固定（IP 被冻结 / 已被屏蔽 / 禁止访问 …），因此按
  /// 子串匹配一组词。这里的 `IP` **刻意区分大小写**：小写子串会误伤
  /// `script`、`script error` 这类前端报错（`script` 里含 `ip`），而学校返回的
  /// 提示里 `IP` 必然是大写。
  static const List<String> _blockedKeywords = [
    'IP',
    '冻结',
    '屏蔽',
    '封禁',
    '被封',
    '拉黑',
    '禁止访问',
    '限制访问',
    '异常访问',
  ];

  /// 「代理本身不可达 / 服务端报错」的关键字（含我们自己的兜底文案）。
  static const List<String> _unreachableKeywords = [
    '网页代理请求失败',
    '代理请求失败',
    '上游代理请求失败',
    '代理服务',
    '代理会话',
    '代理目标',
    'Failed to fetch',
    'NetworkError',
    'XMLHttpRequest',
    '502',
    '503',
    '504',
    '超时',
  ];

  /// 「页面解析失败」的关键字：拿到了响应但不是预期结构。
  static const List<String> _parseKeywords = [
    '解析失败',
    '解析不出',
    '未找到表单',
    '页面结构',
    '登录页解析',
  ];

  /// 「响应正文是学校拦截页」的关键字。
  ///
  /// 与 [_blockedKeywords] 的区别：这里扫的是**完整 HTML 正文**，因此刻意去掉
  /// 裸 `IP`——正常页面的 `script` 等同样含 `ip`，用它扫正文会大面积误判。
  /// 只在「本该出现登录表单 / 业务表格却没有」时才调用 [describeBlockedBody]，
  /// 误判面已经收窄到「结构异常 + 正文出现拦截词」。
  ///
  /// 关键字取自实测的拦截提示（见 `tool/ratelimit_probe.py`），学校改文案时
  /// 这里要跟着补。
  static const List<String> _blockedBodyKeywords = [
    'IP被冻结',
    'IP 被冻结',
    'IP已被冻结',
    'IP 已被冻结',
    '被冻结',
    '冻结',
    'IP被封',
    'IP 被封',
    '被封禁',
    '封禁',
    '屏蔽',
    '拉黑',
    '禁止访问',
    '限制访问',
    '访问受限',
    '访问被限制',
    '非法访问',
  ];

  /// 从响应正文里识别「学校直接返回拦截页」，返回可直接展示给用户的结论；
  /// 未命中返回 null。
  ///
  /// 触发场景：出口 IP 被学校冻结时，登录地址不再返回登录表单，而是一段
  /// 「IP 被冻结」说明页。此时若只报「登录页解析失败」，用户会以为是应用或
  /// 密码出了问题，甚至反复重试；调用方应在判定页面结构不符之前先问一次这里。
  ///
  /// 只做本地关键字匹配，不发请求、不读写用户数据。
  static String? describeBlockedBody(String? body) {
    final text = body?.trim() ?? '';
    if (text.isEmpty) return null;
    for (final keyword in _blockedBodyKeywords) {
      if (text.contains(keyword)) {
        return '学校系统返回了访问拦截提示（含「$keyword」字样），'
            '当前网络出口的 IP 可能已被冻结或封禁。这不是你的账号或密码问题。';
      }
    }
    return null;
  }

  /// 判断一条错误文案属于哪一类代理失败；不属于代理问题返回
  /// [WebProxyFailureKind.none]。
  ///
  /// 判定顺序：**拦截字样优先**（最具体，且最需要告诉用户「换出口才能好」），
  /// 其次是代理不可达，最后是解析失败。
  static WebProxyFailureKind classify(String? errorMessage) {
    final text = errorMessage?.trim() ?? '';
    if (text.isEmpty) return WebProxyFailureKind.none;
    if (_blockedKeywords.any(text.contains)) {
      return WebProxyFailureKind.blocked;
    }
    if (_unreachableKeywords.any(text.contains)) {
      return WebProxyFailureKind.unreachable;
    }
    if (_parseKeywords.any(text.contains)) {
      return WebProxyFailureKind.parseFailed;
    }
    return WebProxyFailureKind.none;
  }

  /// 面向用户的说明文案（按类别给出不同的原因与建议）。
  ///
  /// 措辞上刻意避免技术术语：用户不需要知道「上游」「CookieJar」，
  /// 只需要知道「这不是你的账号问题、可以先做什么」。
  static String message(WebProxyFailureKind kind) {
    switch (kind) {
      case WebProxyFailureKind.blocked:
        return '教务系统拒绝了当前网络出口的访问（出口 IP 可能已被学校屏蔽或冻结）。'
            '这不是你的账号或密码问题，反复重试通常无效。网页版使用的是共享代理'
            '出口，请加入反馈群告知我们，我们会尽快更换；其他平台可先切换网络后再试。';
      case WebProxyFailureKind.unreachable:
        return '网页代理暂时不可用（连接失败或服务端异常）。'
            '可以先稍后重试；若持续失败，请加入反馈群告知我们。';
      case WebProxyFailureKind.parseFailed:
        return '已经连上教务系统，但返回的页面结构与预期不符'
            '（可能是学校页面改版，也可能是访问被拦截后返回了异常页面）。'
            '请加入反馈群告知我们。';
      case WebProxyFailureKind.none:
        return '';
    }
  }
}
