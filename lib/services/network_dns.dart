/// DNS 解析与连接选路的数据类型与纯逻辑。
///
/// 这一层刻意不 import `dart:io`：解析、排序、TTL 计算都能离线单测，
/// 真正碰 socket 的部分在 [network_socket_factory_io.dart]（仅 `dart:io` 平台）。
library;

/// 一次解析的来源。
enum DnsSource {
  /// 系统解析（getaddrinfo）：校园网内会给出内网 IP，优先级默认更高。
  system,

  /// DoH（DNS over HTTPS）：系统解析失败/超时，或用户显式要求 DoH 优先时使用。
  doh,
}

/// 单条解析结果。
class DnsAnswer {
  const DnsAnswer({
    required this.address,
    required this.isIpv6,
    required this.ttlSeconds,
  });

  final String address;
  final bool isIpv6;

  /// DNS 返回的 TTL（秒）；系统解析拿不到时为 0，由配置给出兜底缓存时长。
  final int ttlSeconds;
}

/// 一次完整解析的结果（含来源与过期时间）。
class DnsResolution {
  DnsResolution({
    required this.host,
    required this.source,
    required this.answers,
    required int ttlSeconds,
    required DateTime now,
  }) : expiresAt = now.add(Duration(seconds: ttlSeconds));

  final String host;
  final DnsSource source;
  final List<DnsAnswer> answers;
  final DateTime expiresAt;

  bool isValidAt(DateTime now) => now.isBefore(expiresAt);

  /// 可用地址（按 [ipv6Enabled] 决定是否保留 IPv6）。
  List<String> addresses({required bool ipv6Enabled}) => [
    for (final answer in answers)
      if (ipv6Enabled || !answer.isIpv6) answer.address,
  ];
}

/// 解析与连接参数。
///
/// 默认值即可工作；需要调整时改 `assets/runtime_config.json` 的 `network` 段
/// （读取失败一律退回这里的默认值，绝不因配置问题导致连不上网）。
class NetworkDnsConfig {
  const NetworkDnsConfig({
    this.preferDoh = false,
    this.ipv6Enabled = true,
    this.systemCacheSeconds = 60,
    this.dohCacheSeconds = 60,
    this.maxCacheSeconds = 600,
    this.dohTimeout = const Duration(seconds: 2),
    this.perIpConnectTimeout = const Duration(seconds: 5),
    this.raceDelay = const Duration(milliseconds: 250),
    this.breakerCooldown = const Duration(seconds: 45),
    this.maxParallelAttempts = 4,
    this.dohEndpoints = _defaultDohEndpoints,
  });

  /// DoH 是否作为**首选**来源。
  ///
  /// 默认 false（系统解析优先）：校园网里系统解析能给出内网 IP，比公网 DoH
  /// 更准；只有当系统 DNS 被污染/失败时才用 DoH。确需「DoH 优先」时打开。
  final bool preferDoh;

  /// 是否使用 IPv6 地址。个别用户网络 IPv6 半通（宣告了 v6 但没有出口），
  /// 关掉后只走 IPv4，给一个确定性的兜底。
  final bool ipv6Enabled;

  /// 系统解析结果的缓存时长——`dart:io` 的 lookup 不返回 TTL，只能自己定。
  final int systemCacheSeconds;

  /// DoH 结果的缓存**上限**（秒）。
  ///
  /// DoH 响应自带真实 TTL，这里再压一道上限：缓存越短，服务器换 IP 后的
  /// 陈旧窗口越小（真正的兜底是「连接失败即作废缓存」，见 IoDnsResolver）。
  /// 设为 0 表示**完全不缓存** DoH 结果，每次都问一次 DoH。
  final int dohCacheSeconds;
  final int maxCacheSeconds;
  final Duration dohTimeout;

  /// 单 IP 的 TCP 连接超时。这是「黑洞 IP 拖死整个请求」的正面解法：
  /// 每个 IP 独立计时，不再共享整体 connectionTimeout。
  final Duration perIpConnectTimeout;

  /// 竞速间隔：首选 IP 迟迟连不上时，隔多久并发发起下一个（RFC 8305 风格）。
  final Duration raceDelay;

  /// 失败 IP 的冷却时长。
  final Duration breakerCooldown;
  final int maxParallelAttempts;

  /// DoH 端点（`{host}` / `{type}` 占位）。均为主流国内公共 DNS：
  /// 阿里云公共 DNS（IP 直连与域名两个入口）、DNSPod 公共 DNS，逐个降级。
  final List<String> dohEndpoints;

  static const _defaultDohEndpoints = <String>[
    'https://223.5.5.5/resolve?name={host}&type={type}',
    'https://dns.alidns.com/resolve?name={host}&type={type}',
    'https://doh.pub/dns-query?name={host}&type={type}',
    'https://120.53.53.53/dns-query?name={host}&type={type}',
  ];

  /// 拼出某个 DoH 端点的请求地址。
  Uri dohUri(String endpoint, String host, {required bool ipv6}) => Uri.parse(
    endpoint
        .replaceAll('{host}', Uri.encodeComponent(host))
        .replaceAll('{type}', ipv6 ? 'AAAA' : 'A'),
  );

  /// 复制一份配置，只覆盖传入的字段（供设置页改偏好时使用）。
  NetworkDnsConfig copyWith({
    bool? preferDoh,
    bool? ipv6Enabled,
    int? systemCacheSeconds,
    int? dohCacheSeconds,
    int? maxCacheSeconds,
    Duration? dohTimeout,
    Duration? perIpConnectTimeout,
    Duration? raceDelay,
    Duration? breakerCooldown,
    int? maxParallelAttempts,
    List<String>? dohEndpoints,
  }) {
    return NetworkDnsConfig(
      preferDoh: preferDoh ?? this.preferDoh,
      ipv6Enabled: ipv6Enabled ?? this.ipv6Enabled,
      systemCacheSeconds: systemCacheSeconds ?? this.systemCacheSeconds,
      dohCacheSeconds: dohCacheSeconds ?? this.dohCacheSeconds,
      maxCacheSeconds: maxCacheSeconds ?? this.maxCacheSeconds,
      dohTimeout: dohTimeout ?? this.dohTimeout,
      perIpConnectTimeout: perIpConnectTimeout ?? this.perIpConnectTimeout,
      raceDelay: raceDelay ?? this.raceDelay,
      breakerCooldown: breakerCooldown ?? this.breakerCooldown,
      maxParallelAttempts: maxParallelAttempts ?? this.maxParallelAttempts,
      dohEndpoints: dohEndpoints ?? this.dohEndpoints,
    );
  }

  /// 缓存时长（秒），0 表示不缓存。
  ///
  /// DoH：取「响应 TTL 与 [dohCacheSeconds] 的较小值」，绝不超过上限；
  /// 拿不到 TTL 时也不缓存——宁可多问一次，也不冒险用过期地址。
  /// 系统解析：没有 TTL，直接用 [systemCacheSeconds]。
  int cacheSecondsFor(List<DnsAnswer> answers, DnsSource source) {
    final cap = source == DnsSource.doh ? dohCacheSeconds : systemCacheSeconds;
    if (cap <= 0) return 0;
    if (source == DnsSource.system) return cap;

    final ttl = answers
        .map((answer) => answer.ttlSeconds)
        .where((value) => value > 0)
        .fold<int>(cap, (min, value) => value < min ? value : min);
    return ttl > maxCacheSeconds ? maxCacheSeconds : ttl;
  }
}

final RegExp _ipv4Pattern = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

/// 解析 DNS-over-HTTPS 的 JSON 响应（RFC 8427 application/dns-json，
/// 阿里云与 DNSPod 都用这个格式）。
///
/// 只收 A(1) / AAAA(28)，其余类型（CNAME 等）丢弃——它们不是可直接连接的
/// 地址。任何异常形态都返回空列表，由调用方降级到下一个来源。
List<DnsAnswer> parseDnsJsonAnswers(Object? decoded) {
  if (decoded is! Map<String, dynamic>) return const <DnsAnswer>[];
  // Status 非 0 表示域名不存在或服务端拒绝，不能当作「解析成功但没结果」。
  final status = (decoded['Status'] as num?)?.toInt();
  if (status != null && status != 0) return const <DnsAnswer>[];

  final answers = decoded['Answer'];
  if (answers is! List) return const <DnsAnswer>[];

  final result = <DnsAnswer>[];
  final seen = <String>{};
  for (final item in answers) {
    if (item is! Map) continue;
    final type = (item['type'] as num?)?.toInt();
    if (type != 1 && type != 28) continue;
    final raw = item['data']?.toString().trim() ?? '';
    if (raw.isEmpty) continue;
    // 某些服务端在末尾带一个点（FQDN 写法），去掉再判断形态。
    final address = raw.endsWith('.') ? raw.substring(0, raw.length - 1) : raw;
    final isIpv6 = type == 28;
    if (!isIpv6 && !_ipv4Pattern.hasMatch(address)) continue;
    if (isIpv6 && !address.contains(':')) continue;
    if (!seen.add(address)) continue;
    result.add(
      DnsAnswer(
        address: address,
        isIpv6: isIpv6,
        ttlSeconds: (item['TTL'] as num?)?.toInt() ?? 0,
      ),
    );
  }
  return result;
}

/// 连接尝试顺序：**择优**排序。
///
/// 顺序规则：未熔断的才参与 → 上次成功过的优先（连接保持性更好）→
/// 其余按历史握手耗时升序（多 IP 线路质量不同，快的先试）。
List<String> orderAddresses({
  required Iterable<String> candidates,
  required Map<String, DateTime> breakerUntil,
  required Map<String, int> rttMillis,
  required String? lastGood,
  required DateTime now,
}) {
  const unknownRtt = 1 << 30;
  final usable = <String>[
    for (final ip in candidates)
      if (_breakerClosed(breakerUntil[ip], now)) ip,
  ];
  usable.sort((a, b) {
    final goodA = lastGood == a ? 0 : 1;
    final goodB = lastGood == b ? 0 : 1;
    if (goodA != goodB) return goodA.compareTo(goodB);
    final rttA = rttMillis[a] ?? unknownRtt;
    final rttB = rttMillis[b] ?? unknownRtt;
    return rttA.compareTo(rttB);
  });
  return usable;
}

bool _breakerClosed(DateTime? until, DateTime now) =>
    until == null || !now.isBefore(until);
