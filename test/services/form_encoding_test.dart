import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/form_encoding.dart';

void main() {
  group('encodeFormFields', () {
    test('空值字段保留等号', () {
      // 这是修这个 bug 的原因：Uri(queryParameters:) 会输出 `a&b=x`，
      // ASP.NET WebForms 需要一个明确的 `a=`。
      expect(
        encodeFormFields({'a': '', 'b': 'x'}),
        'a=&b=x',
      );
    });

    test('按插入顺序输出', () {
      expect(
        encodeFormFields({'__VIEWSTATE': 'abc', '__EVENTTARGET': 'ddlkc'}),
        '__VIEWSTATE=abc&__EVENTTARGET=ddlkc',
      );
    });

    test('base64 里的特殊字符要转义', () {
      expect(
        encodeFormFields({'v': '+Fvu/IIq=='}),
        'v=%2BFvu%2FIIq%3D%3D',
      );
    });

    test('空格编码成加号', () {
      expect(encodeFormFields({'q': 'a b'}), 'q=a+b');
    });

    test('空表单返回空串', () {
      expect(encodeFormFields(const {}), '');
    });
  });
}
