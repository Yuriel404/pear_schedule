import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/webvpn_channel.dart';
import 'package:njust_schedule/services/webvpn_service.dart';

/// 通道判定的纯逻辑测试：只验证「哪些地址要包装、怎么改写」，不发请求。
void main() {
  // 通道模式是进程级全局状态，用例之间必须复位，否则顺序会影响结果。
  tearDown(() => WebVpnChannel.configure(NetworkChannel.direct));

  group('通道归档值', () {
    test('存档值为未知字符串时回落到直连', () {
      expect(NetworkChannel.fromStorage('direct'), NetworkChannel.direct);
      expect(NetworkChannel.fromStorage('automatic'), NetworkChannel.automatic);
      expect(NetworkChannel.fromStorage('webvpn'), NetworkChannel.webvpn);
      expect(NetworkChannel.fromStorage('vpn'), NetworkChannel.direct);
      expect(NetworkChannel.fromStorage(null), NetworkChannel.direct);
    });
  });

  group('shouldWrap', () {
    test('直连模式下一律不包装', () {
      WebVpnChannel.configure(NetworkChannel.direct);
      expect(
        WebVpnChannel.shouldWrap(Uri.parse('https://bkjw.njust.edu.cn/')),
        isFalse,
      );
    });

    test('仅 WebVPN 模式下校内地址都包装', () {
      WebVpnChannel.configure(NetworkChannel.webvpn);
      expect(
        WebVpnChannel.shouldWrap(Uri.parse('https://bkjw.njust.edu.cn/')),
        isTrue,
      );
      expect(
        WebVpnChannel.shouldWrap(Uri.parse('https://202.119.1.2/')),
        isTrue,
      );
    });

    test('统一身份认证与网关自身永远不包装', () {
      WebVpnChannel.configure(NetworkChannel.webvpn);
      expect(
        WebVpnChannel.shouldWrap(
          Uri.parse('https://${WebVpnService.idsHost}/authserver/login'),
        ),
        isFalse,
      );
      expect(
        WebVpnChannel.shouldWrap(
          Uri.parse('https://${WebVpnService.host}/login'),
        ),
        isFalse,
      );
    });

    test('校外地址不包装', () {
      WebVpnChannel.configure(NetworkChannel.webvpn);
      expect(
        WebVpnChannel.shouldWrap(Uri.parse('https://course.njust.store/')),
        isFalse,
      );
      expect(
        WebVpnChannel.shouldWrap(Uri.parse('https://example.com/')),
        isFalse,
      );
    });

    test('自动模式只对被记为直连不可达的主机生效', () {
      WebVpnChannel.configure(NetworkChannel.automatic);
      const target = 'https://bkjw.njust.edu.cn/';
      expect(WebVpnChannel.shouldWrap(Uri.parse(target)), isFalse);

      WebVpnChannel.markAutoFallback(Uri.parse(target));
      expect(WebVpnChannel.hasAutoFallback(Uri.parse(target)), isTrue);
      expect(WebVpnChannel.shouldWrap(Uri.parse(target)), isTrue);

      // 切换模式必须清掉回退记录，否则「切回直连还走通道」。
      WebVpnChannel.configure(NetworkChannel.direct);
      expect(WebVpnChannel.hasAutoFallback(Uri.parse(target)), isFalse);
    });

    test('直连模式下标记回退不生效', () {
      WebVpnChannel.configure(NetworkChannel.direct);
      WebVpnChannel.markAutoFallback(Uri.parse('https://bkjw.njust.edu.cn/'));
      expect(WebVpnChannel.autoFallbackHosts, isEmpty);
    });
  });

  group('wireUri', () {
    test('包装后的地址能被还原回逻辑地址', () {
      WebVpnChannel.configure(NetworkChannel.webvpn);
      final logical = Uri.parse('https://bkjw.njust.edu.cn/njlgdx/pyfa/kcdgxz');
      final wire = WebVpnChannel.wireUri(logical);
      expect(wire.host, WebVpnService.host);
      expect(WebVpnChannel.isWrapped(wire), isTrue);
      expect(WebVpnService.unwrap(wire).toString(), logical.toString());
    });

    test('已经是包装地址时不会二次包装', () {
      WebVpnChannel.configure(NetworkChannel.webvpn);
      final wire = WebVpnChannel.wireUri(
        Uri.parse('https://bkjw.njust.edu.cn/'),
      );
      expect(WebVpnChannel.wireUri(wire), wire);
    });

    test('直连模式下原样返回', () {
      WebVpnChannel.configure(NetworkChannel.direct);
      final uri = Uri.parse('https://bkjw.njust.edu.cn/');
      expect(WebVpnChannel.wireUri(uri), uri);
    });

    test('bypass 连地址改写一起跳过', () {
      // 自检要测「直连通不通」：只跳过换票、照旧包装的话，请求还是会打到网关。
      WebVpnChannel.configure(NetworkChannel.webvpn);
      final uri = Uri.parse('https://bkjw.njust.edu.cn/');
      expect(WebVpnChannel.wireUriFor(uri, bypass: true), uri);
      expect(
        WebVpnChannel.wireUriFor(uri).host,
        WebVpnService.host,
        reason: '不传 bypass 时仍应包装，否则通道模式失效',
      );
    });
  });

  group('casDirectUri', () {
    test('包装资源地址还原为直连的启动器地址', () {
      final wrapped = Uri.parse(
        WebVpnService.convert(
          'https://ids.njust.edu.cn/authserver/login?service=abc',
        )!,
      );
      final direct = WebVpnChannel.casDirectUri(wrapped);
      expect(direct, isNotNull);
      expect(direct!.scheme, 'https');
      expect(direct.host, WebVpnService.idsHost);
      expect(direct.path, '/authserver/login');
      expect(direct.queryParameters['service'], 'abc');
    });

    test('包装的业务地址不当作 CAS 中转', () {
      final wrapped = Uri.parse(
        WebVpnService.convert('https://bkjw.njust.edu.cn/')!,
      );
      expect(WebVpnChannel.casDirectUri(wrapped), isNull);
    });

    test('非网关地址不当作 CAS 中转', () {
      expect(
        WebVpnChannel.casDirectUri(
          Uri.parse('https://ids.njust.edu.cn/authserver/login'),
        ),
        isNull,
      );
    });
  });

  group('followUri', () {
    test('包装的 CAS 地址还原为直连的启动器地址', () {
      final wrapped = Uri.parse(
        WebVpnService.convert(
          'https://ids.njust.edu.cn/authserver/login?service=http%3A%2F%2Fyjs.njust.edu.cn%2F',
        )!,
      );
      final next = WebVpnChannel.followUri(wrapped);
      expect(next.host, WebVpnService.idsHost);
      expect(next.path, '/authserver/login');
      expect(next.queryParameters['service'], 'http://yjs.njust.edu.cn/');
    });

    test('包装的业务地址还原为逻辑地址', () {
      final wrapped = Uri.parse(
        WebVpnService.convert(
          'https://yjs.njust.edu.cn/Gstudent/Default.aspx?UID=1',
        )!,
      );
      final next = WebVpnChannel.followUri(wrapped);
      expect(next.host, 'yjs.njust.edu.cn');
      expect(next.path, '/Gstudent/Default.aspx');
      expect(next.queryParameters['UID'], '1');
    });

    test('非网关地址原样返回', () {
      final uri = Uri.parse('https://ehall2.njust.edu.cn/login');
      expect(WebVpnChannel.followUri(uri), uri);
    });
  });

  group('isTicketLoginLocation', () {
    test('网关门户登录页判定为门票失效', () {
      expect(
        WebVpnChannel.isTicketLoginLocation(
          Uri.parse('https://${WebVpnService.host}/login'),
        ),
        isTrue,
      );
      expect(
        WebVpnChannel.isTicketLoginLocation(
          Uri.parse('https://${WebVpnService.host}/'),
        ),
        isTrue,
      );
    });

    test('资源地址不判定为门票失效', () {
      for (final path in ['/http/abc/x', '/https/abc/x', '/http-8080/abc/x']) {
        expect(
          WebVpnChannel.isTicketLoginLocation(
            Uri.parse('https://${WebVpnService.host}$path'),
          ),
          isFalse,
          reason: path,
        );
      }
    });

    test('其他域名不判定为门票失效', () {
      expect(
        WebVpnChannel.isTicketLoginLocation(
          Uri.parse('https://bkjw.njust.edu.cn/login'),
        ),
        isFalse,
      );
    });
  });

  group('请求头改写', () {
    test('Referer 换成包装地址', () {
      WebVpnChannel.configure(NetworkChannel.webvpn);
      final wire = WebVpnChannel.wireUri(
        Uri.parse('https://bkjw.njust.edu.cn/a/b'),
      );
      final headers = WebVpnChannel.channelHeaders({
        'Referer': 'https://bkjw.njust.edu.cn/a/',
      }, wire);
      expect(headers['Referer'], startsWith('https://${WebVpnService.host}/'));
    });

    test('未包装时请求头原样返回', () {
      final headers = {'Referer': 'https://bkjw.njust.edu.cn/a/'};
      final result = WebVpnChannel.channelHeaders(
        headers,
        Uri.parse('https://bkjw.njust.edu.cn/a/b'),
      );
      expect(result['Referer'], headers['Referer']);
    });

    test('直连 CAS 时去掉站点相关头', () {
      final result = WebVpnChannel.casHeaders({
        'Referer': 'https://bkjw.njust.edu.cn/',
        'Origin': 'https://bkjw.njust.edu.cn',
        'Cookie': 'a=1',
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'text/html',
      });
      expect(result.keys, ['Accept']);
    });
  });

  group('isSchoolHost', () {
    test('学校域名与校内地址段', () {
      expect(WebVpnChannel.isSchoolHost('njust.edu.cn'), isTrue);
      expect(WebVpnChannel.isSchoolHost('bkjw.njust.edu.cn'), isTrue);
      expect(WebVpnChannel.isSchoolHost('BKJW.NJUST.EDU.CN'), isTrue);
      expect(WebVpnChannel.isSchoolHost('202.119.1.2'), isTrue);
    });

    test('仓库自己的 CDN 与校外域名不算校内', () {
      expect(WebVpnChannel.isSchoolHost('course-cdn.njust.store'), isFalse);
      expect(WebVpnChannel.isSchoolHost('notnjust.edu.cn'), isFalse);
      expect(WebVpnChannel.isSchoolHost('example.com'), isFalse);
      expect(WebVpnChannel.isSchoolHost('202.120.1.2'), isFalse);
    });
  });
}
