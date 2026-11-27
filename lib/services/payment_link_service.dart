import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// 在支付客户端内打开农行缴费页。
///
/// 缴费页在普通浏览器中打不开，只接受在支付客户端内打开。支付宝有公开的
/// `startapp` 入口，可以把链接当作二维码内容直接打开；微信没有等价的公开入口，
/// 只能由用户扫码，因此这里只提供支付宝。

/// 支付宝「打开指定链接」的 URI。
///
/// `saId=10000007` 是支付宝处理扫码内容的应用。`qrcode` 参数的值需要整体再做
/// 一次百分号编码：原链接里的 `%7B` 会变成 `%257B`，支付宝解码一次后拿到的仍是
/// 原链接。少编码一次，支付宝会把 `%7B` 直接解成 `{`，缴费页的参数就断了。
String alipayPayUri(String payUrl) {
  final encoded = Uri.encodeComponent(payUrl);
  return 'alipays://platformapi/startapp?saId=10000007&qrcode=$encoded';
}

/// 唤起支付宝打开缴费页。返回 false 表示设备上没有可处理该 scheme 的应用。
Future<bool> openAlipayPayment(String payUrl) async {
  try {
    return await launchUrl(
      Uri.parse(alipayPayUri(payUrl)),
      mode: LaunchMode.externalApplication,
    );
  } on PlatformException {
    return false;
  }
}
