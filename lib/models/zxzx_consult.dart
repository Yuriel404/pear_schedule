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

/// 按候选键取回复正文：**每个候选先剥 HTML 再判断非空**。
///
/// 实测（2026-11-04 浏览器抓包）有一条记录 `HFFINAL="<p><br></p>"`（空壳），
/// 真正的答复在首回复 `HFONE` 里——若先按原文选中再统一剥离，空壳会挡住
/// 真正文，表现为「显示已回复但看不到答复」。
String _firstNonEmptyStripped(Map<dynamic, dynamic> row, List<String> names) {
  for (final name in names) {
    final raw = zxzxField(row, [name]);
    if (raw.isEmpty) continue;
    final stripped = _stripHtml(raw);
    if (stripped.isNotEmpty) return stripped;
  }
  return '';
}

/// `2024-02-25 10:35:20.5` → `2024-02-25 10:35:20`。
String _trimMillis(String value) {
  final dot = value.indexOf('.');
  return dot > 0 ? value.substring(0, dot) : value;
}

/// 展示用时间：统一排版成 `yyyy/MM/dd HH:mm`。
///
/// 服务端返回的时间形态并不统一（`2026-11-04 09:12:33`、带毫秒 `.0`、
/// ISO 的 `T` 分隔、`/` 分隔都出现过），这里解析后按同一种写法排版。
/// 认不出的形态退回原文（仅去掉毫秒）——宁可显示原样，也不要把时间吞掉。
String _formatDisplayTime(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final parts = trimmed.replaceFirst('T', ' ').split(RegExp(r'\s+'));
  final dateParts = parts.first.split(RegExp(r'[-/]'));
  if (dateParts.length != 3) return _trimMillis(trimmed);
  final year = int.tryParse(dateParts[0]);
  final month = int.tryParse(dateParts[1]);
  final day = int.tryParse(dateParts[2]);
  if (year == null || month == null || day == null) {
    return _trimMillis(trimmed);
  }
  final date =
      '${_padNumber(year, 4)}/${_padNumber(month, 2)}/${_padNumber(day, 2)}';
  if (parts.length < 2) return date;
  final timeParts = parts[1].split(':');
  final hour = int.tryParse(timeParts.first);
  if (hour == null) return date;
  final minute = timeParts.length > 1 ? int.tryParse(timeParts[1]) : null;
  return '$date ${_padNumber(hour, 2)}:${_padNumber(minute ?? 0, 2)}';
}

String _padNumber(int value, int width) => value.toString().padLeft(width, '0');

/// 咨询区（部门）：提问要选一个区，浏览按区过滤。
class ZxzxZone {
  const ZxzxZone({required this.wid, required this.name});

  final String wid;
  final String name;

  factory ZxzxZone.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxZone(
      wid: zxzxField(json, const ['WID', 'wid', 'ID', 'id', 'ZXQID']),
      name: zxzxField(json, const [
        'ZXQMC',
        'ZXQ',
        'MC',
        'NAME',
        'name',
        'TITLE',
      ]),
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

  /// 学校当前把投诉类型的名称固定为「投诉」；类型 ID 可能随环境变化，
  /// 因此表单按名称判断，避免写死某一个 WID。
  bool get isComplaint => name.contains('投诉');

  factory ZxzxConsultType.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxConsultType(
      wid: zxzxField(json, const ['WID', 'wid', 'ID', 'id']),
      name: zxzxField(json, const [
        'ZXLXMC',
        'ZXLB',
        'ZXLX',
        'MC',
        'NAME',
        'name',
        'TITLE',
      ]),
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
    this.replierId = '',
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

  /// 回复人工号（`HFRFINAL` / `HFR`）。电脑版网页「回复人: 邵凤影 (22021155)」
  /// 里的工号就是它——公开信息，展示回复时与姓名一起给出，方便确认是哪个
  /// 老师答复的。
  final String replierId;
  final String repliedAt;

  /// 配图令牌（emapcomponent fileToken）；为空表示没有配图。
  final String? imageToken;

  /// 诊断日志用的完整字段快照。
  Map<String, dynamic> toJson() => {
    'wid': wid,
    'title': title,
    'content': content,
    'asker': asker,
    'askerId': askerId,
    'askedAt': askedAt,
    'state': state,
    'zoneName': zoneName,
    'zoneId': zoneId,
    'typeId': typeId,
    'typeName': typeName,
    'replyContent': replyContent,
    'replier': replier,
    'replierId': replierId,
    'repliedAt': repliedAt,
    'imageToken': imageToken,
  };

  factory ZxzxConsultItem.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxConsultItem(
      wid: zxzxField(json, const ['WID', 'wid', 'ID', 'id']),
      title: zxzxField(json, const ['ZXBT', 'BT', 'TITLE', 'title']),
      content: zxzxField(json, const [
        'WT',
        'WTNR',
        'NR',
        'CONTENT',
        'content',
      ]),
      // `TWR` 是学号 / 工号，不是姓名：姓名缺失时当兜底会把署名拼成
      // 「20220101（20220101）」。与下面 `replier` 的 `HFR` 是同一类坑。
      asker: zxzxField(json, const ['TWRXM', 'XM', 'NAME']),
      askerId: zxzxField(json, const ['TWR', 'TWRGH', 'TWRID']),
      askedAt: zxzxField(json, const ['TWSJ', 'FBSJ', 'SJ', 'TIME']),
      state: zxzxField(json, const ['ZT', 'STATE', 'ZHUANGTAI']),
      zoneName: zxzxField(json, const ['ZXQMC', 'ZXQ', 'ZONE']),
      zoneId: zxzxField(json, const ['ZXQID', 'ZXQ_WID']),
      typeId: zxzxField(json, const ['ZXLXID', 'ZXLX_WID']),
      typeName: zxzxField(json, const ['ZXLXMC', 'ZXLX_NAME', 'ZXLX']),
      // PC 端的回复正文在 HFFINAL / HFONESTR；移动端详情接口给的 HF 常为
      // null，只带 HFRXM / HFSJ 这类元数据。不认前者就会「有回复但看不见」。
      replyContent: _firstNonEmptyStripped(json, const [
        'HFFINAL',
        'HFFINALSTR',
        'HFONESTR',
        'HFONE',
        'HF',
        'HFNR',
        'REPLY',
      ]),
      replier: zxzxField(json, const ['HFRXMFINAL', 'HFRXM']),
      // `HFR` 是工号不是姓名：基建处那条 HFRXMFINAL 为 null，只有
      // HFRXM=夏阳、HFR=22011044，误当姓名会显示成「22011044」。
      replierId: zxzxField(json, const ['HFRFINAL', 'HFR', 'HFRID']),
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
      if (item.wid.isEmpty ||
          item.displayTitle.isEmpty ||
          !seen.add(item.wid)) {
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
    return replyContent.isNotEmpty ||
        replier.isNotEmpty ||
        replierId.isNotEmpty;
  }

  /// 展示用的状态徽标文案。
  String get stateLabel {
    if (state.isNotEmpty && !_isNumeric(state)) return state;
    return replied ? '已回复' : '待回复';
  }

  String get displayTitle => title.isEmpty ? content : title;

  /// 提问人署名：「姓名（学号）」，学号只作补充标识。
  ///
  /// 服务端对部分记录不返回姓名（`TWRXM` 为 null），也可能两列同值；
  /// 不做判等就会显示成「20220101（20220101）」。姓名为空时只留学号，
  /// 两者都空时返回空串，由界面退回「提问」。
  String get displayAsker {
    if (asker.isEmpty) return askerId;
    if (askerId.isEmpty || askerId == asker) return asker;
    return '$asker（$askerId）';
  }

  String get displayTime => _formatDisplayTime(askedAt);
  String get displayReplyTime => _formatDisplayTime(repliedAt);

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
    this.replierId = '',
    required this.repliedAt,
    required this.content,
    this.zoneName = '',
  });

  final String replier;

  /// 回复人工号（`HFRFINAL` / `HFR`），电脑版网页上「回复人: 姓名 (工号)」
  /// 里的工号。公开信息，与姓名一起展示，学生能确认具体是哪位老师答复。
  final String replierId;
  final String repliedAt;
  final String content;

  /// 回复部门（`ZXQMC`，即咨询区名称）。
  ///
  /// 标题行显示部门，正文署名行显示「姓名（工号）」：部门回答「谁在管」，
  /// 姓名与工号回答「具体是谁答的」，两者都是电脑版公开显示的信息。
  final String zoneName;

  /// 标题署名：优先部门，缺了才退回回复人，都没有就写「部门回复」。
  String get displayAuthor =>
      zoneName.isNotEmpty ? zoneName : (replier.isEmpty ? '部门回复' : replier);

  /// 正文署名：「姓名（工号）」；只有一项就只显示该项，都没有返回空。
  String get displayReplier {
    if (replier.isEmpty) return replierId;
    // 工号与姓名同值时只显示一次，避免「22011044（22011044）」。
    if (replierId.isEmpty || replierId == replier) return replier;
    return '$replier（$replierId）';
  }

  /// 诊断日志用的完整字段快照。
  Map<String, dynamic> toJson() => {
    'replier': replier,
    'replierId': replierId,
    'repliedAt': repliedAt,
    'content': content,
    'zoneName': zoneName,
  };

  factory ZxzxReply.fromJson(Map<dynamic, dynamic> json) {
    return ZxzxReply(
      // `HFR` 是工号，不能当姓名候选。
      replier: zxzxField(json, const ['HFRXMFINAL', 'HFRXM', 'NAME']),
      replierId: zxzxField(json, const ['HFRFINAL', 'HFR', 'HFRID']),
      repliedAt: zxzxField(json, const [
        'HFSJFINAL',
        'HFSJ',
        'REPLY_TIME',
        'TIME',
      ]),
      // PC 端把回复正文放在 HFFINAL / HFONESTR，移动端才用 HF。
      // 与列表条目同一套「先剥 HTML 再判空」逻辑：HFFINAL 可能是空壳
      // `<p><br></p>`，真答复在 HFONE 里。
      content: _firstNonEmptyStripped(json, const [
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
      zoneName: zxzxField(json, const ['ZXQMC', 'ZXQ', 'ZONE']),
    );
  }

  String get displayTime => _formatDisplayTime(repliedAt);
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

  /// 诊断日志用的完整字段快照。
  Map<String, dynamic> toJson() => {
    'item': item.toJson(),
    'replies': replies.map((reply) => reply.toJson()).toList(),
  };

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
    return ZxzxConsultDetail(
      item: ZxzxConsultItem.fromJson(consult),
      replies: replies,
    );
  }
}
