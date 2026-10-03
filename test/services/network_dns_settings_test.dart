import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/network_dns.dart';
import 'package:njust_schedule/services/network_dns_io.dart';
import 'package:njust_schedule/services/network_dns_settings.dart';

void main() {
  test('应用偏好后共享解析器的配置随之改变（设置页开关的实际效果）', () {
    final resolver = IoDnsResolver(config: const NetworkDnsConfig());
    networkDnsResolverForTest = resolver;
    addTearDown(
      () => networkDnsResolverForTest = IoDnsResolver(
        config: const NetworkDnsConfig(),
      ),
    );

    expect(networkDnsResolver.config.preferDoh, isFalse);
    expect(networkDnsResolver.config.ipv6Enabled, isTrue);

    applyNetworkDnsPreferences(preferDoh: true, ipv6Enabled: false);

    expect(networkDnsResolver.config.preferDoh, isTrue);
    expect(networkDnsResolver.config.ipv6Enabled, isFalse);
  });

  test('改配置会清空解析缓存（开关切换后下一次请求按新偏好解析）', () async {
    final resolver = IoDnsResolver(
      config: const NetworkDnsConfig(systemCacheSeconds: 600),
      systemLookup: (host, {required ipv6Enabled}) async => const <DnsAnswer>[
        DnsAnswer(address: '1.1.1.1', isIpv6: false, ttlSeconds: 0),
      ],
    );
    networkDnsResolverForTest = resolver;
    addTearDown(
      () => networkDnsResolverForTest = IoDnsResolver(
        config: const NetworkDnsConfig(),
      ),
    );

    await resolver.resolve('h.example');

    var systemCalls = 0;
    networkDnsResolverForTest = IoDnsResolver(
      config: const NetworkDnsConfig(systemCacheSeconds: 600),
      systemLookup: (host, {required ipv6Enabled}) async {
        systemCalls++;
        return const <DnsAnswer>[
          DnsAnswer(address: '1.1.1.1', isIpv6: false, ttlSeconds: 0),
        ];
      },
    );
    await networkDnsResolver.resolve('h.example');
    expect(systemCalls, 1);
    await networkDnsResolver.resolve('h.example');
    expect(systemCalls, 1, reason: '缓存生效');

    applyNetworkDnsPreferences(preferDoh: true, ipv6Enabled: false);
    await networkDnsResolver.resolve('h.example');
    expect(systemCalls, 2, reason: '改配置后缓存被清空');
  });

  test('copyWith 只覆盖传入字段', () {
    const original = NetworkDnsConfig(
      preferDoh: false,
      ipv6Enabled: true,
      dohCacheSeconds: 60,
      perIpConnectTimeout: Duration(seconds: 5),
    );

    final copy = original.copyWith(preferDoh: true, ipv6Enabled: false);
    expect(copy.preferDoh, isTrue);
    expect(copy.ipv6Enabled, isFalse);
    expect(copy.dohCacheSeconds, 60);
    expect(copy.perIpConnectTimeout, const Duration(seconds: 5));
  });
}
