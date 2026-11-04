/// 师生服务平台（ehall zxzxapp 在线咨询）的数据模型。
///
/// 数据来自 ehall 微应用 `zxzxapp` 的移动端接口（`/api/*.do`），字段名沿用
/// 学校接口的拼音缩写（ZXBT=咨询标题、WT=问题、HF=回复、ZXQMC=咨询区名称）。
///
/// 这套接口的响应包裹在不同接口间并不一致（`{items,total}`、`{rows,totalSize}`、
/// `{datas:{rows}}`、`{datas:{<模型>:{rows,total}}}` 在金智系应用里都出现过），
/// 且文档只记录了部分形态。这里统一按特征做容错提取：跳过「包裹层」（status/
/// datas/rows 这类结构性键），把真正带业务字段的 Map 当作数据行。解析函数全部
/// 为纯函数，便于单测。
library;

/// 包裹层的结构性键名：只含这些键的 Map 是响应外壳，不是业务行。
const Set<String> _envelopeKeys = {
  'datas',
  'data',
  'rows',
  'items',
  'status',
  'total',
  'totalSize',
  'count',
  'msg',
  'code',
  'success',
  'page',
  'pageNumber',
  'pageSize',
  'errMsg',
  'result',
};

/// 只含包裹层键（或为空）的 Map 不是业务行；值里还嵌着 Map/List 的
/// 是「模型容器」（如 emap 的 `{<模型名>: {rows, total}}`），也不是业务行。
bool _looksLikeRow(Map<dynamic, dynamic> map) {
  var hasBusinessKey = false;
  for (final key in map.keys) {
    if (!_envelopeKeys.contains(key.toString())) {
      hasBusinessKey = true;
      final value = map[key];
      if (value is Map || value is List) return false;
    }
  }
  return hasBusinessKey;
}

void _collectMaps(Object? node, List<Map<dynamic, dynamic>> out, int depth) {
  if (depth > 6) return;
  if (node is Map) {
    if (_looksLikeRow(node)) out.add(node);
    for (final value in node.values) {
      _collectMaps(value, out, depth + 1);
    }
  } else if (node is List) {
    for (final value in node) {
      _collectMaps(value, out, depth + 1);
    }
  }
}

/// 从响应包裹里提取业务数据行，保持遍历顺序。
List<Map<dynamic, dynamic>> zxzxExtractRows(Object? payload) {
  final maps = <Map<dynamic, dynamic>>[];
  _collectMaps(payload, maps, 0);
  return maps;
}

/// 从响应包裹里提取记录总数；找不到明确的总数时用 [fallback]（通常为行数）。
int zxzxExtractTotal(Object? payload, int fallback) {
  int? search(Map<dynamic, dynamic> map) {
    for (final key in const ['total', 'totalSize', 'count']) {
      final value = map[key];
      if (value is num) return value.toInt();
      // PC 端把统计值序列化成字符串（`{"total":"21708","list":[...]}`）。
      // 只认 num 会一直落到 fallback（当前页条数），hasMore 永远是 false，
      // 表现就是「只有第一页、怎么滑都不加载」。
      final parsed = int.tryParse(value?.toString().trim() ?? '');
      if (parsed != null) return parsed;
    }
    return null;
  }

  if (payload is! Map) return fallback;
  final top = search(payload);
  if (top != null) return top;
  for (final container in [payload['datas'], payload['data']]) {
    if (container is! Map) continue;
    final inner = search(container);
    if (inner != null) return inner;
    for (final value in container.values) {
      if (value is Map) {
        final nested = search(value);
        if (nested != null) return nested;
      }
    }
  }
  return fallback;
}

/// 按候选键名顺序取第一个非空值。
String zxzxField(Map<dynamic, dynamic> row, List<String> names) {
  for (final name in names) {
    final value = row[name]?.toString();
    if (value == null) continue;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == 'null') continue;
    return trimmed;
  }
  return '';
}

String? _nullIfEmpty(String value) => value.isEmpty ? null : value;

/// 去掉接口回复正文里的 HTML 包裹。
///
/// PC 端的 `HFONESTR` / `HFFINALSTR` 是富文本（`<p>…</p>`、`&nbsp;`），
/// 直接显示会把标签也画出来；`HFFINAL` 是纯文本，一般不含标签。
String _stripHtml(String raw) {
  if (raw.isEmpty || !raw.contains('<')) return raw;
  return raw
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\n{2,}'), '\n')
      .trim();
}

/// `2024-02-25 10:35:20.5` → `2024-02-25 10:35:20`。
String _trimMillis(String value) {
  final dot = value.indexOf('.');
  return dot > 0 ? value.substring(0, dot) : value;
}

/// 咨询区（部门）：提问要选一个区，浏览按区过滤。
class ZxzxZone {
  const ZxzxZone({required this.wid, required this.name});

  final String wid;
  final String name;

  factory ZxzxZone.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxZone(
      wid: zxzxField(json, const ['WID', 'wid', 'ID', 'id', 'ZXQID']),
      name: zxzxField(
        json,
        const ['ZXQMC', 'ZXQ', 'MC', 'NAME', 'name', 'TITLE'],
      ),
    );
  }

  static List<ZxzxZone> listFromResponse(Object? payload) {
    final zones = <ZxzxZone>[];
    final seen = <String>{};
    for (final row in zxzxExtractRows(payload)) {
      final zone = ZxzxZone.fromJson(row);
      // 缺 wid 的行没法参与过滤，缺 name 的行没法展示，都跳过；同一份响应里
      // 可能同时嵌着统计对象，用 wid 去重。
      if (zone.wid.isEmpty || zone.name.isEmpty || !seen.add(zone.wid)) {
        continue;
      }
      zones.add(zone);
    }
    return zones;
  }
}

/// 咨询类型字典：提问时选择（「咨询」「建议」「投诉」等）。
class ZxzxConsultType {
  const ZxzxConsultType({required this.wid, required this.name});

  final String wid;
  final String name;

  factory ZxzxConsultType.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxConsultType(
      wid: zxzxField(json, const ['WID', 'wid', 'ID', 'id']),
      name: zxzxField(
        json,
        const ['ZXLXMC', 'ZXLB', 'ZXLX', 'MC', 'NAME', 'name', 'TITLE'],
      ),
    );
  }

  static List<ZxzxConsultType> listFromResponse(Object? payload) {
    final types = <ZxzxConsultType>[];
    final seen = <String>{};
    for (final row in zxzxExtractRows(payload)) {
      final type = ZxzxConsultType.fromJson(row);
      if (type.wid.isEmpty || type.name.isEmpty || !seen.add(type.wid)) {
        continue;
      }
      types.add(type);
    }
    return types;
  }
}

/// 一条咨询（列表行 / 我的咨询）。
class ZxzxConsultItem {
  const ZxzxConsultItem({
    required this.wid,
    required this.title,
    required this.content,
    required this.asker,
    this.askerId = '',
    required this.askedAt,
    required this.state,
    required this.zoneName,
    required this.zoneId,
    required this.typeId,
    required this.typeName,
    required this.replyContent,
    required this.replier,
    required this.repliedAt,
    this.imageToken,
  });

  final String wid;
  final String title;
  final String content;
  final String asker;

  /// 提问人工号（`TWR`）。
  ///
  /// 公开咨询里同名的人很多，学号才能定位到具体是谁；姓名单独显示并不够。
  final String askerId;
  final String askedAt;

  /// 原始状态字段（可能是文本也可能是数字）。
  final String state;
  final String zoneName;
  final String zoneId;
  final String typeId;
  final String typeName;

  /// 列表行自带的最新回复（详情接口可能另给完整回复列表）。
  final String replyContent;
  final String replier;
  final String repliedAt;

  /// 配图令牌（emapcomponent fileToken）；为空表示没有配图。
  final String? imageToken;

  factory ZxzxConsultItem.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxConsultItem(
      wid: zxzxField(json, const ['WID', 'wid', 'ID', 'id']),
      title: zxzxField(json, const ['ZXBT', 'BT', 'TITLE', 'title']),
      content: zxzxField(json, const ['WT', 'WTNR', 'NR', 'CONTENT', 'content']),
      asker: zxzxField(json, const ['TWRXM', 'TWR', 'XM', 'NAME']),
      askerId: zxzxField(json, const ['TWR', 'TWRGH', 'TWRID']),
      askedAt: zxzxField(json, const ['TWSJ', 'FBSJ', 'SJ', 'TIME']),
      state: zxzxField(json, const ['ZT', 'STATE', 'ZHUANGTAI']),
      zoneName: zxzxField(json, const ['ZXQMC', 'ZXQ', 'ZONE']),
      zoneId: zxzxField(json, const ['ZXQID', 'ZXQ_WID']),
      typeId: zxzxField(json, const ['ZXLXID', 'ZXLX_WID']),
      typeName: zxzxField(json, const ['ZXLXMC', 'ZXLX_NAME', 'ZXLX']),
      // PC 端的回复正文在 HFFINAL / HFONESTR；移动端详情接口给的 HF 常为
      // null，只带 HFRXM / HFSJ 这类元数据。不认前者就会「有回复但看不见」。
      replyContent: _stripHtml(
        zxzxField(json, const [
          'HFFINAL',
          'HFFINALSTR',
          'HFONESTR',
          'HFONE',
          'HF',
          'HFNR',
          'REPLY',
        ]),
      ),
      replier: zxzxField(json, const ['HFRXMFINAL', 'HFRXM', 'HFR']),
      repliedAt: zxzxField(json, const ['HFSJFINAL', 'HFSJ', 'REPLY_TIME']),
      imageToken: _nullIfEmpty(zxzxField(json, const ['TP', 'TPZP', 'PIC'])),
    );
  }

  static List<ZxzxConsultItem> listFromResponse(Object? payload) {
    final items = <ZxzxConsultItem>[];
    final seen = <String>{};
    for (final row in zxzxExtractRows(payload)) {
      final item = ZxzxConsultItem.fromJson(row);
      // 没有任何标题 / 问题描述的行不是咨询记录（比如嵌进来的字典）；
      // 同一条记录在包裹里可能重复出现，按 WID 去重。
      if (item.wid.isEmpty || item.displayTitle.isEmpty || !seen.add(item.wid)) {
        continue;
      }
      items.add(item);
    }
    return items;
  }

  /// 是否已有部门回复。
  ///
  /// 状态字段是数字时（含义未公开）不可信，以是否带回复内容为准；
  /// 是文本时按常见文案判断。
  bool get replied {
    final text = state;
    if (_isRepliedText(text)) return true;
    if (_isPendingText(text)) return false;
    return replyContent.isNotEmpty || replier.isNotEmpty;
  }

  /// 展示用的状态徽标文案。
  String get stateLabel {
    if (state.isNotEmpty && !_isNumeric(state)) return state;
    return replied ? '已回复' : '待回复';
  }

  String get displayTitle => title.isEmpty ? content : title;
  String get displayTime => _trimMillis(askedAt);
  String get displayReplyTime => _trimMillis(repliedAt);

  static bool _isNumeric(String value) => num.tryParse(value) != null;

  static bool _isRepliedText(String value) =>
      value.contains('已回') ||
      value.contains('已办') ||
      value.contains('已处理') ||
      value.contains('已答');

  static bool _isPendingText(String value) =>
      value.contains('待回') ||
      value.contains('未回') ||
      value.contains('待处') ||
      value.contains('未处');
}

/// 一条回复记录。
class ZxzxReply {
  const ZxzxReply({
    required this.replier,
    required this.repliedAt,
    required this.content,
    this.zoneName = '',
  });

  final String replier;
  final String repliedAt;
  final String content;

  /// 回复部门（`ZXQMC`，即咨询区名称）。
  ///
  /// 界面上应该显示这个而不是 [replier]：学生对「教务处」有感知，
  /// 对「陈老师」没有——而且个人姓名不该在公开咨询里反复出现。
  final String zoneName;

  /// 展示用的署名：优先部门，没有部门才退回回复人，都没有就写「部门回复」。
  String get displayAuthor =>
      zoneName.isNotEmpty ? zoneName : (replier.isEmpty ? '部门回复' : replier);

  factory ZxzxReply.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxReply(
      replier: zxzxField(json, const ['HFRXMFINAL', 'HFRXM', 'HFR', 'NAME']),
      repliedAt: zxzxField(json, const [
        'HFSJFINAL',
        'HFSJ',
        'REPLY_TIME',
        'TIME',
      ]),
      // PC 端把回复正文放在 HFFINAL / HFONESTR，移动端才用 HF。
      content: _stripHtml(
        zxzxField(json, const [
          'HFFINAL',
          'HFFINALSTR',
          'HFONESTR',
          'HFONE',
          'HF',
          'HFNR',
          'REPLY',
          'NR',
          'CONTENT',
        ]),
      ),
      zoneName: zxzxField(json, const ['ZXQMC', 'ZXQ', 'ZONE']),
    );
  }

  String get displayTime => _trimMillis(repliedAt);
}

/// 咨询详情：提问本体 + 回复记录列表。
///
/// 移动端详情接口的确切包裹未在文档中给出（「问题 + 回复记录，含 HFRXM/HFSJ」），
/// 这里按特征识别：从响应里找「带标题或问题描述」的行作为本体，其余带回复内容
/// 的行作为回复；本体若自带 HF 字段（列表行那样只有最新回复）也补成一条回复。
class ZxzxConsultDetail {
  const ZxzxConsultDetail({required this.item, required this.replies});

  final ZxzxConsultItem item;
  final List<ZxzxReply> replies;

  static ZxzxConsultDetail? fromPayload(Object? payload) {
    final rows = zxzxExtractRows(payload);
    if (rows.isEmpty) return null;

    // 本体：优先「WID + 标题/问题描述」齐全的行；退而求其次带标题的行。
    Map<dynamic, dynamic>? consult;
    for (final row in rows) {
      if (zxzxField(row, const ['WID', 'wid', 'id']).isEmpty) continue;
      if (zxzxField(row, const ['ZXBT', 'WT', 'BT', 'TITLE']).isEmpty) continue;
      consult = row;
      break;
    }
    consult ??= rows.firstWhere(
      (row) => zxzxField(row, const ['ZXBT', 'WT', 'BT', 'TITLE']).isNotEmpty,
      orElse: () => rows.first,
    );

    final replies = <ZxzxReply>[];
    for (final row in rows) {
      if (identical(row, consult)) continue;
      final reply = ZxzxReply.fromJson(row);
      if (reply.content.isNotEmpty) replies.add(reply);
    }
    // 响应里没有独立回复行时，本体自带的 HF（最新回复）就是全部回复。
    if (replies.isEmpty) {
      final own = ZxzxReply.fromJson(consult);
      if (own.content.isNotEmpty) replies.add(own);
    }
    return ZxzxConsultDetail(item: ZxzxConsultItem.fromJson(consult), replies: replies);
  }
}

/// 常见问题（FAQ）条目。
class ZxzxFaqItem {
  const ZxzxFaqItem({
    required this.wid,
    required this.title,
    required this.content,
    required this.zoneName,
  });

  final String wid;
  final String title;
  final String content;
  final String zoneName;

  factory ZxzxFaqItem.fromJson(Map<dynamic, dynamic> json) {
    final title = zxzxField(json, const ['ZXBT', 'BT', 'WT', 'TITLE', 'MC']);
    var content = zxzxField(
      json,
      const ['DA', 'HF', 'WTNR', 'NR', 'CONTENT', 'WT'],
    );
    // 标题和内容兜底到同一个字段时不去重复展示。
    if (content == title) content = '';
    return ZxzxFaqItem(
      wid: zxzxField(json, const ['WID', 'wid', 'ID', 'id']),
      title: title,
      content: content,
      zoneName: zxzxField(json, const ['ZXQMC', 'ZXQ', 'ZONE']),
    );
  }

  static List<ZxzxFaqItem> listFromResponse(Object? payload) {
    return [
      for (final row in zxzxExtractRows(payload))
        if (zxzxField(row, const ['ZXBT', 'WT', 'DA', 'BT', 'TITLE']).isNotEmpty)
          ZxzxFaqItem.fromJson(row),
    ];
  }
}
