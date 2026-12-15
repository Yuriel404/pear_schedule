import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/experiment_task.dart';
import 'diagnostic_sink.dart';
import 'njust_session.dart';
import 'session_exception.dart';
import 'session_persistence.dart';

/// 实验教学管理系统（syjx）客户端。只读。
///
/// 接口契约见 `docs/实验教学管理系统接口.md`，改这里之前先读那份文档。
/// 四条必须遵守的规则：
///
/// 1. 登录是两段式：先用 ehall2 的 `serviceShow` 取带 `gid_` 的入口，
///    再让 `mod_auth_cas` 发起 CAS 回跳。**必须自动跟随全部跳转**，
///    手工拼 ticket 会一直停在「您已长时间没有操作本系统」。
/// 2. 业务页失效时 HTTP 状态码仍是 200，正文是 99 字节的 alert 脚本，
///    只能看正文判断。
/// 3. 全站是 ASP.NET WebForms，查询靠整页 POST 回发，
///    `__VIEWSTATE` 每次响应都会更新，必须用上一次响应的值。
/// 4. 只提交 `ddlxq` / `ddlkc` 两个下拉框。选课、预约、保存类控件一律不碰。
class SyjxService {
  SyjxService({
    NjustSession? session,
    DiagnosticSink? diagnostics,
    SessionPersistence? sessionPersistence,
  }) : _session = session ?? NjustSession(diagnostics: diagnostics),
       _diagnostics = diagnostics,
       _sessionPersistence = sessionPersistence;

  final NjustSession _session;
  final DiagnosticSink? _diagnostics;
  final SessionPersistence? _sessionPersistence;

  static const String _base = 'https://syjx.njust.edu.cn';
  static const String _ehall2 = 'https://ehall2.njust.edu.cn';
  static const String _idsLoginUrl =
      'https://ids.njust.edu.cn/authserver/login'
      '?service=https%3A%2F%2Fehall2.njust.edu.cn%2Flogin';

  /// ehall2 门户里「实验教学管理系统」的服务 ID。
  static const String _serviceId = '854314247189184512';

  static const Map<String, String> _headers = {
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,'
        '*/*;q=0.8',
    'Accept-Language': 'zh-CN,zh;q=0.9',
  };

  bool _loggedIn = false;
  String _sid = '';
  String _screen = '';

  /// 是否已经建立过可用会话。只表示本实例内的状态，不表示服务端仍有效。
  bool get isLoggedIn => _loggedIn;

  /// 拉取指定学期的实验安排。`semester` 为空时用页面默认选中的学期。
  ///
  /// 实验任务表本身不带课程名，课程名在课程下拉框的选中项里，
  /// 因此要逐门课程回发一次，把各课程的实验合并起来。
  Future<ExperimentSnapshot> fetch({
    String? semester,
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      return await _fetchOnce(semester: semester, onProgress: onProgress);
    } on SessionExpiredException {
      // syjx 的会话比 CAS 票据短得多，隔一段时间不用就会被踢。
      // 这里只重来一次：`_loggedIn` 已被置假，下次会重新走登录链。
      if (_retried) rethrow;
      _retried = true;
      _diagnostics?.add(step: '实验系统', detail: '会话失效，重新建立后重试一次');
      return _fetchOnce(semester: semester, onProgress: onProgress);
    }
  }

  bool _retried = false;

  Future<ExperimentSnapshot> _fetchOnce({
    String? semester,
    void Function(int done, int total)? onProgress,
  }) async {
    await _ensureSession();

    var document = await _getDocument(
      '$_base/student/xkkebiao.aspx?sid=$_sid&screen=$_screen',
      label: '实验任务页',
    );
    final semesters = _readSemesters(document);
    var current = _selectedValue(document, 'ddlxq');

    if (semester != null && semester.isNotEmpty && semester != current) {
      document = await _postSelect(
        document,
        target: 'ddlxq',
        value: semester,
        label: '切换学期',
      );
      current = semester;
    }

    final courses = _readOptions(document, 'ddlkc');
    final tasks = <ExperimentTask>[];
    var done = 0;
    for (final course in courses) {
      if (done > 0) {
        document = await _postSelect(
          document,
          target: 'ddlkc',
          value: course.value,
          label: '切换课程',
        );
      }
      tasks.addAll(
        _readTasks(document, semester: current, fallbackCourse: course.label),
      );
      done += 1;
      onProgress?.call(done, courses.length);
    }

    tasks.sort((a, b) {
      final left = a.date;
      final right = b.date;
      if (left == null && right == null) {
        return a.index.compareTo(b.index);
      }
      if (left == null) return 1;
      if (right == null) return -1;
      final byDate = left.compareTo(right);
      return byDate != 0 ? byDate : a.startTime.compareTo(b.startTime);
    });

    _diagnostics?.add(
      step: '实验系统',
      detail:
          '学期 $current，$done 门课程，共 ${tasks.length} 条实验\n'
          '完整数据（JSON）：\n'
          '${const JsonEncoder.withIndent('  ').convert({
            'semester': current,
            'semesters': semesters.map((item) => item.toJson()).toList(),
            'tasks': tasks.map((task) => task.toJson()).toList(),
          })}',
    );
    return ExperimentSnapshot(
      semesters: semesters,
      tasks: tasks,
      semester: current,
    );
  }

  // -------------------------------------------------------------------------
  // 登录
  // -------------------------------------------------------------------------

  /// 建立 syjx 会话。已建立过就跳过；失效由调用方捕获 [SessionExpiredException]
  /// 后重新调用。
  Future<void> _ensureSession() async {
    if (_loggedIn) return;

    final persistence = _sessionPersistence;
    if (persistence != null) {
      final saved = await persistence.read();
      if (saved != null && saved.cookies.isNotEmpty) {
        _session.importSessionCookies(saved.cookies);
      }
    }

    // 第 1 跳：CASTGC 命中时直接回跳 ehall2。
    await _session.get(
      Uri.parse(_idsLoginUrl),
      headers: _headers,
      label: 'ehall2 登录',
    );

    // 第 2 跳：用 ehall2 的用户接口确认登录态。
    // 不靠响应 URL 判断：NjustSession 返回的 Response 不带 request，
    // 拿不到最终落点，只能看接口数据。
    final userResponse = await _session.get(
      Uri.parse('$_ehall2/getLoginUserAndGuest?_t=${_cacheBuster()}'),
      headers: {
        ..._headers,
        'Accept': 'application/json, text/plain, */*',
        'Referer': '$_ehall2/default/index.html#/',
        'X-Requested-With': 'XMLHttpRequest',
      },
      label: 'ehall2 登录态',
    );
    if (!_hasEhallUser(userResponse.bodyBytes)) {
      _diagnostics?.add(
        step: '实验系统',
        detail: '统一身份认证未通过，ehall2 未返回用户',
        isError: true,
      );
      throw SessionExpiredException('统一身份认证已失效，请重新登录');
    }

    // 第 3 跳：serviceShow 取带 gid_ 的入口。
    final serviceResponse = await _session.get(
      Uri.parse(
        '$_ehall2/serviceShow?isMobile=0&serviceId=$_serviceId&_t=${_cacheBuster()}',
      ),
      headers: {
        ..._headers,
        'Accept': 'application/json, text/plain, */*',
        'Referer': '$_ehall2/default/index.html#/',
        'X-Requested-With': 'XMLHttpRequest',
      },
      label: '实验系统授权',
    );
    final serviceUrl = _extractServiceUrl(serviceResponse.bodyBytes);
    if (serviceUrl == null) {
      _diagnostics?.add(
        step: '实验系统',
        detail: 'serviceShow 未返回入口地址',
        isError: true,
      );
      throw SessionExpiredException('实验系统授权失败，请重新登录');
    }

    // 第 4 跳：跟随 mod_auth_cas 的完整回跳链，终点是学生首页。
    final landing = await _session.get(
      Uri.parse(serviceUrl),
      headers: _headers,
      label: '实验系统登录',
    );
    final landingBody = _decode(landing.bodyBytes);
    _throwIfExpired(landingBody, '实验系统登录');
    final sid = _matchQuery(landingBody, 'sid');
    final screen = _matchQuery(landingBody, 'screen');
    if (sid.isEmpty || screen.isEmpty) {
      _diagnostics?.add(
        step: '实验系统',
        detail: '登录未拿到 sid/screen，正文长度 ${landingBody.length}',
        isError: true,
      );
      throw SessionExpiredException('实验系统登录未完成，请重新登录');
    }
    _sid = sid;
    _screen = screen;
    _loggedIn = true;
    _diagnostics?.add(step: '实验系统', detail: '登录成功');
  }

  static String _cacheBuster() =>
      DateTime.now().microsecondsSinceEpoch.toString();

  /// ehall2 未登录时 `wid` 为 null，登录后是数字串。
  bool _hasEhallUser(List<int> bytes) {
    try {
      final payload = jsonDecode(_decode(bytes));
      if (payload is! Map) return false;
      final data = payload['data'];
      if (data is! Map) return false;
      final wid = data['wid']?.toString() ?? '';
      return wid.isNotEmpty && wid != 'null';
    } catch (_) {
      return false;
    }
  }

  /// 从学生首页里取 `sid=` / `screen=` 的值。
  /// 首页把这两个参数写进了左侧菜单的 iframe 地址，直接读页面即可。
  static String _matchQuery(String body, String key) {
    final match = RegExp('$key=([0-9A-Za-z]+)').firstMatch(body);
    return match?.group(1) ?? '';
  }

  String? _extractServiceUrl(List<int> bytes) {
    try {
      final payload = jsonDecode(_decode(bytes));
      if (payload is! Map) return null;
      final data = payload['data'];
      if (data is! Map) return null;
      final grants = data['grantData'];
      if (grants is! List || grants.isEmpty) return null;
      final first = grants.first;
      if (first is! Map) return null;
      final url = first['serviceUrl']?.toString() ?? '';
      if (url.isEmpty) return null;
      // JSON 里带的是 HTML 转义后的 `&amp;`，还原成 `&`。
      return url.replaceAll('&amp;', '&');
    } catch (_) {
      return null;
    }
  }

  // -------------------------------------------------------------------------
  // 页面请求
  // -------------------------------------------------------------------------

  Future<dom.Document> _getDocument(String url, {required String label}) async {
    final response = await _session.get(
      Uri.parse(url),
      headers: {..._headers, 'Referer': '$_base/student/xsDefault.aspx'},
      label: label,
    );
    final body = _decode(response.bodyBytes);
    _throwIfExpired(body, label);
    return html_parser.parse(body);
  }

  /// 整页回发。只用于下拉框，`__EVENTTARGET` 固定为下拉框名字。
  Future<dom.Document> _postSelect(
    dom.Document document, {
    required String target,
    required String value,
    required String label,
  }) async {
    if (target != 'ddlxq' && target != 'ddlkc') {
      throw StateError('拒绝提交非白名单回发目标：$target');
    }
    final form = _findForm(document);
    if (form == null) throw Exception('页面结构变化：找不到表单');
    final fields = _hiddenFields(document)
      ..['__EVENTTARGET'] = target
      ..['__EVENTARGUMENT'] = ''
      ..[target] = value;

    final action = form.attributes['action'] ?? '';
    // 表单 action 是 `./xkkebiao.aspx?sid=...`，必须以当前页面为基准解析，
    // 用站点根解析会漏掉 `/student/` 这一段。
    final pageUrl = '$_base/student/xkkebiao.aspx?sid=$_sid&screen=$_screen';
    final url = action.isEmpty || action.startsWith('javascript')
        ? pageUrl
        : Uri.parse(pageUrl).resolve(action).toString();

    final response = await _session.postForm(
      Uri.parse(url),
      headers: {..._headers, 'Referer': url},
      fields: fields,
      label: label,
    );
    final body = _decode(response.bodyBytes);
    _throwIfExpired(body, label);
    return html_parser.parse(body);
  }

  void _throwIfExpired(String body, String label) {
    if (!_isExpiredBody(body)) return;
    _loggedIn = false;
    _diagnostics?.add(step: '实验系统', detail: '$label 被踢回登录提示', isError: true);
    throw SessionExpiredException('实验系统会话已失效，请重新登录');
  }

  /// 服务端失效时返回 200 和一句 alert，不是 HTTP 错误。
  static bool _isExpiredBody(String body) =>
      body.length < 400 && (body.contains('长时间没有操作') || body.contains('重新登陆'));

  static String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  // -------------------------------------------------------------------------
  // 解析
  // -------------------------------------------------------------------------

  dom.Element? _findForm(dom.Document document) {
    final forms = document.getElementsByTagName('form');
    for (final form in forms) {
      if (form.attributes['method']?.toLowerCase() == 'post') return form;
    }
    return forms.isEmpty ? null : forms.first;
  }

  Map<String, String> _hiddenFields(dom.Document document) {
    final fields = <String, String>{};
    for (final input in document.querySelectorAll('input[type="hidden"]')) {
      final name = input.attributes['name'];
      if (name == null || name.isEmpty) continue;
      fields[name] = input.attributes['value'] ?? '';
    }
    return fields;
  }

  List<ExperimentSemester> _readSemesters(dom.Document document) {
    return _readOptions(document, 'ddlxq')
        .map(
          (option) =>
              ExperimentSemester(value: option.value, label: option.label),
        )
        .toList(growable: false);
  }

  List<_Option> _readOptions(dom.Document document, String name) {
    final select = document.querySelector('select[name="$name"]');
    if (select == null) return const [];
    return select
        .querySelectorAll('option')
        .map(
          (option) => _Option(
            value: option.attributes['value'] ?? '',
            label: _clean(option.text),
          ),
        )
        .where((option) => option.value.isNotEmpty)
        .toList(growable: false);
  }

  String _selectedValue(dom.Document document, String name) {
    final select = document.querySelector('select[name="$name"]');
    if (select == null) return '';
    final options = select.querySelectorAll('option');
    for (final option in options) {
      if (option.attributes.containsKey('selected')) {
        return option.attributes['value'] ?? '';
      }
    }
    return options.isEmpty ? '' : (options.first.attributes['value'] ?? '');
  }

  /// 课程下拉框的选中项文本，形如 `[未完成][01020501]单片机原理及应用:2学分8学时`。
  /// 表格本身没有课程列，课程名只能从这里取。
  String _selectedCourseLabel(dom.Document document) {
    final select = document.querySelector('select[name="ddlkc"]');
    if (select == null) return '';
    final options = select.querySelectorAll('option');
    for (final option in options) {
      if (option.attributes.containsKey('selected')) return _clean(option.text);
    }
    return options.isEmpty ? '' : _clean(options.first.text);
  }

  List<ExperimentTask> _readTasks(
    dom.Document document, {
    required String semester,
    required String fallbackCourse,
  }) {
    final selected = _selectedCourseLabel(document);
    final label = selected.isEmpty ? fallbackCourse : selected;
    for (final table in document.getElementsByTagName('table')) {
      final headers = table
          .querySelectorAll('th')
          .map((cell) => _clean(cell.text))
          .toList();
      if (!headers.any((header) => header.contains('实验名称'))) continue;
      return _parseRows(table, semester: semester, course: label);
    }
    return const [];
  }

  List<ExperimentTask> _parseRows(
    dom.Element table, {
    required String semester,
    required String course,
  }) {
    final rows = table.querySelectorAll('tr');
    final tasks = <ExperimentTask>[];
    for (final row in rows) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 6) continue;
      final index = _cellText(cells[0]);
      if (index.isEmpty || int.tryParse(index) == null) continue;
      tasks.add(
        ExperimentTask.parse(
          semester: semester,
          courseLabel: course,
          index: index,
          name: _cellText(cells[1]),
          hours: _cellText(cells[2]),
          teacher: _cellText(cells[3]),
          when: _cellText(cells[4]),
          place: _cellText(cells[5]),
          action: cells.length > 6 ? _cellText(cells[6]) : '',
        ),
      );
    }
    return tasks;
  }

  /// 取单元格文本。
  ///
  /// `element.text` 会把 `<br>` 两侧直接拼在一起，时间列就变成
  /// `2026-12-0516:40-18:15`。先把换行标签换成空格再取文本。
  static String _cellText(dom.Element cell) {
    final html = cell.innerHtml.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      ' ',
    );
    return _clean(html_parser.parseFragment(html).text ?? '');
  }

  /// 合并空白与不换行空格，`&nbsp;` 会变成 `\u00a0`。
  static String _clean(String text) =>
      text.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

class _Option {
  const _Option({required this.value, required this.label});

  final String value;
  final String label;
}
