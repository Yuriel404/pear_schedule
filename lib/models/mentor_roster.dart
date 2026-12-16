/// 导师镜像的名单与档案模型。
///
/// 对应镜像的三个资源：
/// - `/data/roster/{yxsh}.json`　学院名单：院系 / 一级学科 / 博导与硕导；
/// - `/data/profile/{key}.json`　导师档案：成对的标签与取值，以及工作经历、
///   发表论文这类自由内容块；
/// - `/data/photo/{key}.webp`　　照片，最长边 720。
///
/// 字段与镜像 `API.md` 第 4.2 至 4.4 节一致。所有取值都是原文，镜像已做过
/// HTML 转义还原与空白清理，这里只做 null 与空串的兜底。
library;

/// 名单里的一个导师。
class MentorRef {
  const MentorRef({
    required this.name,
    required this.isDoctoral,
    this.key = '',
    this.sourceUrl = '',
  });

  /// 姓名，原文保留（页面里的兼职导师会带 `*`，不替用户解释含义）。
  final String name;

  /// 是否出现在「博导：」段落下。
  final bool isDoctoral;

  /// 档案键。档案没取到时镜像不写这个字段，此时为空串，只能去源站看。
  final String key;

  /// 源页面地址。仅在 [key] 为空时用作兜底。
  final String sourceUrl;

  bool get hasProfile => key.isNotEmpty;

  Map<String, Object?> toJson() => {
    'name': name,
    'doctoral': isDoctoral,
    if (key.isNotEmpty) 'key': key,
    if (sourceUrl.isNotEmpty) 'url': sourceUrl,
  };

  static MentorRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final key = raw['key'];
    return MentorRef(
      name: name.trim(),
      isDoctoral: raw['doctoral'] == true,
      key: key is String ? key.trim() : '',
      sourceUrl: _url(raw),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MentorRef &&
      other.name == name &&
      other.key == key &&
      other.isDoctoral == isDoctoral;

  @override
  int get hashCode => Object.hash(name, key, isDoctoral);
}

/// 一个一级学科下挂的导师名单。
class MentorDiscipline {
  const MentorDiscipline({
    required this.department,
    required this.discipline,
    required this.supervisors,
  });

  /// 院系名称。一个学院可能下挂多个院系，与学院名称不一定相同。
  final String department;

  /// 一级学科名称，例如「0812 计算机科学与技术」。
  final String discipline;

  final List<MentorRef> supervisors;

  List<MentorRef> get doctoral => [
    for (final s in supervisors)
      if (s.isDoctoral) s,
  ];

  List<MentorRef> get master => [
    for (final s in supervisors)
      if (!s.isDoctoral) s,
  ];

  Map<String, Object?> toJson() => {
    'department': department,
    'discipline': discipline,
    'supervisors': [for (final s in supervisors) s.toJson()],
  };

  static MentorDiscipline? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final discipline = raw['discipline'];
    final supervisorsRaw = raw['supervisors'];
    if (discipline is! String || supervisorsRaw is! List) return null;
    final supervisors = <MentorRef>[];
    final seen = <String>{};
    for (final item in supervisorsRaw) {
      final ref = MentorRef.fromJson(item);
      // 镜像里同一位导师在同学科可能出现两行，按姓名加档案键去重。
      if (ref == null || !seen.add('${ref.name}|${ref.key}')) continue;
      supervisors.add(ref);
    }
    if (supervisors.isEmpty) return null;
    final department = raw['department'];
    return MentorDiscipline(
      department: department is String ? department.trim() : '',
      discipline: discipline.trim(),
      supervisors: supervisors,
    );
  }
}

/// 一个学院的完整名单。
class MentorRoster {
  const MentorRoster({
    required this.disciplines,
    required this.fetchedAt,
    required this.cachedAt,
    this.yxsh = '',
    this.name = '',
    this.sourceUrl = '',
  });

  final List<MentorDiscipline> disciplines;

  /// 这份内容最后一次变化的时间，内容没变时镜像沿用旧值。界面上的「更新于」
  /// 用它，所以取到的是内容的时间，不是这次请求的时间。
  final DateTime fetchedAt;

  /// 本地取到这份数据的时间。缓存有效期按它算。
  final DateTime cachedAt;

  final String yxsh;

  /// 学院名称。
  final String name;

  /// 源页面地址，用于「在浏览器中打开」。
  final String sourceUrl;

  bool get isEmpty => disciplines.isEmpty;

  /// 院系名称：取第一条的取值。同一页通常只有一个值，学院下挂多个院系时以
  /// 名单里的分组为准，所以界面不必单独显示它。
  String get department =>
      disciplines.isEmpty ? '' : disciplines.first.department;

  int get supervisorCount =>
      disciplines.fold(0, (sum, d) => sum + d.supervisors.length);

  int get doctoralCount =>
      disciplines.fold(0, (sum, d) => sum + d.doctoral.length);

  int get masterCount => disciplines.fold(0, (sum, d) => sum + d.master.length);

  Map<String, Object?> toJson() => {
    'fetchedAt': fetchedAt.toIso8601String(),
    'cachedAt': cachedAt.toIso8601String(),
    if (yxsh.isNotEmpty) 'yxsh': yxsh,
    if (name.isNotEmpty) 'name': name,
    if (sourceUrl.isNotEmpty) 'sourceUrl': sourceUrl,
    'disciplines': [for (final d in disciplines) d.toJson()],
  };

  static MentorRoster? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final disciplinesRaw = raw['disciplines'];
    if (disciplinesRaw is! List) return null;
    final disciplines = <MentorDiscipline>[];
    for (final item in disciplinesRaw) {
      final discipline = MentorDiscipline.fromJson(item);
      if (discipline != null) disciplines.add(discipline);
    }
    if (disciplines.isEmpty) return null;
    return MentorRoster(
      disciplines: disciplines,
      fetchedAt: _time(raw['fetchedAt']),
      cachedAt: _time(raw['cachedAt'] ?? raw['fetchedAt']),
      yxsh: _text(raw['yxsh']),
      name: _text(raw['name']),
      sourceUrl: _url(raw),
    );
  }
}

/// 导师档案里的一组内容。
///
/// 档案正文由若干小节拼成，两种形态都按出现顺序原样保存，不做字段映射：
/// - 基本情况、指导学科：一张标签与取值交错的表格，字段集合随学校配置变化
///   （新增「行政职务」之类），存进 [fields]；
/// - 工作经历、教育经历、发表论文、科研项目等：标题下的自由内容，可能是一段段
///   文字，也可能是一张多列表格（论文的「题目 / 出处」），存进 [items]。
class MentorProfileSection {
  const MentorProfileSection({
    required this.caption,
    this.fields = const [],
    this.items = const [],
  });

  /// 小节标题，例如「指导学科」「工作经历」；基本情况这一组没有标题，为空串。
  final String caption;

  /// 标签与取值。只有键值表形式的小节有。
  final List<MentorProfileField> fields;

  /// 自由内容。只有内容块形式的小节有。
  final List<MentorProfileItem> items;

  bool get isEmpty => fields.isEmpty && items.isEmpty;

  Map<String, Object?> toJson() => {
    'caption': caption,
    if (fields.isNotEmpty)
      'fields': [for (final field in fields) field.toJson()],
    // 条目数量多（发表论文几十条），内联成二维数组，省掉键名的重复。
    if (items.isNotEmpty) 'items': [for (final item in items) item.cells],
  };

  static MentorProfileSection? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final caption = raw['caption'];

    final fields = <MentorProfileField>[];
    for (final item in (raw['fields'] as List? ?? const [])) {
      final field = MentorProfileField.fromJson(item);
      if (field != null) fields.add(field);
    }

    final items = <MentorProfileItem>[];
    for (final item in (raw['items'] as List? ?? const [])) {
      final entry = MentorProfileItem.fromJson(item);
      if (entry != null) items.add(entry);
    }

    if (fields.isEmpty && items.isEmpty) return null;
    return MentorProfileSection(
      caption: caption is String ? caption.trim() : '',
      fields: fields,
      items: items,
    );
  }
}

/// 内容块里的一条：表格的一行，或一段文字。
///
/// [cells] 是这一行按列的文本；段落只有一个单元格。列的含义随小节变化
/// （发表论文是「题目 / 出处」），所以不做语义映射。
class MentorProfileItem {
  const MentorProfileItem({required this.cells});

  final List<String> cells;

  /// 单段文字，没有分列。
  bool get isParagraph => cells.length == 1;

  String get text => cells.join(' ');

  static MentorProfileItem? fromJson(Object? raw) {
    if (raw is! List) return null;
    final cells = <String>[];
    for (final cell in raw) {
      if (cell is! String) return null;
      final text = cell.trim();
      if (text.isNotEmpty) cells.add(text);
    }
    if (cells.isEmpty) return null;
    return MentorProfileItem(cells: cells);
  }

  @override
  bool operator ==(Object other) =>
      other is MentorProfileItem &&
      other.cells.length == cells.length &&
      _sameCells(other.cells);

  bool _sameCells(List<String> other) {
    for (var i = 0; i < cells.length; i++) {
      if (cells[i] != other[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(cells);
}

class MentorProfileField {
  const MentorProfileField({required this.label, required this.value});

  final String label;
  final String value;

  Map<String, Object?> toJson() => {'label': label, 'value': value};

  static MentorProfileField? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final label = raw['label'];
    final value = raw['value'];
    if (label is! String || value is! String) return null;
    final trimmedLabel = label.trim();
    if (trimmedLabel.isEmpty) return null;
    return MentorProfileField(label: trimmedLabel, value: value.trim());
  }
}

/// 导师档案。姓名、学院、学科镜像已单列，页面直接取用，不必再从字段里找。
class MentorProfile {
  const MentorProfile({
    required this.name,
    required this.sections,
    required this.fetchedAt,
    required this.cachedAt,
    this.key = '',
    this.yxsh = '',
    this.college = '',
    this.discipline = '',
    this.doctoral = false,
    this.updatedAt = '',
    this.sourceUrl = '',
  });

  final String name;
  final List<MentorProfileSection> sections;

  /// 这份内容最后一次变化的时间，内容没变时镜像沿用旧值。
  final DateTime fetchedAt;

  /// 本地取到这份数据的时间。缓存有效期按它算。
  final DateTime cachedAt;

  /// 档案键。照片文件名与它相同。
  final String key;

  final String yxsh;

  /// 所属学院名称。
  final String college;

  /// 一级学科名称，带学科代码前缀。
  final String discipline;

  final bool doctoral;

  /// 源页面自己标注的更新日期，`YYYY-MM-DD`，没有标注时为空串。
  final String updatedAt;

  /// 源档案地址，用于「在浏览器中打开」。镜像说明里明确不要直接引用照片地址。
  final String sourceUrl;

  bool get isEmpty => sections.every((section) => section.isEmpty);

  /// 全部字段（跨小节），界面按它渲染键值列表。
  List<MentorProfileField> get fields => [
    for (final section in sections) ...section.fields,
  ];

  /// 「研究方向」的取值；没有这一项时返回 null。
  String? get researchAreas {
    for (final section in sections) {
      for (final field in section.fields) {
        if (field.label.replaceAll(' ', '') == '研究方向') {
          final value = field.value.trim();
          if (value.isNotEmpty) return value;
        }
      }
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'fetchedAt': fetchedAt.toIso8601String(),
    'cachedAt': cachedAt.toIso8601String(),
    'name': name,
    if (key.isNotEmpty) 'key': key,
    if (yxsh.isNotEmpty) 'yxsh': yxsh,
    if (college.isNotEmpty) 'college': college,
    if (discipline.isNotEmpty) 'discipline': discipline,
    if (doctoral) 'doctoral': true,
    if (updatedAt.isNotEmpty) 'updatedAt': updatedAt,
    if (sourceUrl.isNotEmpty) 'sourceUrl': sourceUrl,
    'sections': [for (final section in sections) section.toJson()],
  };

  static MentorProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final sectionsRaw = raw['sections'];
    if (name is! String || sectionsRaw is! List) return null;

    final sections = <MentorProfileSection>[];
    for (final item in sectionsRaw) {
      final section = MentorProfileSection.fromJson(item);
      if (section != null) sections.add(section);
    }
    if (sections.isEmpty) return null;

    return MentorProfile(
      name: name.trim(),
      sections: sections,
      fetchedAt: _time(raw['fetchedAt']),
      cachedAt: _time(raw['cachedAt'] ?? raw['fetchedAt']),
      key: _text(raw['key']),
      yxsh: _text(raw['yxsh']),
      college: _text(raw['college']),
      discipline: _text(raw['discipline']),
      doctoral: raw['doctoral'] == true,
      updatedAt: _text(raw['updatedAt']),
      sourceUrl: _url(raw),
    );
  }
}

String _text(Object? value) => value is String ? value.trim() : '';

/// 源地址。镜像里名单与档案的顶层用 `sourceUrl`，名单里的单个导师用 `url`，
/// 两种都接受；存档统一写 `sourceUrl`。
String _url(Map raw) {
  final value = raw['sourceUrl'] ?? raw['url'];
  return value is String ? value.trim() : '';
}

/// 时间是镜像生成的本地时间，不带时区，按 `Asia/Shanghai` 理解；解析不了时
/// 退回纪元时间，页面会显示成很久以前而不是崩掉。
DateTime _time(Object? value) {
  final text = _text(value);
  if (text.isEmpty) return DateTime.fromMillisecondsSinceEpoch(0);
  return DateTime.tryParse(text) ?? DateTime.fromMillisecondsSinceEpoch(0);
}
