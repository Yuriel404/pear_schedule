import 'dart:convert';

import 'package:html/dom.dart' show Element, Node, Text;
import 'package:html/parser.dart' show parseFragment;

/// 就业信息的七个公开栏目。
///
/// 栏目顺序就是页面上的顺序，存档键用 [id] 而不是中文名，改文案不会让
/// 用户的选择失效。
enum EmploymentColumn {
  jobs('jobs', '招聘岗位', '/web/wsjysc/lbxq/getZpgwPageList', null),
  fairs('fairs', '招聘会', '/web/wsjysc/lbxq/getZphPageList', null),
  lectures('lectures', '宣讲会', '/web/wsjysc/lbxq/getXjhPageList', null),
  notices('notices', '通知公告', '/web/wsjysc/lbxq/getTzggPageList', '6855'),
  news('news', '新闻快递', '/web/wsjysc/lbxq/getTzggPageList', '6854'),
  publicNotices(
    'public-notices',
    '校内公示',
    '/web/wsjysc/lbxq/getTzggPageList',
    '6869',
  ),
  grassroots(
    'grassroots',
    '基层事业',
    '/web/wsjysc/lbxq/getTzggPageList',
    'D10CCE04E497C190E0530100007FF849',
  );

  const EmploymentColumn(this.id, this.label, this.listPath, this.lmid);

  final String id;
  final String label;
  final String listPath;

  /// 仅四个文章栏目使用；其余栏目为 null。
  final String? lmid;

  bool get isArticle => lmid != null;

  /// 详情接口路径。文章详情用路径参数，其余用查询参数。
  String get detailPath => switch (this) {
    EmploymentColumn.jobs => '/web/wsjysc/lbxq/getZpgwxq',
    EmploymentColumn.fairs => '/web/wsjysc/lbxq/getZphxq',
    EmploymentColumn.lectures => '/web/wsjysc/lbxq/getXjhxq',
    EmploymentColumn.notices ||
    EmploymentColumn.news ||
    EmploymentColumn.publicNotices ||
    EmploymentColumn.grassroots => '/web/wsjysc/lbxq/getTzggxq',
  };
}

/// 列表条目。七个栏目的原始字段不同，统一在这里折算成同一组展示字段。
class EmploymentItem {
  const EmploymentItem({
    required this.column,
    required this.id,
    required this.title,
    this.subtitle,
    this.dateLabel,
    this.location,
    this.imageUrl,
    this.link,
  });

  final EmploymentColumn column;
  final String id;
  final String title;
  final String? subtitle;
  final String? dateLabel;
  final String? location;
  final String? imageUrl;
  final String? link;

  /// 本地缓存序列化；字段名与展示字段一一对应，不持久化派生的展示状态。
  Map<String, dynamic> toJson() => {
    'column': column.id,
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'date_label': dateLabel,
    'location': location,
    'image_url': imageUrl,
    'link': link,
  };

  static EmploymentItem? fromStoredJson(Map<String, dynamic> json) {
    final columnId = json['column']?.toString() ?? '';
    final column = EmploymentColumn.values
        .where((item) => item.id == columnId)
        .firstOrNull;
    final id = json['id']?.toString() ?? '';
    if (column == null || id.isEmpty) return null;
    String? optional(String key) {
      final value = json[key]?.toString() ?? '';
      return value.isEmpty ? null : value;
    }

    return EmploymentItem(
      column: column,
      id: id,
      title: json['title']?.toString() ?? '',
      subtitle: optional('subtitle'),
      dateLabel: optional('date_label'),
      location: optional('location'),
      imageUrl: optional('image_url'),
      link: optional('link'),
    );
  }

  static EmploymentItem fromJson(
    EmploymentColumn column,
    Map<String, dynamic> json,
  ) {
    switch (column) {
      case EmploymentColumn.jobs:
        return EmploymentItem(
          column: column,
          id: _text(json, 'zpgwid'),
          title: _text(json, 'zwmc'),
          subtitle: _text(json, 'dwmc'),
          dateLabel: _text(json, 'zzshsj'),
          location: _text(json, 'gzdd'),
          imageUrl: _nullableText(json, 'dwlogo'),
        );
      case EmploymentColumn.fairs:
        return EmploymentItem(
          column: column,
          id: _text(json, 'zphid'),
          title: _text(json, 'zphmc'),
          subtitle: _text(json, 'lxr'),
          dateLabel: _text(json, 'jbkssj'),
          location: _text(json, 'jbcd'),
        );
      case EmploymentColumn.lectures:
        return EmploymentItem(
          column: column,
          id: _text(json, 'xjhid'),
          title: _text(json, 'xjhmc'),
          subtitle: _text(json, 'xjlbdm') == '0' ? '空中宣讲会' : null,
          dateLabel: _text(json, 'kssjd', fallback: 'jbrq'),
          location: _text(json, 'jbdd'),
        );
      case EmploymentColumn.notices:
      case EmploymentColumn.news:
      case EmploymentColumn.publicNotices:
      case EmploymentColumn.grassroots:
        return EmploymentItem(
          column: column,
          id: _text(json, 'xwid'),
          title: _text(json, 'xwbt'),
          dateLabel: _text(json, 'fbsj'),
          imageUrl: _nullableText(json, 'fmtp'),
          link: _nullableText(json, 'tzljdz'),
        );
    }
  }

  static String _text(
    Map<String, dynamic> json,
    String key, {
    String? fallback,
  }) {
    final value = json[key] ?? (fallback == null ? null : json[fallback]);
    return value?.toString().trim() ?? '';
  }

  static String? _nullableText(Map<String, dynamic> json, String key) {
    final value = json[key]?.toString().trim() ?? '';
    return value.isEmpty ? null : value;
  }
}

/// 一个栏目的一页数据。
class EmploymentPage {
  const EmploymentPage({
    required this.records,
    required this.page,
    required this.totalPages,
    required this.total,
  });

  final List<EmploymentItem> records;
  final int page;
  final int totalPages;
  final int total;

  bool get hasMore => page < totalPages;

  Map<String, dynamic> toJson() => {
    'records': [for (final record in records) record.toJson()],
    'page': page,
    'total_pages': totalPages,
    'total': total,
  };

  static EmploymentPage fromStoredJson(
    EmploymentColumn expectedColumn,
    Map<String, dynamic> json,
  ) {
    final rawRecords = json['records'];
    final records = <EmploymentItem>[];
    if (rawRecords is List) {
      for (final raw in rawRecords) {
        if (raw is! Map) continue;
        final item = EmploymentItem.fromStoredJson(
          Map<String, dynamic>.from(raw),
        );
        if (item != null && item.column == expectedColumn) records.add(item);
      }
    }
    int number(String key, int fallback) {
      final value = json[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value') ?? fallback;
    }

    return EmploymentPage(
      records: List<EmploymentItem>.unmodifiable(records),
      page: number('page', 1),
      totalPages: number('total_pages', 1),
      total: number('total', records.length),
    );
  }
}

/// 详情正文的一个段落块。
///
/// 岗位详情的岗位职责、任职资格、薪资福利各自带标题；文章与招聘会正文只有一个
/// 无标题块。正文内部用换行区分行，用空行区分段。
class EmploymentSection {
  const EmploymentSection({required this.body, this.title});

  final String? title;
  final String body;

  String get text => title == null ? body : '$title\n$body';
}

/// 详情正文里的附件。
class EmploymentAttachment {
  const EmploymentAttachment({required this.title, required this.url});

  final String title;
  final String url;
}

/// 详情页内容。正文 HTML 在本地转成纯文本、附件与图片列表，不引入网页视图。
class EmploymentDetail {
  const EmploymentDetail({
    required this.title,
    this.dateLabel,
    this.organization,
    this.venue,
    this.contact,
    this.sections = const [],
    this.attachments = const [],
    this.imageUrls = const [],
    this.link,
  });

  final String title;
  final String? dateLabel;
  final String? organization;
  final String? venue;
  final String? contact;

  /// 正文分段。空段落已在解析时剔除。
  final List<EmploymentSection> sections;

  /// 正文里的文件附件，按出现顺序去重。
  final List<EmploymentAttachment> attachments;
  final List<String> imageUrls;
  final String? link;

  /// 正文纯文本，段落之间空一行。
  String get description => sections
      .map((section) => section.text)
      .where((text) => text.isNotEmpty)
      .join('\n\n');

  static EmploymentDetail fromJson(
    EmploymentColumn column,
    Map<String, dynamic> json,
  ) {
    switch (column) {
      case EmploymentColumn.jobs:
        return EmploymentDetail(
          title: _field(json, 'zwmc'),
          organization: _field(json, 'dwmc'),
          dateLabel: _field(json, 'fbsj'),
          venue: _field(json, 'gzdd'),
          contact: _field(json, 'zwlxr'),
          sections: _jobSections(json),
          imageUrls: htmlImageUrls(_field(json, 'zpbmdh')),
        );
      case EmploymentColumn.fairs:
        return EmploymentDetail(
          title: _field(json, 'zphmc'),
          dateLabel: _field(json, 'jbkssj'),
          venue: _field(json, 'jbcd'),
          contact: _field(json, 'lxr'),
          sections: _singleSection(_field(json, 'zphsmnr')),
          attachments: htmlAttachments(_field(json, 'zphsmnr')),
          imageUrls: htmlImageUrls(_field(json, 'zphsmnr')),
        );
      case EmploymentColumn.lectures:
        return EmploymentDetail(
          title: _field(json, 'xjhmc'),
          organization: _field(json, 'dwmc'),
          dateLabel: _field(json, 'jbrq'),
          venue: _field(json, 'jbcd'),
          contact: _field(json, 'zplxr'),
          sections: _singleSection(_field(json, 'ggnr')),
          attachments: htmlAttachments(_field(json, 'ggnr')),
          imageUrls: htmlImageUrls(_field(json, 'ggnr')),
        );
      case EmploymentColumn.notices:
      case EmploymentColumn.news:
      case EmploymentColumn.publicNotices:
      case EmploymentColumn.grassroots:
        final body = _field(json, 'xwnr');
        final attachments = [...htmlAttachments(body)];
        // 少数文章的 `xwnr` 为空，整篇内容就是一份 PDF，地址放在 `wjlj`。
        final file = _fileAttachment(_field(json, 'wjlj'));
        if (file != null && !attachments.any((item) => item.url == file.url)) {
          attachments.add(file);
        }
        return EmploymentDetail(
          title: _field(json, 'xwbt'),
          dateLabel: _field(json, 'fbsj'),
          sections: _singleSection(body),
          attachments: attachments,
          imageUrls: htmlImageUrls(body),
          link: _nullable(_field(json, 'tzljdz')),
        );
    }
  }

  static String _field(Map<String, dynamic> json, String key) =>
      json[key]?.toString().trim() ?? '';

  static String? _nullable(String value) => value.isEmpty ? null : value;

  static List<EmploymentSection> _singleSection(String html) {
    final body = htmlToText(html);
    return body.isEmpty ? const [] : [EmploymentSection(body: body)];
  }

  /// 岗位详情的 [`zwms`] 是 JSON 字符串，三个字段分别对应岗位职责、任职资格、
  /// 薪资福利。解析失败时退回整段文本，不丢内容。
  static List<EmploymentSection> _jobSections(Map<String, dynamic> json) {
    const titles = {'gwzz': '岗位职责', 'rzzg': '任职资格', 'xzfl': '薪资福利'};
    final sections = <EmploymentSection>[];
    final decoded = _decodeObject(_field(json, 'zwms'));
    if (decoded == null) {
      sections.addAll(_singleSection(_field(json, 'zwms')));
    } else {
      const order = ['gwzz', 'rzzg', 'xzfl'];
      for (final key in order) {
        final body = plainText(decoded[key]?.toString() ?? '');
        if (body.isNotEmpty) {
          sections.add(EmploymentSection(title: titles[key], body: body));
        }
      }
      // 接口以后可能增加字段，未识别的键也要显示出来，不能静默丢弃。
      for (final entry in decoded.entries) {
        if (order.contains(entry.key)) continue;
        final body = plainText(entry.value?.toString() ?? '');
        if (body.isEmpty) continue;
        sections.add(EmploymentSection(title: titles[entry.key], body: body));
      }
    }
    for (final entry in const {'xqzy': '专业要求', 'wyyq': '外语要求'}.entries) {
      final body = plainText(_field(json, entry.key));
      if (body.isNotEmpty) {
        sections.add(EmploymentSection(title: entry.value, body: body));
      }
    }
    sections.addAll(
      _singleSection(
        _field(json, 'dwjj'),
      ).map((section) => EmploymentSection(title: '公司简介', body: section.body)),
    );
    return sections;
  }

  static Map<String, dynamic>? _decodeObject(String source) {
    if (!source.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(source);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}

/// 详情页「查看原文」的目标地址。
///
/// 文章栏目优先用站点提供的 `tzljdz`；没有时用站内文章路由。
String employmentSourceUrl(
  EmploymentColumn column,
  String id, {
  String? externalLink,
}) {
  if (externalLink != null &&
      (externalLink.startsWith('https://') ||
          externalLink.startsWith('http://'))) {
    return externalLink;
  }
  const schoolCode = '10288';
  const base = 'https://njust.91job.org.cn';
  return switch (column) {
    EmploymentColumn.jobs =>
      '$base/sub-station/jobDetails?zpgwid=$id&xxdm=$schoolCode',
    EmploymentColumn.fairs =>
      '$base/sub-station/recruitmentDetail?zphid=$id&xxdm=$schoolCode',
    EmploymentColumn.lectures =>
      '$base/sub-station/lectureDetail?xjhid=$id&xxdm=$schoolCode',
    EmploymentColumn.notices ||
    EmploymentColumn.news ||
    EmploymentColumn.publicNotices ||
    EmploymentColumn.grassroots =>
      '$base/sub-station/detail?xwid=$id&xxdm=$schoolCode',
  };
}

/// 去掉富文本标签，保留换行与分段。
///
/// 输出约定：空行分段，单个换行是段内换行，`- ` 开头的行是列表项。
String htmlToText(String html) {
  if (html.trim().isEmpty) return '';
  final fragment = parseFragment(html);
  for (final node in fragment.querySelectorAll('script, style, noscript')) {
    node.remove();
  }
  final buffer = StringBuffer();
  _writeText(fragment, buffer);
  return _tidyText(buffer.toString());
}

/// 块级标签两侧补空行，`<br>` 补单个换行；图片正文里单独展示，不写进文本。
const _blockTags = {
  'p',
  'div',
  'blockquote',
  'section',
  'article',
  'header',
  'footer',
  'ul',
  'ol',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'table',
  'pre',
};

void _writeText(Node node, StringBuffer out) {
  for (final child in node.nodes) {
    if (child is Text) {
      // HTML 源码里的换行不是语义换行，按浏览器规则折成单个空格。
      out.write(child.data.replaceAll(RegExp(r'[ \t\r\n\u00A0]+'), ' '));
      continue;
    }
    if (child is! Element) continue;
    final tag = child.localName?.toLowerCase() ?? '';
    if (tag == 'br') {
      out.write('\n');
      continue;
    }
    if (tag == 'img') continue;
    // 正文里的链接补成绝对地址；文件附件单独列在「附件」里，这里不重复写地址。
    if (tag == 'a') {
      _writeText(child, out);
      final href = _absoluteHref(child.attributes['href']);
      if (href != null &&
          !_isFileLink(href, download: child.attributes['download']) &&
          !child.text.contains(href)) {
        out.write(' $href');
      }
      continue;
    }
    // 表格一行一行读，单元格之间用竖线分隔。
    if (tag == 'td' || tag == 'th') {
      final previous = child.previousElementSibling?.localName?.toLowerCase();
      if (previous == 'td' || previous == 'th') out.write(' | ');
      _writeText(child, out);
      continue;
    }
    if (tag == 'tr') {
      out.write('\n');
      _writeText(child, out);
      out.write('\n');
      continue;
    }
    if (tag == 'li') {
      out.write('\n- ');
      _writeText(child, out);
      out.write('\n');
      continue;
    }
    if (_blockTags.contains(tag)) {
      out.write('\n\n');
      _writeText(child, out);
      out.write('\n\n');
      continue;
    }
    _writeText(child, out);
  }
}

/// 逐行去空白、合并连续空行，去掉首尾空行。
String _tidyText(String raw) {
  final lines = <String>[];
  for (final line in raw.split('\n')) {
    lines.add(line.replaceAll(RegExp(r'[ \t\u00A0]+'), ' ').trim());
  }
  final out = <String>[];
  for (final line in lines) {
    if (line.isEmpty) {
      if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
      continue;
    }
    // 列表项之间不留空行。
    if (line.startsWith('- ') &&
        out.length >= 2 &&
        out.last.isEmpty &&
        out[out.length - 2].startsWith('- ')) {
      out.removeLast();
    }
    out.add(line);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}

/// 纯文本字段：换行本身就是语义换行，只逐行去掉多余空白。
///
/// 岗位详情的 `zwms` 里几个段落是纯文本加 `\n`，按 HTML 规则折叠空白会把
/// 每条要求串成一行。个别旧记录混入标签，交给 [htmlToText] 处理。
String plainText(String source) {
  if (source.contains('<')) return htmlToText(source);
  return _tidyText(source.replaceAll('\r\n', '\n'));
}

/// 站点根地址，用于把正文里的相对链接补成绝对地址。
const employmentSiteBase = 'https://njust.91job.org.cn';

/// 常见附件扩展名。
final _fileExtensionPattern = RegExp(
  r'\.(?:pdf|docx?|xlsx?|pptx?|zip|rar|7z|txt|csv|wps|et|ofd)$',
  caseSensitive: false,
);

/// 附件：指向文件下载的链接。
///
/// 判定依据是下载接口路径、`download` 属性，或者路径以常见文档扩展名结尾。
/// 正文里的普通网页链接不算附件。
List<EmploymentAttachment> htmlAttachments(String html) {
  if (html.trim().isEmpty) return const [];
  final fragment = parseFragment(html);
  final seen = <String>{};
  final attachments = <EmploymentAttachment>[];
  for (final node in fragment.querySelectorAll('a')) {
    final href = _absoluteHref(node.attributes['href']);
    if (href == null) continue;
    final download = node.attributes['download'];
    if (!_isFileLink(href, download: download)) continue;
    if (!seen.add(href)) continue;
    attachments.add(
      EmploymentAttachment(
        title: _attachmentTitle(node, href, download),
        url: href,
      ),
    );
  }
  return attachments;
}

/// 把相对链接补成绝对地址；`mailto:`、`javascript:` 这类返回 null。
String? _absoluteHref(String? raw) {
  final href = raw?.trim() ?? '';
  if (href.isEmpty) return null;
  if (href.startsWith('http://') || href.startsWith('https://')) return href;
  if (href.startsWith('//')) return 'https:$href';
  if (href.startsWith('/')) return '$employmentSiteBase$href';
  return null;
}

bool _isFileLink(String url, {String? download}) {
  if ((download?.trim() ?? '').isNotEmpty) return true;
  if (url.contains('/pub/file/download/')) return true;
  final path = Uri.tryParse(url)?.path ?? url;
  return _fileExtensionPattern.hasMatch(path);
}

/// 附件标题：优先用 `download` 属性给出的文件名，其次用链接文字，最后取路径末段。
String _attachmentTitle(Element node, String url, String? download) {
  final name = download?.trim() ?? '';
  if (name.isNotEmpty) return name;
  final label = node.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (label.isNotEmpty && !label.startsWith('http')) return label;
  final fileName = _fileNameFromUrl(url);
  if (fileName.isNotEmpty) return fileName;
  return label.isEmpty ? url : label;
}

/// `wjlj` 是整篇文章的文件本身。正文为空时，正文就是这份文件。
EmploymentAttachment? _fileAttachment(String url) {
  final href = _absoluteHref(url);
  if (href == null) return null;
  return EmploymentAttachment(title: _fileNameFromUrl(href), url: href);
}

/// 从地址里取可读的文件名。
///
/// 对象存储的文件名形如 `<32 位哈希>_<时间戳>_<真实文件名>`，前缀要去掉，
/// 否则附件卡片上显示的是一串十六进制字符。
String _fileNameFromUrl(String url) {
  final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
  if (segments.isEmpty) return '';
  final name = segments.last
      .replaceFirst(RegExp(r'^[0-9a-fA-F]{16,}_\d+_'), '')
      .trim();
  return name;
}

/// 从富文本里取出绝对地址的图片，供列表或详情直接加载。
List<String> htmlImageUrls(String html) {
  if (html.trim().isEmpty) return const [];
  final fragment = parseFragment(html);
  return fragment
      .querySelectorAll('img')
      .map((node) {
        return node.attributes['src']?.trim() ?? '';
      })
      .where((url) => url.startsWith('https://') || url.startsWith('http://'))
      .toList();
}
