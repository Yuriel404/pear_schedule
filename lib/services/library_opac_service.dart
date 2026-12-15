import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'diagnostic_http_client.dart';
import 'managed_http_client.dart';

import '../models/library_book.dart';

/// 高级检索接口**明确报错**时抛出。
///
/// 与网络异常分开处理：`{"err":true,"errMsg":...}` 说明服务端的检索索引本身
/// 有问题（实测 2026-11-17 返回 `this IndexWriter is closed`），这时页面要
/// **自动降级**到老的 `openlink.php` 通道，而不是显示「没有找到」。
class LibrarySearchFailure implements Exception {
  const LibrarySearchFailure(this.message);

  /// 服务端原文，直接展示给用户，方便报修时对得上。
  final String message;

  @override
  String toString() => message;
}

/// 图书馆 OPAC（`202.119.83.14:8080/uopac`）的检索与馆藏查询。
///
/// 接口细节与全部实测结论见 `docs/图书馆接口.md`，这里只写代码里不写就会
/// 再踩一遍的三件事：
///
/// 1. 「任意词」的 `fieldCode` 是**空串**，传 `any` 服务端返回空响应；
/// 2. 馆藏接口的 `marc_no` 要**原样**拼进 query，编码成 `%2B` 反而查不到；
/// 3. 馆藏返回的是 HTML 表格片段，不是 JSON。
class LibraryOpacService {
  LibraryOpacService({http.Client? client})
    : _client =
          client ??
          managedHttpClient(
            lane: 'schoolService',
            label: '图书馆检索',
            inner: DiagnosticHttpClient(label: '图书馆检索'),
          );

  final http.Client _client;

  static const String baseUrl = 'http://202.119.83.14:8080/uopac/opac/';

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

  /// 可检索字段（`ajax_adv_info.php` 的 `searchFieldsList`）。
  ///
  /// 选项会随学校配置变化，界面若要长期跟着变，应改成运行时抓配置；这里只把
  /// 实测的九项做成常量，够用且不必每次都多打一次请求。
  static const List<(String, String)> searchFields = [
    ('', '任意词'),
    ('02', '题名'),
    ('03', '责任者'),
    ('04', '主题词'),
    ('05', 'ISBN'),
    ('07', '分类号'),
    ('08', '索书号'),
    ('09', '出版社'),
    ('10', '丛书名'),
  ];

  static const List<(String, String)> sortOptions = [
    ('relevance', '相关度'),
    ('cataDate', '入藏日期'),
    ('title', '题名'),
    ('author', '责任者'),
    ('pubYear', '出版日期'),
  ];

  /// 校区 → 该校区所有馆藏地代码（`ajax_adv_info.php` 的 `deptLocationList`）。
  ///
  /// 服务端没有「校区」这一级分面，只有「馆藏地」（`locationFacet`），所以
  /// 「只看江阴」= 把江阴的九个阅览室代码一次性塞进 `filters`。
  /// 实测 `数据结构`：南京两室 614 条，江阴 0 条（江阴确实没有这本书）。
  static const List<String> nanjingLocations = [
    'xg301',
    'xg302',
    'xg303',
    'xg304',
    'xg401',
    'xg404',
    'xg501',
    'xg503',
    'xg504',
    'xg602',
    'xg702',
    'xky01',
    'xwlw ',
    'xggjs',
    'xgww1',
    'xg601',
    'xg201',
    'xg604',
    'xg703',
    'mi104',
    'mi106',
    'mi110',
    'mi111',
    'mi112',
    'mi113',
    'mi114',
    'xg118',
    'xky02',
    'xg5-2',
    'xg5-1',
    'xg7-1',
    'xg2-1',
    'xg-5 ',
    'zhis ',
    'qcsj ',
    'xxzt ',
    '00002',
    'mi105',
    'mi107',
    'wy209',
    'xglxs',
    'xzzwk',
    '716-1',
  ];

  static const List<String> jiangyinLocations = [
    'zyzj ',
    'bs-1 ',
    'bs-2 ',
    'jyxs ',
    'zykj ',
    'bs-3 ',
    'bs-4 ',
    'bs-5 ',
    'bs-6 ',
  ];

  /// 检索时的校区范围。`all` 不带过滤。
  static const List<(String, String)> campusOptions = [
    ('all', '全部校区'),
    ('nj', '南京校区'),
    ('jy', '江阴校区'),
  ];

  /// 降级通道的字段映射：高级检索的 `fieldCode` → `openlink.php` 的参数名。
  ///
  /// 老通道**没有「任意词」这一项**（它的下拉里只有题名/责任者/…），所以
  /// `''` 只能落到题名上；这一点必须在界面上说清楚，不能让人以为还是全文检索。
  static const Map<String, String> legacyFieldParams = {
    '': 'title',
    '02': 'title',
    '03': 'author',
    '04': 'keyword',
    '05': 'isbn',
    '07': 'coden',
    '08': 'callno',
    '09': 'publisher',
    '10': 'series',
  };

  /// 降级通道的排序映射。老通道只有这六种，**没有相关度**，`relevance` 退化为
  /// 入藏日期倒序（它的默认排序）。
  static const Map<String, String> legacySortParams = {
    'relevance': 'CATA_DATE',
    'cataDate': 'CATA_DATE',
    'title': 'M_TITLE',
    'author': 'M_AUTHOR',
    'pubYear': 'M_PUB_YEAR',
  };

  /// 降级通道的校区参数（`search_more.php` 的 `dept`，实测 00/06 分别对应
  /// 南京 1032 条、江阴 353 条；`b` 那个参数是无效的，别用）。
  static const Map<String, String> legacyCampusParams = {
    'all': 'ALL',
    'nj': '00',
    'jy': '06',
  };

  String? _cookie;
  bool _sessionReady = false;

  void close() => _client.close();

  /// 建一次会话拿 `PHPSESSID`；实测不带也能查，带上更贴近浏览器行为。
  ///
  /// 只有真正拿到响应才置 [_sessionReady]：原来在发请求**之前**就置位，
  /// 一次失败会让这个实例在生命周期内再也不重试（同样是"把本地状态当成
  /// 已就绪"的失效模式）。
  Future<void> _ensureSession() async {
    if (_sessionReady) return;
    try {
      final response = await _client.get(
        Uri.parse('${baseUrl}search_adv.php'),
        headers: {'User-Agent': _userAgent},
      );
      final cookies = response.headers['set-cookie'];
      if (cookies != null && cookies.isNotEmpty) {
        _cookie = cookies.split(';').first.trim();
      }
      _sessionReady = true;
    } catch (_) {
      // 拿不到会话不影响检索（实测可以匿名查），失败就不置位、下次再试。
      _sessionReady = false;
    }
  }

  Map<String, String> _headers({bool json = false}) => {
    'User-Agent': _userAgent,
    'Referer': '${baseUrl}search_adv.php',
    if (json) 'Content-Type': 'application/json',
    'Cookie': ?_cookie,
  };

  /// 按关键词检索；[page] 从 1 开始。
  Future<LibrarySearchResult> search({
    required String keyword,
    String fieldCode = '',
    int page = 1,
    int pageSize = 20,
    String sortField = 'relevance',
    String sortType = 'desc',
    String campus = 'all',
  }) async {
    final key = keyword.trim();
    if (key.isEmpty) return LibrarySearchResult.empty;
    await _ensureSession();
    final body = jsonEncode({
      'searchWords': [
        {
          'fieldList': [
            {'fieldCode': fieldCode, 'fieldValue': key},
          ],
        },
      ],
      'filters': <Object>[],
      // 校区筛选走 `unionFilters` + `locationUnionFacet`（**并集**语义）：
      // 同一分面放在 `filters` 里是 AND（一本书要同时在这几个阅览室），放这里
      // 才是「任意一间有就行」。实测「数据结构」：江阴 410、南京 1121。
      'unionFilters': <Object>[
        if (campus == 'nj' || campus == 'jy')
          {
            'fieldName': 'locationUnionFacet',
            'values': campus == 'nj' ? nanjingLocations : jiangyinLocations,
          },
      ],
      'limiter': <Object>[],
      'sortField': sortField,
      'sortType': sortType,
      'pageSize': pageSize,
      'pageCount': page < 1 ? 1 : page,
      'locale': 'zh_CN',
      'first': true,
    });
    final response = await _client.post(
      Uri.parse('${baseUrl}ajax_search_adv.php'),
      headers: _headers(json: true),
      body: utf8.encode(body),
    );
    if (response.statusCode != 200) {
      throw Exception('图书馆检索失败（HTTP ${response.statusCode}）');
    }
    if (response.bodyBytes.isEmpty) {
      // 服务端对不认识的参数组合就是「200 + 空响应」，不报错也不解释。
      throw Exception('图书馆检索没有返回内容，请稍后重试');
    }
    final text = utf8.decode(response.bodyBytes);
    // 服务端报错时也是 HTTP 200，只有 JSON 里的 `err` 才是真话。不先拦下来，
    // 下面的解析会把它当成「0 条命中」，界面就变成「没有找到」——那是谎报。
    final failure = parseSearchError(text);
    if (failure != null) throw LibrarySearchFailure(failure);
    return parseSearchResponse(text);
  }

  /// 老检索通道（`openlink.php`）：服务端渲染 HTML，和 [search] 是两套实现。
  ///
  /// 高级检索走 `ajax_search_adv.php`（Lucene 索引），2026-11-17 起该索引挂掉
  /// （返回 `this IndexWriter is closed`），而这条老链路仍然可用，所以拿它兜底。
  /// 参数取值来自 `search_more.php` 的表单，**直连即可，不要套 WebVPN**。
  ///
  /// 能力边界（实测）：支持多字段 AND、校区、排序、翻页；**没有**相关度排序、
  /// 没有分面；结果集过大时服务端会在渲染中途断流（如责任者=王 7 万条）。
  Future<LibrarySearchResult> searchLegacy({
    required String keyword,
    String fieldCode = '',
    int page = 1,
    int pageSize = 20,
    String sortField = 'relevance',
    String campus = 'all',
  }) async {
    final key = keyword.trim();
    if (key.isEmpty) return LibrarySearchResult.empty;
    await _ensureSession();
    final sort = legacySortParams[sortField] ?? 'CATA_DATE';
    final uri = Uri.parse('${baseUrl}openlink.php').replace(
      queryParameters: {
        legacyFieldParams[fieldCode] ?? 'title': key,
        'd': 'ALL',
        'lc': 'ALL',
        'pn': '$pageSize',
        'o': sort,
        'da': sort == 'CATA_DATE' || sort == 'M_PUB_YEAR' ? 'desc' : 'asc',
        'dept': legacyCampusParams[campus] ?? 'ALL',
        'i': 'l',
        'e': 'on',
        if (page > 1) 'page': '$page',
      },
    );
    final response = await _client.get(uri, headers: _headers());
    if (response.statusCode != 200) {
      throw Exception('基础检索失败（HTTP ${response.statusCode}）');
    }
    return parseLegacySearchHtml(utf8.decode(response.bodyBytes));
  }

  /// 某本书的馆藏（哪个校区、哪个阅览室、能不能借）。
  Future<List<LibraryHolding>> holdings(String marcRecNo) async {
    if (marcRecNo.trim().isEmpty) return const [];
    await _ensureSession();
    // 原样拼接：这个值里可能含 `+`，编码成 %2B 会查不到任何馆藏。
    final response = await _client.get(
      Uri.parse('${baseUrl}ajax_item.php?marc_no=$marcRecNo'),
      headers: _headers(),
    );
    if (response.statusCode != 200) {
      throw Exception('馆藏查询失败（HTTP ${response.statusCode}）');
    }
    return parseHoldingsHtml(utf8.decode(response.bodyBytes));
  }

  /// 解析检索响应：`{total, cost, content[]}`，`content` 为空表示没命中。
  @visibleForTesting
  static LibrarySearchResult parseSearchResponse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return LibrarySearchResult.empty;
    final list = decoded['content'];
    final books = <LibraryBook>[
      if (list is List)
        for (final item in list)
          if (item is Map<String, dynamic>) LibraryBook.fromJson(item),
    ];
    final total =
        int.tryParse(decoded['total']?.toString() ?? '') ?? books.length;
    return LibrarySearchResult(total: total, books: books);
  }

  /// 取出服务端的错误文案；正常响应返回 null。
  ///
  /// 实测故障时的响应长这样（HTTP 仍是 200）：
  /// `{"err":true,"errMsg":"检索失败，this IndexWriter is closed"}`。
  @visibleForTesting
  static String? parseSearchError(String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      return null;
    }
    if (decoded is! Map || decoded['err'] != true) return null;
    final message = decoded['errMsg']?.toString().trim() ?? '';
    return message.isEmpty ? '图书馆检索服务返回了错误' : message;
  }

  /// 解析降级通道（`openlink.php`）的结果页。
  ///
  /// 每个条目形如：
  /// ```html
  /// <li class="book_list_info">
  ///   <h3><span>中文图书</span><a href="item.php?marc_no=...">1.书名</a> 索书号</h3>
  ///   <p><span>馆藏复本：3 <br> 可借复本：3</span> 责任者 <br /> 出版社 2026 <br /> ...</p>
  /// </li>
  /// ```
  /// 正文里的中文是十六进制实体（`&#x0032;`），交给 html 包的 `.text` 解码。
  @visibleForTesting
  static LibrarySearchResult parseLegacySearchHtml(String html) {
    final document = html_parser.parse(html);
    final books = <LibraryBook>[];
    for (final item in document.querySelectorAll('li.book_list_info')) {
      final link = item.querySelector('h3 a');
      final href = link?.attributes['href'] ?? '';
      final index = href.indexOf('marc_no=');
      // 电子书刊等条目没有 marc_no，取不到馆藏，直接跳过。
      if (index < 0) continue;
      final marcNo = href.substring(index + 'marc_no='.length).split('&').first;
      final title = _stripOrdinal(_clean(link?.text ?? ''));
      if (title.isEmpty || marcNo.isEmpty) continue;

      final docType = _clean(item.querySelector('h3 span')?.text ?? '');
      var rest = _clean(item.querySelector('h3')?.text ?? '');
      for (final part in [docType, link?.text ?? '']) {
        if (part.isNotEmpty) rest = rest.replaceFirst(part, '');
      }
      final copiesText = _clean(item.querySelector('p span')?.text ?? '');
      final lines = _paragraphLines(item.querySelector('p'));
      final (publisher, pubYear) = _splitPublisherYear(
        lines.length > 1 ? lines[1] : '',
      );
      books.add(
        LibraryBook(
          title: title,
          author: lines.isNotEmpty ? lines.first : '',
          publisher: publisher,
          pubYear: pubYear,
          // 降级通道不返回 ISBN，留空即可（界面本来就按需显示）。
          isbn: '',
          callNo: _clean(rest),
          docTypeName: docType,
          marcRecNo: marcNo,
          copies: _firstInt(RegExp(r'馆藏复本[：:]\s*(\d+)'), copiesText),
        ),
      );
    }
    // 总数在分页链接里：`...&count=1057&page=2`；0 条命中时没有这个参数。
    final count = RegExp(r'count=(\d+)').firstMatch(html);
    final total = int.tryParse(count?.group(1) ?? '') ?? books.length;
    // 服务端渲染中途断流时页面没有 </html>，条目区通常还没输出，解析出来是空，
    // 这时必须报错而不是显示「没有找到」。
    if (books.isEmpty && !html.contains('</html>')) {
      throw const LibrarySearchFailure('基础检索返回的页面不完整（图书馆服务端渲染中断），请稍后重试');
    }
    return LibrarySearchResult(total: total, books: books, degraded: true);
  }

  /// 把 `<p>` 按 `<br>` 拆成几行：第一行责任者，第二行「出版社 年份」。
  static List<String> _paragraphLines(dom.Element? paragraph) {
    if (paragraph == null) return const [];
    final lines = <String>[];
    final buffer = StringBuffer();
    void flush() {
      final text = _clean(buffer.toString());
      if (text.isNotEmpty) lines.add(text);
      buffer.clear();
    }

    for (final node in paragraph.nodes) {
      if (node is dom.Element) {
        final name = node.localName;
        if (name == 'br') {
          flush();
          continue;
        }
        // 复本数（span）、评分图标与「馆藏」链接都不属于作者/出版社那两行。
        if (name == 'span' || name == 'img' || name == 'a') continue;
        buffer.write(node.text);
      } else {
        buffer.write(node.text);
      }
    }
    flush();
    return lines;
  }

  /// 「电子工业出版社 2026」→ (`电子工业出版社`, `2026`)。
  ///
  /// 出版年有时带月份（实测「武汉大学出版社 2026.08」），所以年份那一项要允许
  /// `2026.08` / `2026-8` / `2026年8月` 这些写法。
  static (String, String) _splitPublisherYear(String line) {
    final parts = line
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final yearPattern = RegExp(r'^\d{4}(?:[.\-/年]\d{1,2}月?)?$');
    if (parts.isNotEmpty && yearPattern.hasMatch(parts.last)) {
      return (parts.take(parts.length - 1).join(' '), parts.last);
    }
    return (line, '');
  }

  /// 去掉结果条目前的序号（`1.书名`、`21.书名`）。
  static String _stripOrdinal(String text) =>
      text.replaceFirst(RegExp(r'^\d+[.．、]\s*'), '');

  static int _firstInt(RegExp pattern, String text) =>
      int.tryParse(pattern.firstMatch(text)?.group(1) ?? '') ?? 0;

  /// 解析馆藏表格：首行是表头（首列「索书号」），其余每行一条复本。
  @visibleForTesting
  static List<LibraryHolding> parseHoldingsHtml(String html) {
    final document = html_parser.parse(html);
    final table =
        document.querySelector('#item') ?? document.querySelector('table');
    if (table == null) return const [];
    final holdings = <LibraryHolding>[];
    for (final row in table.querySelectorAll('tr')) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 5) continue;
      String text(int index) => _clean(cells[index].text);
      final callNo = text(0);
      // 表头行：首列是「索书号」，没有条码号。
      if (callNo == '索书号' || callNo.isEmpty) continue;
      holdings.add(
        LibraryHolding(
          callNo: callNo,
          barcode: text(1),
          volume: text(2),
          location: text(3),
          status: text(4),
        ),
      );
    }
    return holdings;
  }

  /// 首页的三个榜单（没有关键词时展示）。
  ///
  /// 实测：`ajax_top_lend_shelf.php` 是 HTML 列表、`ajax_topkeywords_js_adv.php`
  /// 是 wordcloud2 的脚本（词表在 `list: [ ['词', 权重, 'url'], ... ]` 里）。
  /// `ajax_topten_adv.php`（热门图书）直接请求永远是空，数据在服务端模板里，
  /// 不在这里取。
  /// 榜单结果按进程缓存的时长：热门词一天也变不了几回，重复进页面不该再等。
  static const Duration _hotCacheTtl = Duration(minutes: 10);
  static List<String>? _cachedKeywords;
  static List<LibraryHotBook>? _cachedLendBooks;
  static DateTime? _cachedAt;

  static bool get _hotCacheFresh =>
      _cachedAt != null && DateTime.now().difference(_cachedAt!) < _hotCacheTtl;

  /// 热门检索词。**实测不需要 Cookie**，所以不走 [_ensureSession]：
  /// 那次请求要下 52KB 的 `search_adv.php`，白等半秒。
  Future<List<String>> fetchHotKeywords({bool refresh = false}) async {
    if (!refresh && _hotCacheFresh && _cachedKeywords != null) {
      return _cachedKeywords!;
    }
    final body = await _getText('ajax_topkeywords_js_adv.php');
    final words = parseKeywordCloud(body);
    if (words.isNotEmpty) {
      _cachedKeywords = words;
      _cachedAt = DateTime.now();
    }
    return words;
  }

  /// 热门借阅。这个接口服务端要跑聚合，实测 **1.6 秒**（另一个榜只要 0.26 秒），
  /// 所以页面必须分开渲染：先出快的那份，别等它。
  Future<List<LibraryHotBook>> fetchHotLendBooks({bool refresh = false}) async {
    if (!refresh && _hotCacheFresh && _cachedLendBooks != null) {
      return _cachedLendBooks!;
    }
    final body = await _getText('ajax_top_lend_shelf.php');
    final books = parseLendShelfHtml(body);
    if (books.isNotEmpty) {
      _cachedLendBooks = books;
      _cachedAt = DateTime.now();
    }
    return books;
  }

  Future<String> _getText(String path) async {
    final response = await _client.get(
      Uri.parse('$baseUrl$path'),
      headers: _headers(),
    );
    if (response.statusCode != 200) return '';
    return utf8.decode(response.bodyBytes);
  }

  /// 从 wordcloud2 脚本里取词：`list": [ ['百年孤独', 6, '...'], ... ]`。
  @visibleForTesting
  static List<String> parseKeywordCloud(String js) {
    final matches = RegExp(r"\[\s*'([^']+)'\s*,\s*\d+").allMatches(js);
    final seen = <String>{};
    return [
      for (final match in matches)
        if (seen.add(match.group(1)!)) match.group(1)!,
    ];
  }

  /// 解析「热门借阅」列表：`<li><a href="item.php?marc_no=...">书名</a></li>`。
  @visibleForTesting
  static List<LibraryHotBook> parseLendShelfHtml(String html) {
    final document = html_parser.parse(html);
    final books = <LibraryHotBook>[];
    for (final link in document.querySelectorAll('li a')) {
      final href = link.attributes['href'] ?? '';
      final index = href.indexOf('marc_no=');
      final title = _clean(link.text).replaceAll(RegExp(r'\.{3}$'), '');
      if (index < 0 || title.isEmpty) continue;
      books.add(
        LibraryHotBook(
          title: title,
          marcRecNo: href.substring(index + 'marc_no='.length),
        ),
      );
    }
    return books;
  }

  static String _clean(String raw) =>
      raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}
