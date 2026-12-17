import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';

void main() {
  group('CAS serviceValidate 响应解析', () {
    test('authenticationSuccess 且含 cas:user 才算校验成功', () {
      const body = '''
<cas:serviceResponse xmlns:cas="http://www.yale.edu/tp/cas">
  <cas:authenticationSuccess>
    <cas:user>923106840000</cas:user>
  </cas:authenticationSuccess>
</cas:serviceResponse>
''';
      expect(parseCasValidationUser(body), '923106840000');
    });

    test('HTTP 200 但 authenticationFailure 不算成功', () {
      const body = '''
<cas:serviceResponse xmlns:cas="http://www.yale.edu/tp/cas">
  <cas:authenticationFailure code="INVALID_TICKET">
    Ticket ST-1-abc has already been used
  </cas:authenticationFailure>
</cas:serviceResponse>
''';
      expect(parseCasValidationUser(body), isNull);
    });

    test('缺少成功节点、空账号或异常正文都返回 null', () {
      expect(parseCasValidationUser(''), isNull);
      expect(
        parseCasValidationUser(
          '<cas:serviceResponse><cas:authenticationSuccess>'
          '<cas:user>  </cas:user>'
          '</cas:authenticationSuccess></cas:serviceResponse>',
        ),
        isNull,
      );
      expect(
        parseCasValidationUser(
          '<cas:serviceResponse><cas:user>923106840000</cas:user>'
          '</cas:serviceResponse>',
        ),
        isNull,
      );
    });
  });
}
