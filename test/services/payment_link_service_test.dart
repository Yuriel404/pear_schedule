import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/payment_link_service.dart';

/// 实测的缴费链接：`userInput` 已经是百分号编码的 JSON。
const _payUrl =
    'https://enjoy.abchina.com/jf-web/epayItem'
    '?code=JF-EPAY2025082716388'
    '&userInput=%7B%22input1%22%3A%2206%22%2C%22input2%22%3A%22612%22'
    '%2C%22input3%22%3A%220.1%22%7D'
    '&showBill=1';

void main() {
  group('alipayPayUri', () {
    test('使用 startapp 与 saId=10000007', () {
      final uri = Uri.parse(alipayPayUri(_payUrl));
      expect(uri.scheme, 'alipays');
      expect(uri.host, 'platformapi');
      expect(uri.path, '/startapp');
      expect(uri.queryParameters['saId'], '10000007');
    });

    test('qrcode 解码一次后与原链接完全一致', () {
      final uri = Uri.parse(alipayPayUri(_payUrl));
      // queryParameters 会自动解码一次，结果必须等于原链接，
      // 原链接里的 %7B 不能在这一次解码里变成 {。
      expect(uri.queryParameters['qrcode'], _payUrl);
      expect(uri.queryParameters['qrcode'], contains('%7B'));
    });

    test('qrcode 参数是把整串链接再编码一次', () {
      final uri = Uri.parse(alipayPayUri(_payUrl));
      final rawQuery = uri.query;
      // %25 说明原链接的 % 被编码了一次，支付宝解码后才会还原成 %7B。
      expect(rawQuery, contains('qrcode=https%3A%2F%2Fenjoy.abchina.com'));
      expect(rawQuery, contains('%257B'));
      expect(rawQuery, isNot(contains('qrcode=https://')));
    });

    test('只含普通字符的链接同样可以往返', () {
      const simple = 'https://example.com/pay?a=1&b=2';
      final uri = Uri.parse(alipayPayUri(simple));
      expect(uri.queryParameters['qrcode'], simple);
    });
  });
}
