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
}

/// 详情页内容。正文 HTML 在本地转成纯文本与图片列表，不引入网页视图。
class EmploymentDetail {
  const EmploymentDetail({
    required this.title,
    this.dateLabel,
    this.organization,
    this.venue,
    this.contact,
    this.description = '',
    this.imageUrls = const [],
    this.link,
  });

  final String title;
  final String? dateLabel;
  final String? organization;
  final String? venue;
  final String? contact;
  final String description;
  final List<String> imageUrls;
  final String? link;

  static EmploymentDetail fromJson(
    EmploymentColumn column,
    Map<String, dynamic> json,
  ) {
    switch (column) {
      case EmploymentColumn.jobs:
        final description = <String>[
          _field(json, 'zwms'),
          _field(json, 'xqzy'),
          _field(json, 'wyyq'),
          _field(json, 'dwjj'),
        ].where((value) => value.isNotEmpty).join('\n');
        return EmploymentDetail(
          title: _field(json, 'zwmc'),
          organization: _field(json, 'dwmc'),
          dateLabel: _field(json, 'fbsj'),
          venue: _field(json, 'gzdd'),
          contact: _field(json, 'zwlxr'),
          description: htmlToText(description),
          imageUrls: htmlImageUrls(_field(json, 'zpbmdh')),
        );
      case EmploymentColumn.fairs:
        return EmploymentDetail(
          title: _field(json, 'zphmc'),
          dateLabel: _field(json, 'jbkssj'),
          venue: _field(json, 'jbcd'),
          contact: _field(json, 'lxr'),
          description: htmlToText(_field(json, 'zphsmnr')),
          imageUrls: htmlImageUrls(_field(json, 'zphsmnr')),
        );
      case EmploymentColumn.lectures:
        return EmploymentDetail(
          title: _field(json, 'xjhmc'),
          organization: _field(json, 'dwmc'),
          dateLabel: _field(json, 'jbrq'),
          venue: _field(json, 'jbcd'),
          contact: _field(json, 'zplxr'),
          description: htmlToText(_field(json, 'ggnr')),
          imageUrls: htmlImageUrls(_field(json, 'ggnr')),
        );
      case EmploymentColumn.notices:
      case EmploymentColumn.news:
      case EmploymentColumn.publicNotices:
      case EmploymentColumn.grassroots:
        return EmploymentDetail(
          title: _field(json, 'xwbt'),
          dateLabel: _field(json, 'fbsj'),
          description: htmlToText(_field(json, 'xwnr')),
          imageUrls: htmlImageUrls(_field(json, 'xwnr')),
          link: _nullable(_field(json, 'tzljdz')),
        );
    }
  }

  static String _field(Map<String, dynamic> json, String key) =>
      json[key]?.toString().trim() ?? '';

  static String? _nullable(String value) => value.isEmpty ? null : value;
}

/// 去掉富文本标签，保留可读正文。
String htmlToText(String html) {
  if (html.trim().isEmpty) return '';
  final fragment = parseFragment(html);
  for (final node in fragment.querySelectorAll('script, style')) {
    node.remove();
  }
  return (fragment.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 从富文本里取出绝对地址的图片，供列表或详情直接加载。
List<String> htmlImageUrls(String html) {
  if (html.trim().isEmpty) return const [];
  final fragment = parseFragment(html);
  return fragment.querySelectorAll('img').map((node) {
    return node.attributes['src']?.trim() ?? '';
  }).where((url) => url.startsWith('https://') || url.startsWith('http://')).toList();
}
