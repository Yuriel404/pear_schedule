import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import 'diagnostic_log.dart';
import 'network_dns.dart';

/// 系统解析的函数签名（注入以便离线单测）。
typedef SystemLookup =
    Future<List<DnsAnswer>> Function(String host, {required bool ipv6Enabled});

IoDnsResolver? _networkDnsResolver;

/// 进程内共享的解析器。
///
/// 设置页改网络偏好改的就是它，所以 `NjustSession` 一律复用这个实例，
/// 不能各自 new 一个（否则开关改不到实际发请求的那份）。
IoDnsResolver get networkDnsResolver => _networkDnsResolver ??= IoDnsResolver();

/// 仅供测试注入（替换解析来源）。
@visibleForTesting
set networkDnsResolverForTest(IoDnsResolver value) => _networkDnsResolver = value;

/// 移动 / 桌面端的域名解析：系统解析与 DoH 二选一优先、失败自动降级。
///
/// 只负责「域名 → IP 列表 + 缓存 + 熔断」，不碰 HTTP：连接建立由
/// [network_socket_factory_io.dart] 完成，TLS 与 HTTP 仍在 `HttpClient` 里。
class IoDnsResolver {
  IoDnsResolver({
    http.Client? client,
    DiagnosticLog? diagnostics,
    NetworkDnsConfig? config,
    SystemLookup? systemLookup,
    DateTime Function()? now,
  }) : _client = client,
       _diagnostics = diagnostics,
       _config = config,
       _systemLookup = systemLookup,
       _now = now ?? DateTime.now;

  final http.Client? _client;
  final DiagnosticLog? _diagnostics;
  final SystemLookup? _systemLookup;
  final DateTime Function() _now;

  NetworkDnsConfig? _config;
  NetworkDnsConfig get config => _config ??= const NetworkDnsConfig();

  /// 运行时改配置（未来接设置页开关）。改配置即清空缓存，避免旧结果残留。
  set config(NetworkDnsConfig value) {
    _config = value;
    _cache.clear();
  }

  final Map<String, DnsResolution> _cache = <String, DnsResolution>{};
  final Map<String, DateTime> _breakerUntil = <String, DateTime>{};
  final Map<String, int> _rttMillis = <String, int>{};
  final Map<String, String> _lastGood = <String, String>{};

  bool _configLoaded = false;

  /// 解析 [host]；全部来源都失败时返回空列表（由调用方转成网络失败）。
  Future<List<DnsAnswer>> resolve(String host, {bool? preferDoh}) async {
    if (!_configLoaded) {
      _configLoaded = true;
      // 首次解析时才读配置：此时 Flutter binding 已就绪，读不到就用默认值。
      await loadConfigFromAsset();
    }
    final config = this.config;
    final now = _now();

    final cached = _cache[host];
    if (cached != null && cached.isValidAt(now)) {
      return cached.answers;
    }

    final primary = (preferDoh ?? config.preferDoh)
        ? DnsSource.doh
        : DnsSource.system;
    final fallback = primary == DnsSource.doh
        ? DnsSource.system
        : DnsSource.doh;

    for (final source in <DnsSource>[primary, fallback]) {
      final answers = await _resolveWith(source, host);
      final usable = answers
          .where((answer) => config.ipv6Enabled || !answer.isIpv6)
          .toList();
      if (usable.isEmpty) continue;

      final ttl = config.cacheSecondsFor(usable, source);
      // ttl 为 0 表示这次结果不进缓存（DoH 可配置为不缓存）。
      if (ttl > 0) {
        _cache[host] = DnsResolution(
          host: host,
          source: source,
          answers: usable,
          ttlSeconds: ttl,
          now: _now(),
        );
      }
      _diagnostics?.addAction(
        'DNS 解析',
        detail:
            '$host 来源=${source.name} IP=${usable.map((a) => a.address).join(',')} '
            '${ttl > 0 ? '缓存${ttl}s' : '不缓存'}',
      );
      return usable;
    }

    _diagnostics?.addAction(
      'DNS 解析失败',
      detail: '$host 系统解析与 DoH 均未拿到可用地址',
      isError: true,
    );
    return const <DnsAnswer>[];
  }

  /// 作废某个域名的解析缓存。
  ///
  /// 「服务器换 IP」靠这条兜底：连接失败时立刻作废缓存，下一次请求重新解析，
  /// 不等 TTL 过期——缓存只用来省一次解析，绝不成为唯一的地址来源。
  void invalidate(String host) => _cache.remove(host);

  /// 记录一次成功连接（用于下次择优）。
  void reportSuccess(String host, String address, int rttMillis) {
    _lastGood[host] = address;
    _breakerUntil.remove('$host|$address');
    final previous = _rttMillis[address];
    // 简单滑动平均：既跟得上线路变化，又不被单次抖动带偏。
    _rttMillis[address] = previous == null
        ? rttMillis
        : (previous * 2 + rttMillis) ~/ 3;
  }

  /// 记录一次失败：熔断该 IP，并作废解析缓存（换 IP / 解析被污染都能自愈）。
  void reportFailure(String host, String address) {
    _breakerUntil['$host|$address'] = _now().add(config.breakerCooldown);
    invalidate(host);
  }

  /// 当前可尝试的地址（已按择优规则排序、剔除熔断中的 IP）。
  List<String> candidateAddresses(String host, List<DnsAnswer> answers) {
    final now = _now();
    final breaker = <String, DateTime>{
      for (final entry in _breakerUntil.entries)
        if (entry.key.startsWith('$host|')) entry.key.split('|').last: entry.value,
    };
    return orderAddresses(
      candidates: answers.map((answer) => answer.address),
      breakerUntil: breaker,
      rttMillis: _rttMillis,
      lastGood: _lastGood[host],
      now: now,
    );
  }

  Future<List<DnsAnswer>> _resolveWith(DnsSource source, String host) async {
    try {
      if (source == DnsSource.system) {
        return await (_systemLookup ?? _defaultSystemLookup).call(
          host,
          ipv6Enabled: config.ipv6Enabled,
        );
      }
      return await _resolveDoh(host);
    } catch (error) {
      _diagnostics?.addAction(
        'DNS 解析失败',
        detail: '$host 来源=${source.name}: $error',
        isError: true,
      );
      return const <DnsAnswer>[];
    }
  }

  Future<List<DnsAnswer>> _defaultSystemLookup(
    String host, {
    required bool ipv6Enabled,
  }) async {
    final addresses = await InternetAddress.lookup(
      host,
      type: ipv6Enabled ? InternetAddressType.any : InternetAddressType.IPv4,
    );
    return <DnsAnswer>[
      for (final address in addresses)
        DnsAnswer(
          address: address.address,
          isIpv6: address.type == InternetAddressType.IPv6,
          // 系统解析拿不到 TTL，交给配置的 systemCacheSeconds 兜底。
          ttlSeconds: 0,
        ),
    ];
  }

  Future<List<DnsAnswer>> _resolveDoh(String host) async {
    final config = this.config;
    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    try {
      for (final endpoint in config.dohEndpoints) {
        final answers = <DnsAnswer>[];
        final seen = <String>{};
        for (final ipv6 in <bool>[false, if (config.ipv6Enabled) true]) {
          try {
            final uri = config.dohUri(endpoint, host, ipv6: ipv6);
            final response = await client
                .get(uri, headers: <String, String>{'accept': 'application/dns-json'})
                .timeout(config.dohTimeout);
            if (response.statusCode != 200) continue;
            // A 与 AAAA 两次查询可能返回同一地址（或服务端不区分 type），去重。
            for (final answer in parseDnsJsonAnswers(jsonDecode(response.body))) {
              if (seen.add(answer.address)) answers.add(answer);
            }
          } catch (_) {
            // 单个端点或单个记录类型失败，继续下一个，不中断整条降级链。
          }
        }
        if (answers.isNotEmpty) return answers;
      }
      return const <DnsAnswer>[];
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// 从 `assets/runtime_config.json` 的 `network` 段读取覆盖配置。
  ///
  /// 只在需要时调用一次；读取失败一律用默认值——配置不该成为连不上网的原因。
  Future<NetworkDnsConfig> loadConfigFromAsset() async {
    const paths = <String>[
      'assets/runtime_config.json',
      'assets/assets/runtime_config.json',
    ];
    for (final path in paths) {
      try {
        final raw = await rootBundle.loadString(path);
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final section = data['network'];
        if (section is! Map<String, dynamic>) return config;
        config = NetworkDnsConfig(
          preferDoh: section['preferDoh'] as bool? ?? config.preferDoh,
          ipv6Enabled: section['ipv6Enabled'] as bool? ?? config.ipv6Enabled,
          systemCacheSeconds:
              (section['systemCacheSeconds'] as num?)?.toInt() ??
              config.systemCacheSeconds,
          dohCacheSeconds:
              (section['dohCacheSeconds'] as num?)?.toInt() ??
              config.dohCacheSeconds,
          maxCacheSeconds:
              (section['maxCacheSeconds'] as num?)?.toInt() ??
              config.maxCacheSeconds,
          dohTimeout: Duration(
            milliseconds:
                (section['dohTimeoutMs'] as num?)?.toInt() ??
                config.dohTimeout.inMilliseconds,
          ),
          perIpConnectTimeout: Duration(
            milliseconds:
                (section['perIpConnectTimeoutMs'] as num?)?.toInt() ??
                config.perIpConnectTimeout.inMilliseconds,
          ),
          raceDelay: Duration(
            milliseconds:
                (section['raceDelayMs'] as num?)?.toInt() ??
                config.raceDelay.inMilliseconds,
          ),
          breakerCooldown: Duration(
            seconds:
                (section['breakerCooldownSeconds'] as num?)?.toInt() ??
                config.breakerCooldown.inSeconds,
          ),
          dohEndpoints:
              (section['dohEndpoints'] as List<dynamic>?)
                  ?.map((item) => item.toString())
                  .where((item) => item.contains('{host}'))
                  .toList() ??
              config.dohEndpoints,
        );
        return config;
      } catch (_) {
        // 换个候选路径再试；都不行就用默认值。
      }
    }
    return config;
  }
}
