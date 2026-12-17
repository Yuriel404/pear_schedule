import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/trusted_web_host.dart';

void main() {
  group('可信 WebView 主机', () {
    test('njust.store 及子域名可信，大小写与末尾根域点不影响判断', () {
      expect(isTrustedWebHost('njust.store'), isTrue);
      expect(isTrustedWebHost('calc-cnx.njust.store'), isTrue);
      expect(isTrustedWebHost('CALC-CNX.NJUST.STORE'), isTrue);
      expect(isTrustedWebHost('course.njust.store.'), isTrue);
    });

    test('njust.edu.cn 及子域名可信', () {
      expect(isTrustedWebHost('njust.edu.cn'), isTrue);
      expect(isTrustedWebHost('ehall2.njust.edu.cn'), isTrue);
      expect(isTrustedWebHost('ids.njust.edu.cn'), isTrue);
    });

    test('学校 202.119.0.0/16 网段内的 IPv4 可信', () {
      expect(isTrustedWebHost('202.119.0.0'), isTrue);
      expect(isTrustedWebHost('202.119.83.14'), isTrue);
      expect(isTrustedWebHost('202.119.255.255'), isTrue);
    });

    test('仿冒域名、站外域名与其它网段不可信', () {
      expect(isTrustedWebHost('example.com'), isFalse);
      expect(isTrustedWebHost('weo.asia'), isFalse);
      expect(isTrustedWebHost('evilnjust.store'), isFalse);
      expect(isTrustedWebHost('njust.store.evil.com'), isFalse);
      expect(isTrustedWebHost('njust.edu.cn.evil.com'), isFalse);
      expect(isTrustedWebHost('202.118.83.14'), isFalse);
      expect(isTrustedWebHost('202.119.83.14.evil.com'), isFalse);
      expect(isTrustedWebHost('202.119.83'), isFalse);
      expect(isTrustedWebHost('202.119.256.1'), isFalse);
      expect(isTrustedWebHost(''), isFalse);
      expect(isTrustedWebHost('   '), isFalse);
    });
  });
}
