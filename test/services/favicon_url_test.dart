import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/favicon_url.dart';

void main() {
  group('faviconUrlFor', () {
    test('深层路径只取主机名，图标落在根路径', () {
      expect(
        faviconUrlFor('https://cwcmh.njust.edu.cn/payment/pay/payment.jsp'),
        'https://cwcmh.njust.edu.cn/favicon.ico',
      );
      expect(
        faviconUrlFor('https://xspace.njust.edu.cn/main.htm'),
        'https://xspace.njust.edu.cn/favicon.ico',
      );
    });

    test('查询参数与片段不会带入图标地址', () {
      expect(
        faviconUrlFor('https://example.com/a/b?x=1#frag'),
        'https://example.com/favicon.ico',
      );
    });

    test('http 条目升级为 https，避免明文请求', () {
      expect(
        faviconUrlFor('http://cet-bm.neea.edu.cn/Home/QueryTestTicke'),
        'https://cet-bm.neea.edu.cn/favicon.ico',
      );
      expect(
        faviconUrlFor('http://i.mooc.chaoxing.com/space/index'),
        'https://i.mooc.chaoxing.com/favicon.ico',
      );
    });

    test('带端口时保留端口', () {
      expect(
        faviconUrlFor('https://example.com:8443/a/b'),
        'https://example.com:8443/favicon.ico',
      );
    });

    test('解析不出主机名时原样返回', () {
      expect(faviconUrlFor('m.njust.store'), 'm.njust.store');
      expect(faviconUrlFor(''), '');
    });
  });
}
