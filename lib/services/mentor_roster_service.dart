import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/mentor_roster.dart';

/// 页面结构解析失败。页面改版、或拿到的其实是拦截页时抛出。
class MentorParseException implements Exception {
  const MentorParseException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 解析 `gsmis.njust.edu.cn` 的导师名单与导师档案。
///
/// 两个页面都由服务端渲染成表格，DOM 直接可解析；难点只在**拿到 DOM**
/// （瑞数防护需要真实浏览器内核，见 `widgets/mentor_web_bridge.dart`）。
///
/// 解析规则全部基于页面结构特征，不依赖任何学院、学科、字段名的字面值：
/// - 名单页：三列表格（院系 / 一级学科 / 导师名单），院系与学科用 `rowspan`
///   合并，浏览器 DOM 里只在第一行保留该单元格，所以按行顺序继承；
/// - 档案页：标签格通过 `text-align: center` 标记，紧随其后的非居中格是取值。
class MentorRosterService {
  const MentorRosterService();

  /// 名单页里识别「这是名单表」的依据：详情链接的路径片段。
  static const String _detailLinkMarker = 'TutorInfo.aspx';

  /// 解析学院名单。
  ///
  /// [pageUrl] 用于把相对链接补成绝对地址。解析不到任何学科时抛
  /// [MentorParseException]，由页面显示可重试的错误。
  List<MentorDiscipline> parseRoster(String html, {required Uri pageUrl}) {
    final document = html_parser.parse(html);
    final table = _pickRosterTable(document);
    if (table == null) {
      throw const MentorParseException('页面里没有找到导师名单表格');
    }

    final result = <MentorDiscipline>[];
    // 院系与学科用 rowspan 合并，浏览器 DOM 里只在第一行保留该单元格，
    // 后续行拿不到，所以要按行继承。
    var department = '';

    for (final row in _directRows(table)) {
      final cells = _cellsOf(row);
      if (cells.isEmpty || _isHeaderRow(cells)) continue;

      dom.Element? disciplineCell;
      dom.Element? rosterCell;
      if (cells.length >= 3) {
        final value = _clean(cells[0].text);
        if (value.isNotEmpty) department = value;
        disciplineCell = cells[1];
        rosterCell = cells[2];
      } else if (cells.length == 2) {
        disciplineCell = cells[0];
        rosterCell = cells[1];
      } else {
        // 只有一列的行不是数据行（表头、空白行、分隔行）。
        continue;
      }

      final discipline = _clean(disciplineCell.text);
      if (discipline.isEmpty) continue;

      final supervisors = _collectSupervisors(rosterCell, pageUrl);
      if (supervisors.isEmpty) continue;

      if (!_mergeInto(result, department, discipline, supervisors)) {
        result.add(
          MentorDiscipline(
            department: department,
            discipline: discipline,
            supervisors: supervisors,
          ),
        );
      }
    }

    if (result.isEmpty) {
      throw const MentorParseException('名单表格里没有解析到导师');
    }
    return result;
  }

  /// 解析导师档案。解析不到任何字段时抛 [MentorParseException]。
  ///
  /// [fetchedAt] 由调用方给出（抓取的时刻），解析本身不读时钟。
  MentorProfile parseProfile(String html, {required DateTime fetchedAt}) {
    final document = html_parser.parse(html);
    final sections = <MentorProfileSection>[];
    String? caption;

    // 按文档顺序遍历：记住最近一个加粗小标题，遇到叶子表格就收一组键值。
    for (final element in document.querySelectorAll('*')) {
      final name = element.localName;
      if (name == 'table') {
        if (_containsTable(element)) continue;
        final fields = _collectFields(element);
        if (fields.isEmpty) continue;
        sections.add(
          MentorProfileSection(caption: caption ?? '', fields: fields),
        );
        caption = null;
        continue;
      }
      if (name == 'span' && _isBold(element)) {
        final text = _clean(element.text);
        // 标题通常很短（学科、工作经历之类），过长的加粗文本不是标题。
        if (text.isNotEmpty && text.length <= 12) caption = text;
      }
    }

    if (sections.isEmpty) {
      throw const MentorParseException('档案页里没有解析到字段');
    }

    return MentorProfile(
      name: _pickName(sections),
      sections: sections,
      fetchedAt: fetchedAt,
    );
  }

  /// 表格的直属单元格。`th` 只在表头出现，一并收进来由 [_isHeaderRow] 排除。
  List<dom.Element> _cellsOf(dom.Element row) => [
    for (final child in row.children)
      if (child.localName == 'td' || child.localName == 'th') child,
  ];

  /// 表头行：含列标题文字，或整行都是 `th`。
  bool _isHeaderRow(List<dom.Element> cells) {
    var allHeaderCells = true;
    for (final cell in cells) {
      if (cell.localName != 'th') allHeaderCells = false;
      final text = _clean(cell.text);
      if (text.contains('导师名单') || text.contains('一级学科')) return true;
    }
    return allHeaderCells;
  }

  /// 只取属于这张表自己的 `<tr>`，不深入嵌套表格。
  List<dom.Element> _directRows(dom.Element table) {
    final rows = <dom.Element>[];
    for (final section in table.children) {
      if (section.localName == 'tr') {
        rows.add(section);
        continue;
      }
      if (section.localName != 'tbody' && section.localName != 'thead') {
        continue;
      }
      for (final row in section.children) {
        if (row.localName == 'tr') rows.add(row);
      }
    }
    return rows;
  }

  /// 在页面里挑出名单表：包含导师详情链接最多的那张。
  dom.Element? _pickRosterTable(dom.Document document) {
    dom.Element? best;
    var bestCount = 0;
    for (final table in document.querySelectorAll('table')) {
      var count = 0;
      for (final anchor in table.querySelectorAll('a[href]')) {
        if ((anchor.attributes['href'] ?? '').contains(_detailLinkMarker)) {
          count++;
        }
      }
      if (count > bestCount) {
        bestCount = count;
        best = table;
      }
    }
    return best;
  }

  /// 收集一个单元格里的导师。
  ///
  /// 单元格文本形如「博导：<a>甲</a> <a>乙</a> 硕导：<a>丙</a>」，因此按文档
  /// 顺序遍历节点，遇到「博导 / 硕导」文本就切换归属，遇到链接就记一个人。
  List<MentorRef> _collectSupervisors(dom.Element cell, Uri pageUrl) {
    final refs = <MentorRef>[];
    bool? isDoctoral;

    void visit(dom.Node node) {
      if (node is dom.Text) {
        final text = node.text;
        if (text.contains('硕导')) {
          isDoctoral = false;
        } else if (text.contains('博导')) {
          isDoctoral = true;
        }
        return;
      }
      if (node is dom.Element) {
        if (node.localName == 'a') {
          final href = node.attributes['href'];
          final name = _clean(node.text);
          if (href != null && name.isNotEmpty) {
            final url = _resolve(pageUrl, href);
            if (url != null) {
              refs.add(
                MentorRef(
                  name: name,
                  url: url,
                  isDoctoral: isDoctoral ?? false,
                ),
              );
            }
          }
          return;
        }
        for (final child in node.nodes) {
          visit(child);
        }
      }
    }

    visit(cell);
    return refs;
  }

  /// 同一学科可能被拆成多行（博导一行、硕导一行），合并到同一条记录里。
  bool _mergeInto(
    List<MentorDiscipline> target,
    String department,
    String discipline,
    List<MentorRef> supervisors,
  ) {
    for (final existing in target) {
      if (existing.discipline != discipline ||
          existing.department != department) {
        continue;
      }
      final merged = [...existing.supervisors];
      for (final ref in supervisors) {
        if (!merged.any((item) => item.url == ref.url)) merged.add(ref);
      }
      target[target.indexOf(existing)] = MentorDiscipline(
        department: department,
        discipline: discipline,
        supervisors: merged,
      );
      return true;
    }
    return false;
  }

  /// 表格是否是叶子表格（不再嵌套表格）。只解析叶子表格，避免布局表格重复。
  bool _containsTable(dom.Element table) {
    for (final child in table.querySelectorAll('table')) {
      if (!identical(child, table)) return true;
    }
    return false;
  }

  /// 把一行里交错的标签格与取值格配对。
  ///
  /// 标签格的特征是 `text-align: center`，取值格是左对齐或未指定对齐方式。
  List<MentorProfileField> _collectFields(dom.Element table) {
    final fields = <MentorProfileField>[];
    for (final row in table.querySelectorAll('tr')) {
      String? label;
      for (final child in row.children) {
        final tag = child.localName;
        if (tag != 'td' && tag != 'th') continue;

        final text = _clean(child.text);
        final style = (child.attributes['style'] ?? '').replaceAll(' ', '');
        final centered = style.contains('text-align:center');

        if (centered) {
          if (text.isNotEmpty) label = text;
          continue;
        }
        if (label == null) continue;
        if (text.isEmpty) {
          label = null;
          continue;
        }
        fields.add(MentorProfileField(label: label, value: text));
        label = null;
      }
    }
    return fields;
  }

  bool _isBold(dom.Element element) {
    final style = (element.attributes['style'] ?? '').replaceAll(' ', '');
    return style.contains('font-weight:bold') ||
        style.contains('font-weight:700');
  }

  /// 姓名取第一组键值里标签为「姓名」的项；识别不出时返回空串。
  String _pickName(List<MentorProfileSection> sections) {
    for (final section in sections) {
      for (final field in section.fields) {
        if (field.label.replaceAll(' ', '') == '姓名') return field.value;
      }
    }
    return '';
  }

  static String _clean(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String? _resolve(Uri base, String href) {
    try {
      final uri = base.resolve(href.trim());
      if (uri.scheme != 'http' && uri.scheme != 'https') return null;
      return uri.toString();
    } on FormatException {
      return null;
    }
  }
}
