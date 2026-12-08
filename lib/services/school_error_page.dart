/// 教务网关的「系统出错」提示页。
///
/// 实测（2026-12-08 13:12）：`https://bkjw.njust.edu.cn/njlgdx/*` 的业务路径全部
/// 返回 302，
///
/// ```
/// Location: https://error.njust.edu.cn/errorpage/errorTips502.html
/// ```
///
/// 跟随跳转后该页自身返回 **200**、正文 4492 字节，标题「出错啦」，正文是
/// 「系统开小差了，正在努力修复中，请稍后再试」。因此只看状态码或页面体积
/// 无法识别它，必须按正文标记判断。
///
/// 该页没有登录表单、没有课表表格，若按「结构不符」处理，会把它误报成页面改版，
/// 把学校侧故障说成客户端问题。
library;

/// 见文件头说明。
class SchoolErrorPage {
  const SchoolErrorPage._();

  /// 教务不可用时给用户看的一句话。
  ///
  /// 陈述观测到的事实（返回了 502 错误页）与由此得出的结论（无法获取课表），
  /// 不猜测原因，也不给需要用户去别处操作的指引。
  static const String message = '教务系统返回 502 错误页，暂时无法获取课表，请稍后再试。';

  /// 正文是否来自 [errorTips502.html] 这类错误页。
  ///
  /// `errorTips502` 只出现在跳转地址里，正常不会留在正文中，所以优先看正文的
  /// 两处固定标记：标题「出错啦」与提示「系统开小差」。两个同时命中才算，
  /// 避免正文里偶然出现「出错」二字就误判。
  static bool matches(String? body) {
    final text = body ?? '';
    if (text.isEmpty) return false;
    if (text.contains('errorTips502')) return true;
    return text.contains('出错啦') && text.contains('系统开小差');
  }
}
