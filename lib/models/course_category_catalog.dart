/// 选修课分类表（`xxk.json`）里的一条记录。
class CourseCategoryEntry {
  const CourseCategoryEntry({
    required this.courseCode,
    required this.courseName,
    required this.category,
  });

  final String courseCode;
  final String courseName;
  final String category;
}

/// `xxk.json` 的解析结果与匹配入口。
///
/// 注意：本类服务于**选课页**（远端 `xxk.json`），与
/// `services/course_category_catalog.dart` 的同名类不是一份数据——后者从本地
/// asset 读课程号→类别映射，供学期报告使用。两者仅靠 import 路径区分，改动时
/// 先确认 import。
///
/// 远端结构按版本分成独立文件（如 `xxk_2022.json` / `xxk.json`），每份都是
/// 扁平数组 `[{course_code, course_name, category}]`；首两行分别是表头
/// （`课程号 / 课程名 / 2026版分类` 等）和采集时间备注（`备注说明 / 采集时间 /
/// 2026-09-08`）。这里按内容而不是行号剔除脏行——文件由人工导出，行数随时
/// 可能变。版本选择由调用方在取数前完成，本类只负责解析单一版本。
///
/// 匹配规则（按优先级）：
/// 1. 课程号精确匹配；
/// 2. 课程名归一化后匹配（全半角括号、空白、罗马数字、大小写差异忽略）。
///
/// 同一课程号/课程名在表里对应多个类别时**不替用户挑一个**：不建立该键的
/// 映射，课程会落到「未分类」并在界面上照常展示。
class CourseCategoryCatalog {
  CourseCategoryCatalog._({
    required this.entries,
    required Map<String, String> byCode,
    required Map<String, String> byName,
  }) : _byCode = byCode,
       _byName = byName;

  /// 参与匹配的有效记录（已剔除表头与备注行）。
  final List<CourseCategoryEntry> entries;

  final Map<String, String> _byCode;
  final Map<String, String> _byName;

  /// 未匹配到任何类别时的展示名。
  static const String unclassifiedLabel = '未分类';

  int get length => entries.length;

  /// 解析远端 JSON；结构不符或没有任何有效记录时返回 null。
  ///
  /// 与项目里其它远端模型一致：**不抛异常**，由调用方决定怎么提示。
  static CourseCategoryCatalog? tryParse(Object? payload) {
    if (payload is! List) {
      return null;
    }

    final entries = <CourseCategoryEntry>[];
    final codeCategories = <String, Set<String>>{};
    final nameCategories = <String, Set<String>>{};

    for (final item in payload) {
      if (item is! Map) {
        continue;
      }
      final code = _text(item['course_code']);
      final name = _text(item['course_name']);
      final category = _text(item['category']);
      if (code.isEmpty || name.isEmpty || category.isEmpty) {
        continue;
      }
      if (code == '课程号' || name == '课程名' || code == '备注说明') {
        continue;
      }
      if (category == '2026版分类' || _dateOnly.hasMatch(category)) {
        continue;
      }

      entries.add(
        CourseCategoryEntry(
          courseCode: code,
          courseName: name,
          category: category,
        ),
      );
      codeCategories.putIfAbsent(code, () => <String>{}).add(category);
      final normalized = normalizeCourseName(name);
      if (normalized.isNotEmpty) {
        nameCategories.putIfAbsent(normalized, () => <String>{}).add(category);
      }
    }

    if (entries.isEmpty) {
      return null;
    }

    return CourseCategoryCatalog._(
      entries: List.unmodifiable(entries),
      byCode: _unambiguous(codeCategories),
      byName: _unambiguous(nameCategories),
    );
  }

  /// 按课程号优先、课程名兜底返回类别；匹配不到返回 null。
  String? categoryOf({String courseCode = '', String courseName = ''}) {
    final code = courseCode.trim();
    if (code.isNotEmpty) {
      final matched = _byCode[code];
      if (matched != null) {
        return matched;
      }
    }
    final normalized = normalizeCourseName(courseName);
    if (normalized.isEmpty) {
      return null;
    }
    return _byName[normalized];
  }
}

/// 只保留「所有记录都指向同一个类别」的键。
Map<String, String> _unambiguous(Map<String, Set<String>> source) {
  return {
    for (final entry in source.entries)
      if (entry.value.length == 1) entry.key: entry.value.first,
  };
}

String _text(Object? value) => value?.toString().trim() ?? '';

final RegExp _dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _whitespace = RegExp(r'\s+');
const Map<String, String> _romanNumerals = {
  'Ⅰ': 'I',
  'Ⅱ': 'II',
  'Ⅲ': 'III',
  'Ⅳ': 'IV',
  'Ⅴ': 'V',
  'Ⅵ': 'VI',
  'Ⅶ': 'VII',
  'Ⅷ': 'VIII',
  'Ⅸ': 'IX',
  'Ⅹ': 'X',
};

/// 课程名归一化：只抹平「排版差异」，不改动实际词序与标点语义。
String normalizeCourseName(String raw) {
  var name = raw.trim();
  name = name
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll('【', '[')
      .replaceAll('】', ']')
      .replaceAll('　', '');
  name = name.replaceAll(_whitespace, '');
  for (final entry in _romanNumerals.entries) {
    name = name.replaceAll(entry.key, entry.value);
  }
  return name.toLowerCase();
}
