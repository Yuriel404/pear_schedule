/// 学院导师名单与导师详情的模型。
///
/// 数据来自 `gsmis.njust.edu.cn` 的两个页面：
/// - `open/DsDir_View.aspx?yxsh=...`　学院导师名单：院系 / 一级学科 / 博导与硕导姓名；
/// - `open/TutorInfo.aspx?dsbh=...`　　单个导师的档案：成对的标签与取值。
///
/// 两页都在瑞数动态防护后面，只能由真实浏览器内核加载后取 DOM（见
/// `widgets/mentor_web_bridge.dart`），所以这里的字段一律**从 DOM 现场解析**，
/// 不写死任何学院、学科或字段名。
library;

/// 名单里的一个导师。
class MentorRef {
  const MentorRef({
    required this.name,
    required this.url,
    required this.isDoctoral,
  });

  /// 姓名，原文保留（页面里的兼职导师会带 `*`，不替用户解释含义）。
  final String name;

  /// 详情页地址。
  final String url;

  /// 是否出现在「博导：」段落下。
  final bool isDoctoral;

  Map<String, Object?> toJson() => {
    'name': name,
    'url': url,
    'doctoral': isDoctoral,
  };

  static MentorRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final url = raw['url'];
    final doctoral = raw['doctoral'];
    if (name is! String || url is! String) return null;
    final trimmedName = name.trim();
    final trimmedUrl = url.trim();
    if (trimmedName.isEmpty || trimmedUrl.isEmpty) return null;
    return MentorRef(
      name: trimmedName,
      url: trimmedUrl,
      isDoctoral: doctoral == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MentorRef &&
      other.name == name &&
      other.url == url &&
      other.isDoctoral == isDoctoral;

  @override
  int get hashCode => Object.hash(name, url, isDoctoral);
}

/// 一个一级学科下挂的导师名单。
class MentorDiscipline {
  const MentorDiscipline({
    required this.department,
    required this.discipline,
    required this.supervisors,
  });

  /// 院系名称。表格里用 rowspan 合并，解析时按行继承。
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
    final department = raw['department'];
    final discipline = raw['discipline'];
    final supervisorsRaw = raw['supervisors'];
    if (department is! String || discipline is! String) return null;
    if (supervisorsRaw is! List) return null;
    final supervisors = <MentorRef>[];
    for (final item in supervisorsRaw) {
      final ref = MentorRef.fromJson(item);
      if (ref != null) supervisors.add(ref);
    }
    if (supervisors.isEmpty) return null;
    return MentorDiscipline(
      department: department.trim(),
      discipline: discipline.trim(),
      supervisors: supervisors,
    );
  }
}

/// 一个学院的完整名单。
class MentorRoster {
  const MentorRoster({required this.disciplines, required this.fetchedAt});

  final List<MentorDiscipline> disciplines;
  final DateTime fetchedAt;

  bool get isEmpty => disciplines.isEmpty;

  /// 院系名称：取第一条的取值。表格用 rowspan 合并院系，同一页只有这一个值。
  String get department =>
      disciplines.isEmpty ? '' : disciplines.first.department;

  int get supervisorCount =>
      disciplines.fold(0, (sum, d) => sum + d.supervisors.length);

  Map<String, Object?> toJson() => {
    'fetchedAt': fetchedAt.toIso8601String(),
    'disciplines': [for (final d in disciplines) d.toJson()],
  };

  static MentorRoster? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final fetchedAtRaw = raw['fetchedAt'];
    final disciplinesRaw = raw['disciplines'];
    if (fetchedAtRaw is! String || disciplinesRaw is! List) return null;
    final fetchedAt = DateTime.tryParse(fetchedAtRaw);
    if (fetchedAt == null) return null;
    final disciplines = <MentorDiscipline>[];
    for (final item in disciplinesRaw) {
      final discipline = MentorDiscipline.fromJson(item);
      if (discipline != null) disciplines.add(discipline);
    }
    if (disciplines.isEmpty) return null;
    return MentorRoster(disciplines: disciplines, fetchedAt: fetchedAt);
  }
}

/// 导师档案里的一组「标签 + 取值」。
///
/// 详情页是一张标签与取值交错的表格，字段集合随学校配置变化（新增「行政职务」
/// 之类），所以按出现顺序原样保存，不做字段映射。
class MentorProfileSection {
  const MentorProfileSection({required this.caption, required this.fields});

  /// 表格所属的小节标题，例如「指导学科」；识别不出时为空串。
  final String caption;

  final List<MentorProfileField> fields;

  bool get isEmpty => fields.isEmpty;

  Map<String, Object?> toJson() => {
    'caption': caption,
    'fields': [for (final field in fields) field.toJson()],
  };

  static MentorProfileSection? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final caption = raw['caption'];
    final fieldsRaw = raw['fields'];
    if (caption is! String || fieldsRaw is! List) return null;
    final fields = <MentorProfileField>[];
    for (final item in fieldsRaw) {
      final field = MentorProfileField.fromJson(item);
      if (field != null) fields.add(field);
    }
    if (fields.isEmpty) return null;
    return MentorProfileSection(caption: caption.trim(), fields: fields);
  }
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

/// 导师档案。姓名单独提出来，便于页面标题直接使用。
class MentorProfile {
  const MentorProfile({
    required this.name,
    required this.sections,
    required this.fetchedAt,
  });

  final String name;
  final List<MentorProfileSection> sections;

  /// 抓到这份档案的时间。由调用方传入，只用于判断七天缓存是否过期。
  final DateTime fetchedAt;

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
    'name': name,
    'sections': [for (final section in sections) section.toJson()],
  };

  static MentorProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final fetchedAtRaw = raw['fetchedAt'];
    final sectionsRaw = raw['sections'];
    if (name is! String || fetchedAtRaw is! String) return null;
    if (sectionsRaw is! List) return null;
    final fetchedAt = DateTime.tryParse(fetchedAtRaw);
    if (fetchedAt == null) return null;
    final sections = <MentorProfileSection>[];
    for (final item in sectionsRaw) {
      final section = MentorProfileSection.fromJson(item);
      if (section != null) sections.add(section);
    }
    if (sections.isEmpty) return null;
    return MentorProfile(
      name: name.trim(),
      sections: sections,
      fetchedAt: fetchedAt,
    );
  }
}
