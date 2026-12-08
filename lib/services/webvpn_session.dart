import 'package:http/http.dart' as http;

import 'webvpn_service.dart';

/// 换票过程需要的最小能力：按给定地址发一次**不跟随跳转**的 GET。
///
/// 不直接收 `NjustSession`：`NjustSession` 是按平台条件导入的两个实现，
/// 把它写进这里会让 `webvpn_session.dart` 在分析时被固定成 io 那份，另一端
/// 调用处就会报类型不匹配。用函数类型反而把「只用得到 GET」讲清楚了。
typedef WebVpnTicketFetcher = Future<http.Response> Function(Uri uri);

/// 用已有的统一身份认证凭据（`CASTGC`）静默换出 WebVPN 门票。
///
/// 学校 WebVPN 是网瑞达（Sangfor）那套，换票链路实测如下（2026-11-18）：
///
/// 1. `GET https://webvpn.njust.edu.cn/login?cas_login=true`
///    → 302 到 `http://ids.njust.edu.cn/authserver/login?service=...cas_login=true`
/// 2. 把这一跳**升级成 https** 再访问（CAS 的登录 Cookie 只在 https 下发送，
///    照原样跟随 http 跳转，看着拿到了票据，WebVPN 门户其实还是未登录状态）
///    → 302 回 `https://webvpn.njust.edu.cn/login?cas_login=true&ticket=ST-...`
/// 3. 访问该地址 → 302 到 `/`，会话才算真正激活
///
/// 全程只需要会话里已有的 `CASTGC`，不需要用户再输一次账号密码；这也是
/// 教务登录后同一份 CookieJar 里现成的东西。
class WebVpnSession {
  const WebVpnSession._();

  /// WebVPN 门票的 Cookie 名（服务端按域名拼了后缀，别手抄错）。
  static const String ticketCookie = 'wengine_vpn_ticketwebvpn_njust_edu_cn';

  static const String _loginUrl =
      'https://webvpn.njust.edu.cn/login?cas_login=true';

  /// 会话里是否带着 WebVPN 门票 Cookie。
  ///
  /// ⚠️ **不能拿它判断「已登录」**：网关在第一次匿名请求时就会下发一张
  /// `wengine_vpn_ticket…`，带着它去访问校内地址只会被弹回门户页。真正的
  /// 判据是 [ensureTicket] 走完跳转链后是否停在 WebVPN 域。
  ///
  /// 参数是「按名字查网关域下的 Cookie」的谓词，理由同 [WebVpnTicketFetcher]。
  static bool hasTicketCookie(bool Function(String name) hasSessionCookie) =>
      hasSessionCookie(ticketCookie);

  /// 确保会话已经拿到**可用的** WebVPN 门票。
  ///
  /// 返回 false 表示本地没有可用的 `CASTGC`（或已过期），调用方应提示用户
  /// 重新登录教务系统。**不要**在这里退回账号密码登录——研讨室用的是另一套
  /// 密码，混用会让用户以为教务密码错了。
  static Future<bool> ensureTicket(WebVpnTicketFetcher fetch) async {
    var uri = Uri.parse(_loginUrl);
    // 实测三步走完（webvpn → ids → webvpn → /），留几跳余量防服务端调整顺序。
    for (var hop = 0; hop < 6; hop += 1) {
      final response = await fetch(uri);
      final location = response.headers['location'];
      final isRedirect =
          response.statusCode >= 300 && response.statusCode < 400;
      if (!isRedirect || location == null || location.isEmpty) {
        // 停在 WebVPN 自己域上才算成功；停在 ids 说明 CAS 不认这张 CASTGC
        // （票据过期或本地没有凭据），拿回来的是登录页。
        return response.statusCode == 200 && uri.host == WebVpnService.host;
      }
      // 只允许在 WebVPN 与 IDS 之间跳，并把 IDS 的 http 升级为 https。
      final next = WebVpnService.resolveLoginRedirect(uri, location);
      if (next == null) return false;
      uri = next;
    }
    return false;
  }
}
