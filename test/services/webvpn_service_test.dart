import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/webvpn_service.dart';

void main() {
  test('WebVPN 保留默认端口的路径形式', () {
    expect(
      WebVpnService.convert('https://bkjw.njust.edu.cn/njlgdx/pyfa/kcdgxz'),
      'https://webvpn.njust.edu.cn/https/'
      '77726476706e69737468656265737421'
      'f2fc4b8b693e62456d1cc7a99c406d361c'
      '/njlgdx/pyfa/kcdgxz',
    );
  });

  test('WebVPN 为非默认端口生成 http-8080 路径', () {
    expect(
      WebVpnService.convert(
        'http://202.119.81.112:8080'
        '//Logon.do?method=toFinGlKbCx&accountType=2',
      ),
      'https://webvpn.njust.edu.cn/http-8080/'
      '77726476706e69737468656265737421'
      'a2a713d27661311e2659c7fdc907'
      '//Logon.do?method=toFinGlKbCx&accountType=2',
    );
  });
}
