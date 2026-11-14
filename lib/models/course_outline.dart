/// `kcdg.njust.store/json/{code}.json` 返回的课程基础信息与教学大纲。
class CourseOutlineData {
  const CourseOutlineData({
    required this.code,
    required this.slug,
    required this.name,
    required this.nameEn,
    required this.credit,
    required this.department,
    required this.active,
    required this.hasOriginal,
    required this.source,
    this.isOfficial = false,
    this.sequence,
    this.outline,
    this.chapters = const [],
    this.books = const [],
    this.labs = const [],
  });

  final String code;
  final String slug;
  final String name;
  final String nameEn;
  final String credit;
  final String department;
  final bool active;
  final bool hasOriginal;
  final String source;
  final bool isOfficial;
  final int? sequence;

  /// 源系统未上传大纲时为 null；课程基础信息仍然可用。
  final CourseOutlineDetails? outline;
  final List<CourseOutlineChapter> chapters;
  final List<CourseOutlineBook> books;
  final List<CourseOutlineLab> labs;

  String get displayName => name.isEmpty ? '未命名课程' : name;

  bool get hasOutline => outline != null;

  int get chapterCount => chapters.length;

  /// 解析单课 JSON。结构不符合预期时抛 [FormatException]。
  static CourseOutlineData fromJson(Object? payload) {
    if (payload is! Map) {
      throw const FormatException('课程大纲顶层不是 JSON 对象');
    }
    final code = _text(payload['code']);
    final name = _text(payload['name']);
    if (code.isEmpty && name.isEmpty) {
      throw const FormatException('课程大纲缺少课程编号和课程名称');
    }

    final outlinePayload = payload['outline'];
    return CourseOutlineData(
      code: code,
      slug: _text(payload['slug']),
      name: name,
      nameEn: _text(payload['nameEn']),
      credit: _text(payload['credit']),
      department: _text(payload['dept']),
      active: payload['active'] != false,
      hasOriginal: payload['hasOriginal'] == true,
      source: _text(payload['source']),
      sequence: _integer(payload['seq']),
      outline: outlinePayload is Map
          ? CourseOutlineDetails.fromJson(outlinePayload)
          : null,
      chapters: _list(payload['chapters'])
          .whereType<Map>()
          .map(CourseOutlineChapter.fromJson)
          .toList(growable: false),
      books: _list(payload['books'])
          .whereType<Map>()
          .map(CourseOutlineBook.fromJson)
          .toList(growable: false),
      labs: _list(
        payload['labs'],
      ).whereType<Map>().map(CourseOutlineLab.fromJson).toList(growable: false),
    );
  }
}

class CourseOutlineDetails {
  const CourseOutlineDetails({
    required this.version,
    required this.language,
    required this.category,
    required this.teacher,
    required this.reviewer,
    required this.totalHours,
    required this.lectureHours,
    required this.labHours,
    required this.pcHours,
    required this.examType,
    required this.gradeMode,
    required this.isSkill,
    required this.examWeight,
    required this.goals,
    required this.intro,
    required this.objectives,
    required this.contents,
    required this.ideology,
  });

  final String version;
  final String language;
  final String category;
  final String teacher;
  final String reviewer;
  final String totalHours;
  final String lectureHours;
  final String labHours;
  final String pcHours;
  final String examType;
  final String gradeMode;
  final String isSkill;
  final String examWeight;
  final List<String> goals;
  final String intro;
  final String objectives;
  final String contents;
  final String ideology;

  factory CourseOutlineDetails.fromJson(Map<dynamic, dynamic> json) {
    return CourseOutlineDetails(
      version: _text(json['version']),
      language: _text(json['lang']),
      category: _text(json['category']),
      teacher: _text(json['teacher']),
      reviewer: _text(json['reviewer']),
      totalHours: _text(json['totalHours']),
      lectureHours: _text(json['lectureHours']),
      labHours: _text(json['labHours']),
      pcHours: _text(json['pcHours']),
      examType: _text(json['examType']),
      gradeMode: _text(json['gradeMode']),
      isSkill: _text(json['isSkill']),
      examWeight: _text(json['examWeight']),
      goals: _list(
        json['goals'],
      ).map(_text).where((item) => item.isNotEmpty).toList(growable: false),
      intro: _text(json['intro']),
      objectives: _text(json['objectives']),
      contents: _text(json['contents']),
      ideology: _text(json['ideology']),
    );
  }
}

class CourseOutlineChapter {
  const CourseOutlineChapter({
    required this.number,
    required this.title,
    required this.ideology,
    required this.hours,
  });

  final String number;
  final String title;
  final String ideology;
  final CourseOutlineHours hours;

  factory CourseOutlineChapter.fromJson(Map<dynamic, dynamic> json) {
    final rawHours = json['hours'];
    return CourseOutlineChapter(
      number: _text(json['no']),
      title: _text(json['title']),
      ideology: _text(json['ideology']),
      hours: rawHours is Map
          ? CourseOutlineHours.fromJson(rawHours)
          : const CourseOutlineHours(),
    );
  }
}

class CourseOutlineHours {
  const CourseOutlineHours({
    this.lecture = '',
    this.lab = '',
    this.pc = '',
    this.practice = '',
    this.extra = '',
    this.total = '',
  });

  final String lecture;
  final String lab;
  final String pc;
  final String practice;
  final String extra;
  final String total;

  factory CourseOutlineHours.fromJson(Map<dynamic, dynamic> json) {
    return CourseOutlineHours(
      lecture: _text(json['lecture']),
      lab: _text(json['lab']),
      pc: _text(json['pc']),
      practice: _text(json['practice']),
      extra: _text(json['extra']),
      total: _text(json['total']),
    );
  }

  String get label {
    final parts = <String>[
      if (_nonZero(lecture)) '讲课 $lecture',
      if (_nonZero(lab)) '实验 $lab',
      if (_nonZero(pc)) '上机 $pc',
      if (_nonZero(practice)) '实践 $practice',
      if (_nonZero(extra)) '课外 $extra',
      if (_nonZero(total)) '合计 $total',
    ];
    return parts.join(' · ');
  }

  static bool _nonZero(String value) {
    final number = num.tryParse(value);
    return value.isNotEmpty && (number == null || number != 0);
  }
}

class CourseOutlineBook {
  const CourseOutlineBook({
    required this.title,
    required this.editor,
    required this.isbn,
    required this.press,
    required this.year,
  });

  final String title;
  final String editor;
  final String isbn;
  final String press;
  final String year;

  factory CourseOutlineBook.fromJson(Map<dynamic, dynamic> json) {
    return CourseOutlineBook(
      title: _text(json['title']),
      editor: _text(json['editor']),
      isbn: _text(json['isbn']),
      press: _text(json['press']),
      year: _text(json['year']),
    );
  }

  String get subtitle => [
    if (editor.isNotEmpty) editor,
    if (press.isNotEmpty) press,
    if (year.isNotEmpty) year,
    if (isbn.isNotEmpty) 'ISBN $isbn',
  ].join(' · ');
}

/// 实验列表在镜像中没有完全固定的字段名，这里保留原始键值，页面按内容展示。
class CourseOutlineLab {
  const CourseOutlineLab(this.fields);

  final Map<String, String> fields;

  factory CourseOutlineLab.fromJson(Map<dynamic, dynamic> json) {
    return CourseOutlineLab({
      for (final entry in json.entries)
        if (_text(entry.key).isNotEmpty &&
            entry.value != null &&
            _text(entry.value).isNotEmpty)
          _text(entry.key): _text(entry.value),
    });
  }

  bool get isEmpty => fields.isEmpty;

  String get title {
    for (final key in const ['name', 'title', 'project', 'item', '实验项目']) {
      final value = fields[key];
      if (value != null && value.isNotEmpty) return value;
    }
    return '实验项目';
  }

  Iterable<MapEntry<String, String>> get details sync* {
    for (final entry in fields.entries) {
      if (const [
        'name',
        'title',
        'project',
        'item',
        '实验项目',
      ].contains(entry.key)) {
        continue;
      }
      yield entry;
    }
  }
}

List<dynamic> _list(Object? value) => value is List ? value : const [];

String _text(Object? value) => value?.toString().trim() ?? '';

int? _integer(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}
