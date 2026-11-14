import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../models/course_outline.dart';

/// 解析本科教务 `kcdg_View.jsp` 的只读课程大纲页。
///
/// 这是学校自己的旧式表单页：基础信息在 `input[name]`，正文在 textarea，
/// 章节在 `tr.kcap`。解析器只做显式白名单映射，不执行页面脚本，也不依赖
/// 页面上的可编辑按钮。
CourseOutlineData? parseOfficialCourseOutlineHtml(
  String html, {
  String? expectedCode,
  String sourceUrl = '',
}) {
  if (html.trim().isEmpty) return null;
  final document = html_parser.parse(html);
  final code = _field(document, 'kcbh');
  final name = _field(document, 'kcmc');
  if (code.isEmpty && name.isEmpty) return null;
  final expected = expectedCode?.trim() ?? '';
  if (expected.isNotEmpty && code.isNotEmpty && expected != code) {
    return null;
  }

  final chapters = _chapters(document);
  final books = _books(document);
  final labs = _labs(document);
  final lecture = _sumHours(chapters, (hours) => hours.lecture);
  final lab = _sumHours(chapters, (hours) => hours.lab);
  final pc = _sumHours(chapters, (hours) => hours.pc);

  final intro = _field(document, 'kcjs');
  final objectives = _field(document, 'jxmb');
  final ideology = _field(document, 'dymb');
  return CourseOutlineData(
    code: code.isEmpty ? expected : code,
    slug: code.isEmpty ? expected : code,
    name: name,
    nameEn: _field(document, 'kcywmc'),
    credit: _field(document, 'xf'),
    department: _field(document, 'kkdw'),
    active: true,
    hasOriginal: true,
    source: sourceUrl,
    isOfficial: true,
    outline: CourseOutlineDetails(
      version: '',
      language: _field(document, 'skyz'),
      category: _field(document, 'kclb'),
      teacher: _field(document, 'fzr'),
      reviewer: _field(document, 'shr'),
      totalHours: _field(document, 'zxs'),
      lectureHours: lecture,
      labHours: lab,
      pcHours: pc,
      examType: _field(document, 'khfs'),
      gradeMode: _field(document, 'cjjz'),
      isSkill: _selectedOptionText(document, 'isskk'),
      examWeight: '',
      goals: _allTextAreas(document, 'mbsm'),
      intro: intro,
      objectives: objectives,
      contents: '',
      ideology: ideology,
    ),
    chapters: chapters,
    books: books,
    labs: labs,
  );
}

String _field(Document document, String name) {
  final input = document.querySelector('input[name="$name"]');
  if (input != null) {
    return _clean(input.attributes['value'] ?? '');
  }
  final textarea = document.querySelector('textarea[name="$name"]');
  if (textarea != null) {
    return _clean(textarea.text);
  }
  final select = document.querySelector('select[name="$name"]');
  if (select != null) {
    return _selectedOptionText(document, name);
  }
  return '';
}

String _selectedOptionText(Document document, String name) {
  final select = document.querySelector('select[name="$name"]');
  if (select == null) return '';
  final selected =
      select.querySelector('option[selected]') ??
      select.querySelector('option[selected="selected"]');
  return _clean(selected?.text ?? '');
}

List<String> _allTextAreas(Document document, String name) {
  return [
    for (final element in document.querySelectorAll('textarea[name="$name"]'))
      if (_clean(element.text).isNotEmpty) _clean(element.text),
  ];
}

List<CourseOutlineChapter> _chapters(Document document) {
  final chapters = <CourseOutlineChapter>[];
  for (final row in document.querySelectorAll('tr.kcap')) {
    final cells = row.querySelectorAll('td');
    final title = _textareaIn(row, 'jxnr');
    if (title.isEmpty && cells.isEmpty) continue;
    final number = cells.isEmpty
        ? '${chapters.length + 1}'
        : _clean(cells.first.text);
    chapters.add(
      CourseOutlineChapter(
        number: number,
        title: title,
        ideology: _textareaIn(row, 'szrrd'),
        hours: CourseOutlineHours(
          lecture: _inputIn(row, 'jk'),
          lab: _inputIn(row, 'sy'),
          pc: _inputIn(row, 'sj'),
          practice: _inputIn(row, 'practice'),
          extra: _inputIn(row, 'kw'),
          total: _chapterTotal(row),
        ),
      ),
    );
  }
  return chapters;
}

String _textareaIn(Element parent, String name) {
  final element = parent.querySelector('textarea[name="$name"]');
  return _clean(element?.text ?? '');
}

String _inputIn(Element parent, String name) {
  final element = parent.querySelector('input[name="$name"]');
  return _clean(element?.attributes['value'] ?? '');
}

String _chapterTotal(Element row) {
  final cells = row.querySelectorAll('td');
  if (cells.length < 8) return '';
  return _clean(cells[cells.length - 1].text);
}

List<CourseOutlineBook> _books(Document document) {
  final titles = document.querySelectorAll('input[name="sm"]');
  final editors = document.querySelectorAll('input[name="zb"]');
  final presses = document.querySelectorAll('input[name="cbs"]');
  final years = document.querySelectorAll('input[name="cbnd"]');
  final books = <CourseOutlineBook>[];
  for (var index = 0; index < titles.length; index++) {
    final title = _clean(titles[index].attributes['value'] ?? '');
    if (title.isEmpty) continue;
    books.add(
      CourseOutlineBook(
        title: title,
        editor: _at(editors, index),
        press: _at(presses, index),
        year: _at(years, index),
        isbn: '',
      ),
    );
  }
  return books;
}

List<CourseOutlineLab> _labs(Document document) {
  final names = document.querySelectorAll('input[name="symc"]');
  final contents = document.querySelectorAll('textarea[name="synr"]');
  final hours = document.querySelectorAll('input[name="syxs"]');
  final types = document.querySelectorAll('select[name="sylx"]');
  final labs = <CourseOutlineLab>[];
  for (var index = 0; index < names.length; index++) {
    final name = _clean(names[index].attributes['value'] ?? '');
    if (name.isEmpty) continue;
    final selected = types.length > index
        ? types[index].querySelector('option[selected]')
        : null;
    labs.add(
      CourseOutlineLab({
        'name': name,
        if (_at(contents, index).isNotEmpty) 'content': _at(contents, index),
        if (_at(hours, index).isNotEmpty) 'hours': _at(hours, index),
        if (_clean(selected?.text ?? '').isNotEmpty)
          'type': _clean(selected?.text ?? ''),
      }),
    );
  }
  return labs;
}

String _at(List<Element> elements, int index) {
  if (index >= elements.length) return '';
  final element = elements[index];
  if (element.localName == 'textarea' ||
      element.localName == 'select' ||
      element.localName == 'option') {
    return _clean(element.text);
  }
  return _clean(element.attributes['value'] ?? '');
}

String _sumHours(
  Iterable<CourseOutlineChapter> chapters,
  String Function(CourseOutlineHours hours) valueOf,
) {
  var sum = 0.0;
  var found = false;
  for (final chapter in chapters) {
    final value = double.tryParse(valueOf(chapter.hours).trim());
    if (value == null) continue;
    sum += value;
    found = true;
  }
  if (!found) return '';
  return sum == sum.roundToDouble() ? '${sum.toInt()}' : sum.toStringAsFixed(2);
}

String _clean(String value) {
  return value
      .replaceAll('\u00a0', ' ')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .trim();
}
