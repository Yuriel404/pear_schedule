/// 教务通知镜像 API（`tools/njust-mirrors`）的数据模型。
///
/// 接口字段较多，解析时对缺失或类型不符的字段统一做兜底，避免服务端新增字段
/// 或旧数据缺字段时直接导致整页加载失败。
library;

const Map<String, String> jwcNoticeGroupNames = {
  'teacher': '教师通知',
  'student': '学生通知',
  'news': '新闻',
  'events': '学院动态',
};

String jwcNoticeGroupLabel(String key) {
  final normalized = key.trim();
  return jwcNoticeGroupNames[normalized] ?? normalized;
}

String _stringValue(Object? value) {
  if (value == null) return '';
  return value is String ? value : '$value';
}

int _intValue(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

int? _nullableIntValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

bool _boolValue(Object? value) {
  if (value is bool) return value;
  if (value is String) return value.toLowerCase() == 'true';
  return false;
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (_stringValue(item).trim().isNotEmpty) _stringValue(item).trim(),
  ];
}

Map<String, String> _stringMap(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      _stringValue(entry.key): _stringValue(entry.value),
  };
}

/// 数据源的一个栏目（教师通知 / 学生通知 / 新闻 / 学院动态）。
class JwcNoticeGroup {
  const JwcNoticeGroup({
    required this.key,
    required this.name,
    required this.fetched,
    this.total,
  });

  factory JwcNoticeGroup.fromJson(Map<String, dynamic> json) {
    return JwcNoticeGroup(
      key: _stringValue(json['key']),
      name: _stringValue(json['name']),
      fetched: _intValue(json['fetched']),
      total: _nullableIntValue(json['total']),
    );
  }

  final String key;
  final String name;

  /// 该栏目下的成员数量（跨栏目文章会在多个栏目各计一次）。
  final int fetched;

  /// 源站标注的总数，可能为空。
  final int? total;

  Map<String, dynamic> toJson() => {
    'key': key,
    'name': name,
    'fetched': fetched,
    'total': total,
  };
}

/// `/api/sources/jwc-notices` 返回的数据源目录与统计。
class JwcNoticesSource {
  const JwcNoticesSource({
    required this.id,
    required this.name,
    required this.generatedAt,
    required this.itemCount,
    required this.groups,
  });

  factory JwcNoticesSource.fromJson(Map<String, dynamic> json) {
    final rawGroups = json['groups'];
    final groups = <JwcNoticeGroup>[];
    if (rawGroups is List) {
      for (final raw in rawGroups) {
        if (raw is Map) {
          final group = JwcNoticeGroup.fromJson(Map<String, dynamic>.from(raw));
          if (group.key.isNotEmpty) groups.add(group);
        }
      }
    }
    return JwcNoticesSource(
      id: _stringValue(json['id']),
      name: _stringValue(json['name']),
      generatedAt: _stringValue(json['generated_at']),
      itemCount: _intValue(json['item_count']),
      groups: List<JwcNoticeGroup>.unmodifiable(groups),
    );
  }

  final String id;
  final String name;
  final String generatedAt;
  final int itemCount;
  final List<JwcNoticeGroup> groups;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'generated_at': generatedAt,
    'item_count': itemCount,
    'groups': [for (final group in groups) group.toJson()],
  };
}

/// 列表接口返回的单条通知摘要（列表不返回正文）。
class JwcNoticeSummary {
  const JwcNoticeSummary({
    required this.id,
    required this.title,
    required this.date,
    required this.url,
    required this.group,
    required this.groupKey,
    required this.categories,
    required this.summary,
    required this.hasDetail,
    this.attachmentsCount = 0,
  });

  factory JwcNoticeSummary.fromJson(Map<String, dynamic> json) {
    final groupKey = _stringValue(json['group_key']).trim();
    final categories = _stringList(json['categories']);
    return JwcNoticeSummary(
      id: _stringValue(json['id']).trim(),
      title: _stringValue(json['title']).trim(),
      date: _stringValue(json['date']).trim(),
      url: _stringValue(json['url']).trim(),
      group: _stringValue(json['group']).trim(),
      groupKey: groupKey,
      categories: categories.isNotEmpty
          ? categories
          : (groupKey.isEmpty ? const [] : [groupKey]),
      summary: _stringValue(json['summary']).trim(),
      hasDetail: _boolValue(json['has_detail']),
      attachmentsCount: _intValue(json['attachments_count']),
    );
  }

  final String id;
  final String title;
  final String date;
  final String url;
  final String group;
  final String groupKey;
  final List<String> categories;
  final String summary;
  final bool hasDetail;
  final int attachmentsCount;

  /// 列表卡片上展示的栏目名；跨栏目文章用 ` / ` 连接。
  String get categoryLabel {
    final keys = categories.isNotEmpty
        ? categories
        : (groupKey.isEmpty ? const <String>[] : [groupKey]);
    if (keys.isEmpty) return group;
    return keys.map(jwcNoticeGroupLabel).where((e) => e.isNotEmpty).join(' / ');
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'date': date,
    'url': url,
    'group': group,
    'group_key': groupKey,
    'categories': categories,
    'summary': summary,
    'has_detail': hasDetail,
    'attachments_count': attachmentsCount,
  };
}

/// 列表接口的完整响应。
class JwcNoticePage {
  const JwcNoticePage({
    required this.source,
    required this.total,
    required this.offset,
    required this.limit,
    required this.items,
    required this.hasMore,
  });

  factory JwcNoticePage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = <JwcNoticeSummary>[];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is Map) {
          final item = JwcNoticeSummary.fromJson(
            Map<String, dynamic>.from(raw),
          );
          if (item.id.isNotEmpty) items.add(item);
        }
      }
    }
    return JwcNoticePage(
      source: _stringValue(json['source']),
      total: _intValue(json['total']),
      offset: _intValue(json['offset']),
      limit: _intValue(json['limit']),
      items: List<JwcNoticeSummary>.unmodifiable(items),
      hasMore: _boolValue(json['has_more']),
    );
  }

  final String source;
  final int total;
  final int offset;
  final int limit;
  final List<JwcNoticeSummary> items;
  final bool hasMore;

  Map<String, dynamic> toJson() => {
    'source': source,
    'total': total,
    'offset': offset,
    'limit': limit,
    'items': [for (final item in items) item.toJson()],
    'has_more': hasMore,
  };
}

/// 附件元数据。默认模式下只有名称与 URL；开启服务端下载模式时还会带 `file`
/// （本地副本文件名）及大小、状态信息。
class JwcNoticeAttachment {
  const JwcNoticeAttachment({
    required this.name,
    required this.url,
    this.file = '',
    this.bytes,
    this.downloadStatus = '',
  });

  factory JwcNoticeAttachment.fromJson(Map<String, dynamic> json) {
    return JwcNoticeAttachment(
      name: _stringValue(json['name']).trim(),
      url: _stringValue(json['url']).trim(),
      file: _stringValue(json['file']).trim(),
      bytes: _nullableIntValue(json['bytes']),
      downloadStatus: _stringValue(json['download_status']).trim(),
    );
  }

  final String name;
  final String url;
  final String file;
  final int? bytes;
  final String downloadStatus;
}

/// 详情接口返回的完整通知。
class JwcNoticeDetail {
  const JwcNoticeDetail({
    required this.id,
    required this.title,
    required this.date,
    required this.url,
    required this.group,
    required this.groupKey,
    required this.categories,
    required this.summary,
    required this.contentText,
    required this.contentHtml,
    required this.meta,
    required this.attachments,
    required this.hasDetail,
    required this.detailStatus,
    required this.detailError,
  });

  factory JwcNoticeDetail.fromJson(Map<String, dynamic> json) {
    final groupKey = _stringValue(json['group_key']).trim();
    final categories = _stringList(json['categories']);
    final rawAttachments = json['attachments'];
    final attachments = <JwcNoticeAttachment>[];
    if (rawAttachments is List) {
      for (final raw in rawAttachments) {
        if (raw is Map) {
          attachments.add(
            JwcNoticeAttachment.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
    }
    final meta = _stringMap(json['meta']);
    final detailStatus = _stringValue(json['detail_status']).trim();
    return JwcNoticeDetail(
      id: _stringValue(json['id']).trim(),
      title: _stringValue(json['title']).trim(),
      date: _stringValue(json['date']).trim(),
      url: _stringValue(json['url']).trim(),
      group: _stringValue(json['group']).trim(),
      groupKey: groupKey,
      categories: categories.isNotEmpty
          ? categories
          : (groupKey.isEmpty ? const [] : [groupKey]),
      summary: _stringValue(json['summary']).trim(),
      contentText: _stringValue(json['content_text']),
      contentHtml: _stringValue(json['content_html']),
      meta: Map<String, String>.unmodifiable(meta),
      attachments: List<JwcNoticeAttachment>.unmodifiable(attachments),
      hasDetail: _boolValue(json['has_detail']),
      detailStatus: detailStatus.isEmpty ? 'pending' : detailStatus,
      detailError: _stringValue(json['detail_error']).trim(),
    );
  }

  final String id;
  final String title;
  final String date;
  final String url;
  final String group;
  final String groupKey;
  final List<String> categories;
  final String summary;
  final String contentText;
  final String contentHtml;
  final Map<String, String> meta;
  final List<JwcNoticeAttachment> attachments;
  final bool hasDetail;

  /// `ok` / `pending` / `failed` / `external`。
  final String detailStatus;
  final String detailError;

  String get categoryLabel {
    final keys = categories.isNotEmpty
        ? categories
        : (groupKey.isEmpty ? const <String>[] : [groupKey]);
    if (keys.isEmpty) return group;
    return keys.map(jwcNoticeGroupLabel).where((e) => e.isNotEmpty).join(' / ');
  }

  /// 正文中可展示的远程图片（http/https、去重、过滤源站附件小图标）。
  ///
  /// 只用于原生端图片区；Web 端只显示列表，不渲染详情图片。
  List<String> get imageUrls {
    final result = <String>[];
    final pattern = RegExp(
      r'''<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    );
    for (final match in pattern.allMatches(contentHtml)) {
      final raw = (match.group(1) ?? '').trim().replaceAll('&amp;', '&');
      if (raw.isEmpty) continue;
      final uri = Uri.tryParse(raw);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        continue;
      }
      if (uri.path.toLowerCase().contains('/themes/default/images/icon_')) {
        continue;
      }
      if (!result.contains(raw)) result.add(raw);
    }
    return List<String>.unmodifiable(result);
  }
}
