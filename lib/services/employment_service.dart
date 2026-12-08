import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/employment_info.dart';
import 'njust_session.dart';
import 'session_exception.dart';

/// 详情接口地址。岗位用查询参数，其余栏目用路径参数。
Uri employmentDetailUri(EmploymentColumn column, String id) {
  if (column == EmploymentColumn.jobs) {
    return Uri.parse(
      '${EmploymentService.baseUrl}${column.detailPath}',
    ).replace(
      queryParameters: {'zpgwid': id, 'xxdm': EmploymentService.schoolCode},
    );
  }
  return Uri.parse('${EmploymentService.baseUrl}${column.detailPath}/$id');
}

/// 91job 公开接口的访问异常。
class EmploymentException implements Exception {
  const EmploymentException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 就业信息服务。
///
/// 数据接口必须发 JSON 请求体。站点的预检响应缺少
/// `Access-Control-Allow-Headers`，浏览器直连 POST 会被拦，所以 Web 端由
/// [NjustSession] 自动转到同源代理；图片是简单 GET，始终直连 CDN。
class EmploymentService {
  EmploymentService({NjustSession Function()? sessionFactory})
    : _sessionFactory = sessionFactory ?? (() => NjustSession());

  static const baseUrl = 'https://njust.91job.org.cn';
  static const schoolCode = '10288';
  static const homeUrl = '$baseUrl/sub-station/home/$schoolCode';

  final NjustSession Function() _sessionFactory;

  Future<EmploymentPage> fetchPage(
    EmploymentColumn column, {
    required int page,
    int size = 20,
    String keyword = '',
  }) async {
    final session = _sessionFactory();
    final uri = Uri.parse('$baseUrl${column.listPath}');
    final body = jsonEncode(
      _listBody(column, page: page, size: size, keyword: keyword),
    );
    final response = await session.sendBytes(
      'POST',
      uri,
      headers: const {'Content-Type': 'application/json', 'Referer': homeUrl},
      bodyBytes: utf8.encode(body),
      followRedirects: true,
      label: '就业信息 ${column.label}',
    );
    _throwIfLoginPage(response, uri, session);
    final result = _resultMap(response);
    final records = result['records'] as List<dynamic>? ?? const [];
    return EmploymentPage(
      records: records
          .whereType<Map<String, dynamic>>()
          .map((raw) => EmploymentItem.fromJson(column, raw))
          .toList(growable: false),
      page: _intOf(result['current'], fallback: page),
      totalPages: _intOf(result['pages'], fallback: page),
      total: _intOf(result['total']),
    );
  }

  Future<EmploymentDetail> fetchDetail(
    EmploymentColumn column,
    String id,
  ) async {
    final session = _sessionFactory();
    final uri = employmentDetailUri(column, id);
    final response = await session.get(
      uri,
      headers: const {'Referer': homeUrl},
      label: '就业信息详情 ${column.label}',
    );
    _throwIfLoginPage(response, uri, session);
    final result = _resultMap(response);
    return EmploymentDetail.fromJson(column, result);
  }

  Map<String, dynamic> _listBody(
    EmploymentColumn column, {
    required int page,
    required int size,
    required String keyword,
  }) {
    final body = <String, dynamic>{
      'current': page,
      'size': size,
      'keyword': keyword,
    };
    switch (column) {
      case EmploymentColumn.jobs:
        body.addAll({
          'xxdm': schoolCode,
          'jbdd': '',
          'kssj': '',
          'jssj': '',
          'lmid': '',
        });
      case EmploymentColumn.fairs:
        body.addAll({'xxdm': schoolCode, 'ssxx': schoolCode});
      case EmploymentColumn.lectures:
        body.addAll({
          'xxdm': schoolCode,
          'ssxx': schoolCode,
          'xxxs': '',
          'fbsj': '',
        });
      case EmploymentColumn.notices:
      case EmploymentColumn.news:
      case EmploymentColumn.publicNotices:
      case EmploymentColumn.grassroots:
        body.addAll({'lmid': column.lmid, 'jbdd': '', 'kssj': '', 'jssj': ''});
    }
    return body;
  }

  Map<String, dynamic> _resultMap(http.Response response) {
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode != 200) {
      throw EmploymentException('请求失败（${response.statusCode}）');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const EmploymentException('返回内容不是有效数据');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const EmploymentException('返回格式异常');
    }
    final code = decoded['code'];
    if ((code != 200 && code != 0) || decoded['success'] == false) {
      throw EmploymentException(decoded['message']?.toString() ?? '接口返回失败');
    }
    final result = decoded['result'];
    if (result is! Map<String, dynamic>) {
      throw const EmploymentException('接口没有返回数据');
    }
    return result;
  }

  /// 公开接口不需要登录，但仍按统一规范检查被踢回统一身份认证的情况。
  void _throwIfLoginPage(
    http.Response response,
    Uri uri,
    NjustSession session,
  ) {
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final expired =
        response.statusCode == 403 ||
        body.contains('authserver/login') ||
        body.contains('pwdEncryptSalt');
    if (!expired) return;
    session.dropCookiesFor(uri);
    throw SessionExpiredException('就业信息会话已过期');
  }

  int _intOf(Object? value, {int fallback = 0}) => value is num
      ? value.toInt()
      : int.tryParse(value?.toString() ?? '') ?? fallback;
}
