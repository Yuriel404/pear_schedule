import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// WebVPN 代理链接转换。
///
/// 南理工的 WebVPN（`webvpn.njust.edu.cn`）是网瑞达那套实现：把
/// `host:port` 用 AES-128-CFB 加密后以十六进制拼进路径，
/// 形如 `https://webvpn.njust.edu.cn/https/<hex>/<path>`。
/// 密钥与 IV 均为公开默认值 `wrdvpnisthebest!`，与
/// `lcandy2/webvpn-converter` 里 `data/webvpn.json` 的配置一致。
class WebVpnService {
  const WebVpnService._();

  static const String host = 'webvpn.njust.edu.cn';
  static const String homeUrl = 'https://$host/';
  static const String homeOrigin = 'https://$host';
  static const String idsHost = 'ids.njust.edu.cn';

  static const String _cryptoKey = 'wrdvpnisthebest!';
  static const String _cryptoIv = 'wrdvpnisthebest!';

  /// 路径里的固定前缀：密钥本身的十六进制（`wrdvpnisthebest!`）。
  ///
  /// 用真实链接反推确认过：`/https/7772...7421` + 密文，两段拼起来才是完整的
  /// 加密段；只发密文会被服务端判为非法。
  static const String _keyHex = '77726476706e69737468656265737421';

  /// 输入既可以是完整 URL，也可以只写域名（如 `jw.njust.edu.cn`）。
  ///
  /// 返回 null 表示无法识别成合法地址，由界面提示用户。
  static Uri? normalize(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return null;
    if (!text.contains('://')) {
      text = 'https://$text';
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty || !uri.host.contains('.')) {
      return null;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  /// 处理 WebVPN 登录过程中的跳转。
  ///
  /// 学校当前会把 `webvpn/login` 跳到 `http://ids.njust.edu.cn/...`。CAS 的
  /// 登录 Cookie 只在 HTTPS 下发送，若照常跟随 HTTP 跳转，看似拿到了票据，
  /// 实际 WebVPN 门户仍会处于未登录状态。这里只允许在 WebVPN 与 IDS 之间
  /// 跳转，并把 IDS 的 HTTP 地址升级为 HTTPS；其它域名返回 null。
  static Uri? resolveLoginRedirect(Uri current, String location) {
    final next = current.resolve(location.trim());
    if (next.host == idsHost) {
      return next.scheme == 'http'
          ? next.replace(scheme: 'https', port: 443)
          : next;
    }
    if (next.host == host) return next;
    return null;
  }

  /// 主机名对应的路径编码段（含口令前缀）。失败返回空串。
  static String encodeHost(String host) {
    final encrypted = _encryptHex(host);
    if (encrypted.isEmpty) return '';
    return '$_keyHex$encrypted';
  }

  /// 把包装地址还原成目标直连地址；不是本网关的包装地址时返回 null。
  ///
  /// 只用于诊断显示与「CAS 那一跳改直连」：路径前缀里记录了协议与端口，
  /// 主机名需要用同一套 AES-128-CFB 解回来。
  static Uri? unwrap(Uri uri) {
    if (uri.host != host) return null;
    final match = RegExp(
      r'^/(https?)(?:-(\d+))?/([0-9a-fA-F]+)(/.*)?$',
    ).firstMatch(uri.path);
    if (match == null) return null;
    final scheme = match.group(1)!;
    final port = match.group(2);
    final decoded = _decryptHex(match.group(3)!);
    if (decoded == null || decoded.isEmpty) return null;
    var path = match.group(4) ?? '/';
    if (path.isEmpty) path = '/';
    return Uri(
      scheme: scheme,
      host: decoded,
      port: port == null ? null : int.tryParse(port),
      path: path,
      query: uri.hasQuery ? uri.query : null,
    );
  }

  /// 路径里的 hex 段解码：`hex(口令 || 密文)` → 主机名。
  static String? _decryptHex(String encoded) {
    try {
      final raw = _hexToBytes(encoded);
      if (raw.length <= 16) return null;
      final aes = AESEngine()
        ..init(true, KeyParameter(Uint8List.fromList(utf8.encode(_cryptoKey))));
      // CFB128 解密：密钥流由上一段密文生成，首段用 IV。
      var feedback = Uint8List.fromList(utf8.encode(_cryptoIv));
      final output = Uint8List(raw.length - 16);
      final keystream = Uint8List(16);
      var offset = 16;
      while (offset < raw.length) {
        aes.processBlock(feedback, 0, keystream, 0);
        final remaining = raw.length - offset;
        final length = remaining >= 16 ? 16 : remaining;
        final block = Uint8List(16);
        for (var index = 0; index < length; index += 1) {
          block[index] = raw[offset + index] ^ keystream[index];
        }
        output.setRange(offset - 16, offset - 16 + length, block);
        feedback = Uint8List.fromList(
          raw.sublist(offset, offset + length),
        );
        offset += length;
      }
      return utf8.decode(output, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static Uint8List _hexToBytes(String hex) {
    if (hex.length.isOdd) throw const FormatException('hex 长度必须是偶数');
    final bytes = Uint8List(hex.length ~/ 2);
    for (var index = 0; index < bytes.length; index += 1) {
      bytes[index] = int.parse(
        hex.substring(index * 2, index * 2 + 2),
        radix: 16,
      );
    }
    return bytes;
  }

  /// 转成 WebVPN 代理链接；输入非法时返回 null。
  static String? convert(String raw) {
    final uri = normalize(raw);
    if (uri == null) return null;
    final scheme = uri.scheme;
    final defaultPort = scheme == 'https' ? 443 : 80;
    // 只用主机名加密，端口通过 WebVPN 的路径段表达。默认端口使用 `/https/`
    // 或 `/http/`；非默认端口使用 `/http-8080/` 这类形式。课程总库的完整
    // 大纲位于 `202.119.81.112:8080`，不能错误包装成 `/https/`。
    final protocolSegment = uri.port == defaultPort
        ? scheme
        : '$scheme-${uri.port}';
    final encrypted = _encryptHex(uri.host);
    if (encrypted.isEmpty) return null;
    final proxySegment = '$_keyHex$encrypted';
    final path = uri.path.isEmpty ? '/' : uri.path;
    final query = uri.hasQuery ? '?${uri.query}' : '';
    return 'https://$host/$protocolSegment/$proxySegment$path$query';
  }

  /// AES-128-CFB128，与 Java 的 `AES/CFB/NoPadding` 等价。
  ///
  /// 不用 `encrypt` 包（只提供 CFB64，反馈长度不同），也不用
  /// `CFBBlockCipher`（对最后不足 16 字节的段需要额外适配）：这里只用 AES 的
  /// ECB 单块能力自己按 CFB 推进，逻辑与服务端一致且好核对。
  static String _encryptHex(String plain) {
    try {
      final aes = AESEngine()
        ..init(true, KeyParameter(Uint8List.fromList(utf8.encode(_cryptoKey))));
      final input = Uint8List.fromList(utf8.encode(plain));
      final output = Uint8List(input.length);
      // 只用 AES 的 ECB 单块能力，自己按 CFB128 推进：
      // 反馈寄存器初值是 IV，每段密文就是下一段要加密的对象。
      // 这样最后不足 16 字节的段也能正确处理（取密钥流前 n 字节异或）。
      var feedback = Uint8List.fromList(utf8.encode(_cryptoIv));
      final keystream = Uint8List(16);
      var offset = 0;
      while (offset < input.length) {
        aes.processBlock(feedback, 0, keystream, 0);
        final remaining = input.length - offset;
        final length = remaining >= 16 ? 16 : remaining;
        final block = Uint8List(16);
        for (var index = 0; index < length; index += 1) {
          block[index] = input[offset + index] ^ keystream[index];
        }
        output.setRange(offset, offset + length, block);
        feedback = block;
        offset += length;
      }
      final buffer = StringBuffer();
      for (final byte in output) {
        buffer.write(byte.toRadixString(16).padLeft(2, '0'));
      }
      return buffer.toString();
    } catch (_) {
      return '';
    }
  }
}

/// WebVPN 首页上常见的资源入口。
///
/// 完整列表在登录后的 `webvpn.njust.edu.cn` 首页里，且会随学校调整变化；
/// 这里只放稳定的核心服务，其余交给上方的「输入链接」。
class WebVpnEntry {
  const WebVpnEntry({
    required this.group,
    required this.title,
    required this.target,
  });

  /// 分组名，与 WebVPN 首页的分组一致。
  final String group;

  final String title;

  /// 目标地址（会被转换成 WebVPN 代理链接）。
  final String target;
}

const _groupLibrary = '图书馆访问';
const _groupSystems = '校内系统访问';
const _groupSites = '校内网站访问';

/// 服务清单来自 WebVPN 登录后的 `/user/portal_groups` 接口，与首页卡片一致。
///
/// 另加了一条「本科教务」：它不在该接口里，但 `bkjw.njust.edu.cn` 经实测可以
/// 通过 WebVPN 访问（`/njlgdx/indexsso.jsp`），属常用入口，单列于此。
const webVpnEntries = <WebVpnEntry>[
  WebVpnEntry(
    group: _groupLibrary,
    title: '图书馆主页',
    target: 'http://lib.njust.edu.cn',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: '图书馆数据库导航',
    target: 'https://lib.njust.edu.cn/sjk/list.htm',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: '万方',
    target: 'https://www.wanfangdata.com.cn/index.html',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: 'Web of Science',
    target: 'https://webofscience.clarivate.cn/wos/woscc/basic-search',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: 'Springer',
    target: 'https://link.springer.com/',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: 'Wiley',
    target: 'https://onlinelibrary.wiley.com/',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: 'nature',
    target: 'https://www.nature.com/',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: '论文管理系统',
    target: 'http://202.119.83.8/cas-njust/login.jsp',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: '馆藏数字化借阅服务平台',
    target: 'http://202.119.83.31:8080/',
  ),
  WebVpnEntry(
    group: _groupLibrary,
    title: '知网',
    target: 'https://www.cnki.net/',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '本科教务',
    target: 'https://bkjw.njust.edu.cn/njlgdx/',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '智慧理工门户',
    target: 'portal.njust.edu.cn',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '国防特色通识教育平台',
    target: 'http://202.119.85.137:8080/RchzKCSZ',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '财务处主页',
    target: 'http://cwc.njust.edu.cn',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '教务处主页',
    target: 'https://jwc.njust.edu.cn/',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '数学实验中心',
    target: 'http://mathlab.njust.edu.cn',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: 'Moodle系统-计算机学院',
    target: 'https://moodle.njust.edu.cn/moodle/login/index.php',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '难降解化工污水处理工艺仿真系统',
    target: 'http://cwwtp.njust.edu.cn',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '智能化多语种教学与科研平台',
    target: 'https://zglz.njust.edu.cn/',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '大学生创新创业计划管理系统过渡页',
    target: 'http://202.119.85.152:82/',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: '大学生创新创业计划管理系统',
    target: 'https://bqw.njust.edu.cn:81/CXCY/NJUST',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: 'C++课程设计',
    target: 'program.njust.edu.cn',
  ),
  WebVpnEntry(
    group: _groupSystems,
    title: 'chatplus访问',
    target: 'https://chatplus.njust.edu.cn',
  ),
  WebVpnEntry(
    group: _groupSites,
    title: '学院设置',
    target: 'https://www.njust.edu.cn/xysz/list.htm',
  ),
  WebVpnEntry(
    group: _groupSites,
    title: '机构设置',
    target: 'https://www.njust.edu.cn/lyys/list.htm',
  ),
  WebVpnEntry(
    group: _groupSites,
    title: '江阴校区管委会',
    target: 'https://jiangyin.njust.edu.cn/',
  ),
  WebVpnEntry(
    group: _groupSites,
    title: '派出公示',
    target: 'https://gjc.njust.edu.cn/7068/list.psp',
  ),
  WebVpnEntry(
    group: _groupSites,
    title: '回国公示',
    target: 'https://gjc.njust.edu.cn/7070/list.psp',
  ),
];
