import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'diagnostic_http_client.dart';
import 'managed_http_client.dart';

import '../models/mentor_directory.dart';
import 'app_user_agent.dart';

/// 抓取或解析失败。消息直接可以展示给用户，页面据此显示可重试的提示。
class MentorDirectoryException implements Exception {
  const MentorDirectoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 研究生院「导师介绍」页面的抓取与解析。
///
/// 页面是学校统一的 WebPlus CMS 输出，结构稳定但排版杂乱（两列学院、单元格
/// 里再套 `span`），所以解析只认一件事：**指向 `DsDir_View.aspx` 的链接**，
/// 链接文字即学院名称。序号、表头、页脚导航全部忽略。
///
/// ## 为什么只抓这一层
///
/// 链接指向的导师名单在 `gsmis.njust.edu.cn`，整站由瑞数动态防护拦截——
/// 非浏览器请求一律返回 412/202，正文是动态生成、每次都不一样的混淆 JS
/// 虚拟机，必须由浏览器内核执行后才会下发真实内容（直连 IP、完整浏览器
/// 请求头、HTTPS 均无效）。纯 HTTP 客户端只能稳定解析这个学院目录；名单本身
/// 由隐藏网页视图通过挑战后取 DOM 再解析，见 `services/mentor_roster_service.dart`。
class MentorDirectoryService {
  MentorDirectoryService({http.Client? client})
    : _client =
          client ??
          managedHttpClient(
            lane: 'content',
            label: '导师目录',
            inner: DiagnosticHttpClient(label: '导师目录'),
          );

  final http.Client _client;

  /// 导师介绍页。学院清单的**唯一**来源。
  static const String listUrl = 'https://gs.njust.edu.cn/dsjs/list.htm';

  /// 识别学院链接的唯一依据。写死在代码里的只是这个路径特征，不是学院名单。
  static const String _collegeLinkMarker = 'DsDir_View.aspx';

  static const Duration _timeout = Duration(seconds: 20);

  /// 拉取并解析学院目录；结果为空视为失败（页面结构变了或被抓到了错误页）。
  Future<List<MentorCollege>> fetch() async {
    late final http.Response response;
    try {
      response = await _client
          .get(
            Uri.parse(listUrl),
            headers: {
              'User-Agent': AppUserAgent.desktop,
              'Accept':
                  'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
              'Accept-Language': 'zh-CN,zh;q=0.9',
            },
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const MentorDirectoryException('请求超时，请检查网络后重试');
    } catch (error) {
      throw MentorDirectoryException('网络请求失败：$error');
    }

    if (response.statusCode != 200) {
      throw MentorDirectoryException('研究生院返回 HTTP ${response.statusCode}');
    }

    final colleges = parseMentorColleges(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (colleges.isEmpty) {
      throw const MentorDirectoryException('页面里没有解析到学院链接');
    }
    return colleges;
  }

  /// 从列表页 HTML 中抽出学院目录。解析失败返回空列表，由调用方决定如何兜底。
  static List<MentorCollege> parseMentorColleges(String html) {
    final document = html_parser.parse(html);
    final base = Uri.parse(listUrl);
    final seen = <String>{};
    final colleges = <MentorCollege>[];

    for (final anchor in document.querySelectorAll('a[href]')) {
      final href = anchor.attributes['href'];
      if (href == null || !href.contains(_collegeLinkMarker)) continue;

      final name = _cleanText(anchor.text);
      if (name.isEmpty) continue;

      final url = _resolveUrl(base, href);
      if (url == null || !seen.add(url)) continue;

      colleges.add(MentorCollege(name: name, url: url));
    }
    return colleges;
  }

  /// 单元格里是 `<span style=...>机械工程学院</span>`，`text` 已经跨标签取全，
  /// 这里只压掉换行与连续空白（含 `&nbsp;` 解析出的不换行空格）。
  static String _cleanText(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// 把链接解析成绝对地址，并把 `http` 统一升级为 `https`。
  ///
  /// 页面里写的是 `http://gsmis...`，该校系统同时监听 443（TLS 握手正常），
  /// 升级后不会被明文代理改写，也不会在 WebView 里触发混合内容告警。
  static String? _resolveUrl(Uri base, String href) {
    try {
      final resolved = base.resolve(href.trim());
      if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
      final normalized = resolved.scheme == 'http'
          ? resolved.replace(scheme: 'https')
          : resolved;
      return normalized.toString();
    } on FormatException {
      return null;
    }
  }
}
