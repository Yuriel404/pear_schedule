import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/trusted_resources.dart';

void main() {
  group('可信资源清单', () {
    final entries = [
      for (final group in trustedResourceGroups) ...group.entries,
    ];

    test('每一条都落在学校域名、校内 IP 或梨课程域名范围内', () {
      final schoolIp = RegExp(r'^202\.119\.\d{1,3}\.\d{1,3}(:\d+)?$');
      for (final entry in entries) {
        final host = entry.host;
        final allowed =
            host == '*.njust.edu.cn' ||
            host.endsWith('.njust.store') ||
            host == 'njust.store' ||
            schoolIp.hasMatch(host);
        expect(allowed, isTrue, reason: '不属于可信范围：$host');
      }
    });

    test('主机名不重复，用途说明不为空', () {
      final hosts = entries.map((entry) => entry.host).toList();
      expect(hosts.toSet().length, hosts.length);
      for (final entry in entries) {
        expect(entry.description.trim(), isNotEmpty, reason: entry.host);
      }
    });

    test('包含学校域名、梨课程域名与系统用到的校内 IP', () {
      final hosts = entries.map((entry) => entry.host).toSet();
      expect(hosts, contains('*.njust.edu.cn'));
      expect(hosts, contains('njust.store'));
      expect(
        hosts.where((host) => host.startsWith('202.119.')),
        containsAll([
          '202.119.81.112:8080',
          '202.119.83.8',
          '202.119.83.14:8080',
          '202.119.83.29',
          '202.119.83.31:8080',
          '202.119.85.137:8080',
          '202.119.85.152:82',
        ]),
      );
    });
  });
}
