import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/evaluation.dart';

/// 教学评价服务依赖的最小接口。
///
/// 生产实现由 [NjustJwcService] 提供；页面与 ViewModel 只依赖这一层，
/// 测试可注入内存实现，不必构造整套教务会话。
abstract class EvaluationGateway {
  Future<List<EvaluationCategory>> fetchEvaluationCategories();
  Future<EvaluationListPage> fetchEvaluationTasks(EvaluationCategory category);
  Future<EvaluationForm> fetchEvaluationForm(Uri editUri);
  Future<EvaluationSubmitResult> submitEvaluation(
    EvaluationForm form,
    Map<String, String> answers, {
    required bool finalSubmit,
  });
}

abstract final class EvaluationEndpoints {
  static const String baseUrl = 'https://bkjw.njust.edu.cn';
  static const String findPath = '/njlgdx/xspj/xspj_find.do';
  static const String listPath = '/njlgdx/xspj/xspj_list.do';
  static const String editPath = '/njlgdx/xspj/xspj_edit.do';
  static const String savePath = '/njlgdx/xspj/xspj_save.do';

  static const String findUrl = '$baseUrl$findPath';
}

/// 一页评教列表，以及分页表单信息。
class ParsedEvaluationList {
  const ParsedEvaluationList({
    required this.page,
    required this.paginationActionUri,
    required this.paginationFields,
  });

  final EvaluationListPage page;
  final Uri? paginationActionUri;
  final Map<String, String> paginationFields;
}

/// 解析 `xspj_find.do` 里的评价分类链接。
List<EvaluationCategory> parseEvaluationCategories(String html, Uri pageUri) {
  final document = html_parser.parse(html);
  final categories = <EvaluationCategory>[];
  final seen = <String>{};
  final candidates = document.querySelectorAll(
    'a[href], a[onclick], [onclick*="xspj_list.do"]',
  );
  for (final element in candidates) {
    final rawUrls = <String>{};
    for (final attribute in const ['href', 'onclick']) {
      final raw = element.attributes[attribute];
      if (raw == null || !raw.contains('xspj_list.do')) continue;
      final extracted = _extractRawUrl(raw, 'xspj_list.do');
      if (extracted != null) rawUrls.add(extracted);
    }
    if (rawUrls.isEmpty) continue;
    var label = _compact(element.text);
    if (label.isEmpty) {
      label = _compact(
        element.attributes['title'] ?? element.attributes['aria-label'] ?? '',
      );
    }
    if (label.isEmpty) continue;
    for (final raw in rawUrls) {
      final uri = _resolveEvaluationUri(raw, pageUri, '/xspj_list.do');
      if (uri == null) continue;
      final key = uri.toString();
      if (!seen.add(key)) continue;
      categories.add(EvaluationCategory(label: label, listUri: uri));
    }
  }
  return categories;
}

/// 解析 `xspj_list.do` 的课程 / 教师行、总数与分页表单。
ParsedEvaluationList parseEvaluationListHtml(
  String html,
  Uri pageUri, {
  required String categoryLabel,
}) {
  final document = html_parser.parse(html);
  final bodyText = _compact(document.body?.text ?? '');
  final countMatch = RegExp(r'共\s*(\d+)\s*页\s*(\d+)\s*条').firstMatch(bodyText);
  final totalPagesFromPage = countMatch == null
      ? null
      : int.tryParse(countMatch.group(1)!);
  final totalCountFromPage = countMatch == null
      ? null
      : int.tryParse(countMatch.group(2)!);

  final tasks = <EvaluationTask>[];
  final seenTaskIds = <String>{};
  _ListColumns? columns;

  for (final row in document.querySelectorAll('tr')) {
    final cells = _directCells(row);
    if (cells.isEmpty) continue;
    final cellTexts = [for (final cell in cells) _compact(cell.text)];
    final headerColumns = _parseHeaderColumns(cellTexts);
    if (headerColumns != null) {
      columns = headerColumns;
      continue;
    }

    final editUris = _extractEditUris(row, pageUri);
    final effectiveColumns =
        columns ??
        (cells.length >= 8 && editUris.isNotEmpty
            ? const _ListColumns(
                code: 1,
                name: 2,
                teacher: 3,
                score: 4,
                evaluated: 5,
                submitted: 6,
              )
            : null);
    if (effectiveColumns == null) continue;

    final courseName = _cellText(cells, effectiveColumns.name);
    if (courseName.isEmpty) continue;
    final courseCode = _cellText(cells, effectiveColumns.code);
    final teacherName = _cellText(cells, effectiveColumns.teacher);
    final evaluatedText = _cellText(cells, effectiveColumns.evaluated);
    final submittedText = _cellText(cells, effectiveColumns.submitted);
    final totalScore = _parseEvaluationScore(
      _cellText(cells, effectiveColumns.score),
    );
    // “已评”可能只是已保存；“是否提交”列存在时以它为准，避免把保存了部分
    // 答案的课程误当成已提交而排除。只有列表没有该列时才退回“已评”判断。
    final submitted = effectiveColumns.submitted >= 0
        ? _isAffirmative(submittedText)
        : _isAffirmative(evaluatedText);
    final savedOnServer =
        !submitted &&
        effectiveColumns.evaluated >= 0 &&
        _isAffirmative(evaluatedText);
    final status = submitted
        ? EvaluationStatus.submitted
        : (savedOnServer ? EvaluationStatus.saved : EvaluationStatus.pending);
    final editUri = editUris.isEmpty ? null : editUris.first;
    final fallbackId = [
      categoryLabel,
      courseCode,
      courseName,
      teacherName,
    ].join('|');
    final task = EvaluationTask(
      id: editUri?.toString() ?? fallbackId,
      categoryLabel: categoryLabel,
      courseCode: courseCode,
      courseName: courseName,
      teacherName: teacherName,
      status: status,
      editUri: editUri,
      totalScore: totalScore,
    );
    if (!seenTaskIds.add(task.id)) continue;
    tasks.add(task);
  }

  var totalCount = totalCountFromPage ?? tasks.length;
  if (totalCount < tasks.length) totalCount = tasks.length;
  var totalPages = totalPagesFromPage ?? 1;
  if (totalPages < 1) totalPages = 1;
  if (totalCount == 0) totalPages = 1;

  final pagination = _parsePagination(document, pageUri);
  final currentPage = int.tryParse(pagination.fields['pageIndex'] ?? '') ?? 1;

  return ParsedEvaluationList(
    page: EvaluationListPage(
      tasks: tasks,
      totalCount: totalCount,
      totalPages: totalPages,
      currentPage: currentPage < 1 ? 1 : currentPage,
    ),
    paginationActionUri: pagination.actionUri,
    paginationFields: pagination.fields,
  );
}

/// 解析 `xspj_edit.do` 的 `Form1`。
EvaluationForm parseEvaluationFormHtml(String html, Uri pageUri) {
  final document = html_parser.parse(html);
  dom.Element? form = document.querySelector('form#Form1');
  form ??= document.querySelector('form[name="Form1"]');
  if (form == null) {
    for (final candidate in document.querySelectorAll('form')) {
      final hasQuestionRadio = candidate
          .querySelectorAll('input[type="radio"]')
          .any(
            (input) => (input.attributes['name'] ?? '').startsWith('pj0601id_'),
          );
      if (hasQuestionRadio) {
        form = candidate;
        break;
      }
    }
  }
  if (form == null) {
    throw const EvaluationException('未找到评教表单');
  }

  final actionRaw = (form.attributes['action'] ?? '').trim();
  final actionUri = actionRaw.isEmpty ? pageUri : pageUri.resolve(actionRaw);
  if (!_isEvaluationUri(actionUri, '/xspj_save.do')) {
    throw const EvaluationException('评教表单提交地址异常');
  }

  final hiddenFields = <EvaluationHiddenField>[];
  final hiddenValues = <String, String>{};
  final radiosByName = <String, List<dom.Element>>{};
  for (final input in form.querySelectorAll('input')) {
    final type = (input.attributes['type'] ?? 'text').toLowerCase();
    final name = (input.attributes['name'] ?? '').trim();
    if (name.isEmpty) continue;
    if (type == 'hidden') {
      final value = input.attributes['value'] ?? '';
      hiddenFields.add(EvaluationHiddenField(name, value));
      hiddenValues.putIfAbsent(name, () => value);
    } else if (type == 'radio' && name.startsWith('pj0601id_')) {
      radiosByName.putIfAbsent(name, () => <dom.Element>[]).add(input);
    }
  }

  final questions = <EvaluationQuestion>[];
  for (final group in radiosByName.entries) {
    final key = group.key.substring('pj0601id_'.length);
    if (key.isEmpty) continue;
    final radios = group.value;
    final options = <EvaluationOption>[];
    String? selectedValue;
    for (final radio in radios) {
      final value = radio.attributes['value'] ?? '';
      if (value.isEmpty) continue;
      final score =
          double.tryParse(hiddenValues['pj0601fz_${key}_$value'] ?? '') ?? 0;
      options.add(
        EvaluationOption(
          label: _optionLabel(radio),
          value: value,
          score: score,
        ),
      );
      if (_isChecked(radio)) selectedValue ??= value;
    }
    if (options.isEmpty) continue;
    var maxScore = 0.0;
    for (final option in options) {
      if (option.score > maxScore) maxScore = option.score;
    }
    var text = _questionText(radios.first);
    if (text.isEmpty) text = '题目 ${questions.length + 1}';
    questions.add(
      EvaluationQuestion(
        key: key,
        text: text,
        options: options,
        maxScore: maxScore,
        selectedValue: selectedValue,
      ),
    );
  }
  if (questions.isEmpty) {
    throw const EvaluationException('评教表单中没有题目');
  }
  return EvaluationForm(
    actionUri: actionUri,
    hiddenFields: hiddenFields,
    questions: questions,
  );
}

/// 按浏览器表单语义组装保存 / 提交请求体。
///
/// 保留全部 hidden 字段（包含重复的 `pj06xh` 和每个选项的分值字段），
/// 只写入 `issubmit` 与每题选中的 `pj0601id_*`，不发送页面上的保存 / 提交
/// 按钮字段。
List<MapEntry<String, String>> buildEvaluationSubmitFields(
  EvaluationForm form,
  Map<String, String> answers, {
  required bool finalSubmit,
}) {
  if (!isEvaluationComplete(form, answers)) {
    throw const EvaluationException('还有题目未选');
  }
  final fields = <MapEntry<String, String>>[];
  var issubmitWritten = false;
  for (final hidden in form.hiddenFields) {
    if (hidden.name == 'issubmit') {
      if (issubmitWritten) continue;
      fields.add(MapEntry('issubmit', finalSubmit ? '1' : '0'));
      issubmitWritten = true;
    } else {
      fields.add(MapEntry(hidden.name, hidden.value));
    }
  }
  if (!issubmitWritten) {
    fields.add(MapEntry('issubmit', finalSubmit ? '1' : '0'));
  }
  for (final question in form.questions) {
    final value = answers[question.key];
    if (value == null || question.selectedIndex(value) == null) {
      throw const EvaluationException('还有题目未选');
    }
    fields.add(MapEntry('pj0601id_${question.key}', value));
  }
  return fields;
}

/// 判断 `xspj_save.do` 的 HTTP 响应是否成功。
EvaluationSubmitResult parseEvaluationSubmitResult({
  required int statusCode,
  required String body,
  required bool finalSubmit,
}) {
  final alertMessages = <String>[];
  final alertPattern = RegExp(
    r'''alert\s*\(\s*(['"])(.*?)\1\s*\)''',
    dotAll: true,
  );
  for (final match in alertPattern.allMatches(body)) {
    final message = _compact(_decodeJsEscapes(match.group(2) ?? ''));
    if (message.isNotEmpty) alertMessages.add(message);
  }

  final trimmedBody = body.trim();
  if (trimmedBody.startsWith('{')) {
    try {
      final decoded = jsonDecode(trimmedBody);
      if (decoded is Map) {
        final success = decoded['success'];
        final message = (decoded['message'] ?? decoded['msg'] ?? '').toString();
        if (success is bool) {
          return EvaluationSubmitResult(
            success: success && statusCode >= 200 && statusCode < 300,
            message: _compact(message).isEmpty
                ? (success ? (finalSubmit ? '已提交' : '已保存') : '操作失败')
                : _compact(message),
            finalSubmit: finalSubmit,
          );
        }
      }
    } catch (_) {
      // 不是 JSON，继续按 HTML / 纯文本判断。
    }
  }

  final document = html_parser.parse(body);
  final visibleText = _compact(document.body?.text ?? '');
  final resultText = alertMessages.isNotEmpty
      ? alertMessages.join(' ')
      : visibleText;

  if (statusCode < 200 || statusCode >= 300) {
    return EvaluationSubmitResult(
      success: false,
      message: alertMessages.isNotEmpty
          ? alertMessages.first
          : '请求失败（HTTP $statusCode）',
      finalSubmit: finalSubmit,
    );
  }

  final failurePatterns = <String>[
    '保存失败',
    '提交失败',
    '操作失败',
    '失败',
    '错误',
    '异常',
    '未登录',
    '请登录',
    '非法',
    '不能',
    '无权',
    '重复提交',
  ];
  for (final keyword in failurePatterns) {
    if (!resultText.contains(keyword)) continue;
    final matched = _messageContaining(resultText, keyword);
    return EvaluationSubmitResult(
      success: false,
      message: matched.isEmpty ? '操作失败' : matched,
      finalSubmit: finalSubmit,
    );
  }

  if (resultText.contains('成功') ||
      resultText.contains('保存完成') ||
      resultText.contains('提交完成') ||
      resultText.contains('操作完成')) {
    return EvaluationSubmitResult(
      success: true,
      message: resultText.isEmpty
          ? (finalSubmit ? '已提交' : '已保存')
          : _firstMessage(resultText),
      finalSubmit: finalSubmit,
    );
  }

  if (resultText.isEmpty) {
    return EvaluationSubmitResult(
      success: true,
      message: finalSubmit ? '已提交' : '已保存',
      finalSubmit: finalSubmit,
    );
  }

  return EvaluationSubmitResult(
    success: false,
    message: '未识别到教务返回结果',
    finalSubmit: finalSubmit,
  );
}

class _ListColumns {
  const _ListColumns({
    required this.code,
    required this.name,
    required this.teacher,
    required this.score,
    required this.evaluated,
    required this.submitted,
  });

  final int code;
  final int name;
  final int teacher;
  final int score;
  final int evaluated;
  final int submitted;
}

_ListColumns? _parseHeaderColumns(List<String> cells) {
  int? code;
  int? name;
  int? teacher;
  int? score;
  int? evaluated;
  int? submitted;
  for (var i = 0; i < cells.length; i++) {
    final text = cells[i].replaceAll(' ', '');
    if (text.isEmpty) continue;
    if (code == null && (text.contains('课程编号') || text.contains('课程号'))) {
      code = i;
    }
    if (name == null &&
        (text.contains('课程名称') || text == '课程名' || text == '课程')) {
      name = i;
    }
    if (teacher == null &&
        (text.contains('授课教师') ||
            text.contains('任课教师') ||
            text == '教师' ||
            text.contains('老师'))) {
      teacher = i;
    }
    if (score == null &&
        (text.contains('总评分') || text.contains('评价总分') || text == '总分')) {
      score = i;
    }
    if (evaluated == null && text.contains('已评')) evaluated = i;
    if (submitted == null &&
        (text.contains('是否提交') || text == '提交状态' || text == '提交')) {
      submitted = i;
    }
  }
  if (name == null) return null;
  return _ListColumns(
    code: code ?? -1,
    name: name,
    teacher: teacher ?? -1,
    score: score ?? -1,
    evaluated: evaluated ?? -1,
    submitted: submitted ?? -1,
  );
}

double? _parseEvaluationScore(String raw) {
  if (raw.trim().isEmpty) return null;
  final normalized = raw.replaceAll(',', '.');
  final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(normalized);
  if (match == null) return null;
  final value = double.tryParse(match.group(0)!);
  if (value == null || value <= 0) return null;
  return value;
}

List<dom.Element> _directCells(dom.Element row) {
  return [
    for (final child in row.children)
      if (child.localName == 'td' || child.localName == 'th') child,
  ];
}

String _cellText(List<dom.Element> cells, int index) {
  if (index < 0 || index >= cells.length) return '';
  return _compact(cells[index].text);
}

bool _isAffirmative(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return false;
  if (text == '0' ||
      text == '否' ||
      text.contains('未') ||
      text == '×' ||
      text == 'N' ||
      text.toLowerCase() == 'no' ||
      text.toLowerCase() == 'false') {
    return false;
  }
  return text == '1' ||
      text == '是' ||
      text == '√' ||
      text == '✓' ||
      text.contains('已提交') ||
      text.contains('已评') ||
      text.contains('提交') ||
      text.contains('完成');
}

({Uri? actionUri, Map<String, String> fields}) _parsePagination(
  dom.Document document,
  Uri pageUri,
) {
  dom.Element? form;
  for (final candidate in document.querySelectorAll('form')) {
    if (candidate.querySelector('input[name="pageIndex"]') != null) {
      form = candidate;
      break;
    }
  }
  if (form == null) return (actionUri: null, fields: const {});

  final rawAction = (form.attributes['action'] ?? '').trim();
  Uri? actionUri;
  if (rawAction.isEmpty) {
    actionUri = pageUri;
  } else {
    actionUri = _resolveEvaluationUri(rawAction, pageUri, '/xspj_list.do');
  }
  final fields = <String, String>{};
  for (final input in form.querySelectorAll('input[name]')) {
    final name = (input.attributes['name'] ?? '').trim();
    if (name.isEmpty) continue;
    final type = (input.attributes['type'] ?? 'text').toLowerCase();
    if (const {'submit', 'button', 'reset', 'image', 'file'}.contains(type)) {
      continue;
    }
    if ((type == 'radio' || type == 'checkbox') && !_isChecked(input)) continue;
    fields[name] = input.attributes['value'] ?? '';
  }
  if (!fields.containsKey('pageIndex')) fields['pageIndex'] = '1';
  return (actionUri: actionUri, fields: fields);
}

List<Uri> _extractEditUris(dom.Element element, Uri pageUri) {
  final seen = <String>{};
  final result = <Uri>[];
  final rawList = <String>[];
  for (final node in element.querySelectorAll('[href], [onclick]')) {
    for (final attribute in const ['href', 'onclick']) {
      final raw = node.attributes[attribute];
      if (raw == null || !raw.contains('xspj_edit.do')) continue;
      final extracted = _extractRawUrl(raw, 'xspj_edit.do');
      if (extracted != null) rawList.add(extracted);
    }
  }
  final outer = element.outerHtml;
  final inlinePattern = RegExp(r'''/njlgdx/xspj/xspj_edit\.do[^'"\s<>)]*''');
  for (final match in inlinePattern.allMatches(outer)) {
    final raw = match.group(0);
    if (raw != null) rawList.add(raw);
  }
  for (final raw in rawList) {
    final uri = _resolveEvaluationUri(raw, pageUri, '/xspj_edit.do');
    if (uri == null) continue;
    final key = uri.toString();
    if (!seen.add(key)) continue;
    result.add(uri);
  }
  return result;
}

String _questionText(dom.Element radio) {
  dom.Element? current = radio.parent;
  while (current != null) {
    if (current.localName == 'tr') {
      final cells = _directCells(current);
      if (cells.length >= 2) {
        final text = _compact(cells.first.text);
        if (text.isNotEmpty) return text;
      }
      break;
    }
    current = current.parent;
  }
  return '';
}

String _optionLabel(dom.Element radio) {
  final siblings = radio.parentNode?.nodes;
  if (siblings != null) {
    final index = siblings.indexOf(radio);
    for (var i = index + 1; i < siblings.length; i++) {
      final sibling = siblings[i];
      if (sibling is dom.Text || sibling is dom.Element) {
        final text = _compact(sibling.text ?? '');
        if (text.isNotEmpty) return text;
      }
    }
  }
  final fallback = _compact(
    radio.attributes['aria-label'] ?? radio.attributes['title'] ?? '',
  );
  return fallback;
}

bool _isChecked(dom.Element input) {
  return input.attributes.containsKey('checked');
}

String? _extractRawUrl(String raw, String marker) {
  final index = raw.indexOf(marker);
  if (index < 0) return null;
  var end = index;
  const stops = {'"', "'", ' ', '\t', '\r', '\n', ')', '>', '<', '`'};
  while (end < raw.length && !stops.contains(raw[end])) {
    end++;
  }
  final value = raw.substring(index, end);
  return value.isEmpty ? null : value;
}

Uri? _resolveEvaluationUri(String raw, Uri pageUri, String pathSuffix) {
  final decoded = _htmlUnescape(raw.trim());
  Uri? uri;
  try {
    uri = pageUri.resolve(decoded);
  } catch (_) {
    return null;
  }
  if (!_isEvaluationUri(uri, pathSuffix)) return null;
  return uri;
}

bool _isEvaluationUri(Uri uri, String pathSuffix) {
  return uri.scheme == 'https' &&
      uri.host == 'bkjw.njust.edu.cn' &&
      uri.path.startsWith('/njlgdx/xspj/') &&
      uri.path.endsWith(pathSuffix);
}

String _compact(String value) {
  return value.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _htmlUnescape(String value) {
  return value
      .replaceAll('&amp;', '&')
      .replaceAll('&#38;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#34;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}

String _decodeJsEscapes(String value) {
  var result = value.replaceAllMapped(
    RegExp(r'\\u([0-9a-fA-F]{4})'),
    (match) => String.fromCharCode(int.parse(match.group(1)!, radix: 16)),
  );
  result = result
      .replaceAll(r'\/', '/')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '\r')
      .replaceAll(r'\t', '\t')
      .replaceAll(r'\"', '"')
      .replaceAll(r"\'", "'");
  return _htmlUnescape(result);
}

String _firstMessage(String value) {
  final trimmed = _compact(value);
  if (trimmed.length <= 120) return trimmed;
  return '${trimmed.substring(0, 120)}…';
}

String _messageContaining(String value, String keyword) {
  final index = value.indexOf(keyword);
  if (index < 0) return _firstMessage(value);
  final start = index > 24 ? index - 24 : 0;
  final end = (index + keyword.length + 48).clamp(0, value.length);
  return _firstMessage(value.substring(start, end));
}
