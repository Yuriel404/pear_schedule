import 'dart:convert';

import 'package:http/http.dart' as http;

import 'diagnostic_http_client.dart';

/// 学籍认证服务（`verify.njust.store`）返回的业务错误。
class VerifyApiException implements Exception {
  VerifyApiException({
    required this.message,
    this.code = 'unknown',
    this.statusCode = 0,
  });

  final String message;
  final String code;
  final int statusCode;

  /// 会话缺失或失效，需要重新登录学校系统以换取新票据。
  bool get isUnauthenticated => statusCode == 401 || code == 'unauthorized';

  /// 会话尚未绑定学号，需要先完成补认证。
  /// 旧服务端返回 verification_required，新服务端对 bind_only 会话返回 403 NEED_BIND_STUDENT_ID。
  bool get needsVerification =>
      code == 'verification_required' ||
      (statusCode == 403 && code == 'NEED_BIND_STUDENT_ID');

  @override
  String toString() => message;
}

/// 学籍认证服务返回的学生档案。
class VerifyProfile {
  const VerifyProfile({
    required this.studentId,
    required this.hasCustomPassword,
    this.email = '',
    this.role = 'student',
    this.nickname = '',
    this.avatarUrl = '',
    this.schoolBound = false,
    this.emailBound = false,
    this.wechatBound = false,
    this.qqBound = false,
    this.pending = false,
  });

  final String studentId;
  final String email;
  final String role;
  final String nickname;
  final String avatarUrl;
  final bool hasCustomPassword;
  final bool schoolBound;
  final bool emailBound;
  final bool wechatBound;
  final bool qqBound;

  /// 会话尚未绑定学号时为 true，此时 `studentId` 为空。
  final bool pending;

  /// 是否已有可用的登录密码：站内设过密码，或已绑定微信 / QQ 可直接免密登录。
  bool get canUseUserCenterLogin =>
      hasCustomPassword || wechatBound || qqBound;

  factory VerifyProfile.fromData(Map<String, dynamic> data) {
    final student = data['student'];
    final account = data['account'];
    final bindings = data['bindings'];

    final studentMap = student is Map ? student : const <String, dynamic>{};
    final accountMap = account is Map ? account : const <String, dynamic>{};
    final bindingMap = bindings is Map ? bindings : const <String, dynamic>{};

    return VerifyProfile(
      studentId: _text(studentMap['studentId']),
      email: _text(studentMap['email']),
      role: _text(studentMap['role'], fallback: 'student'),
      nickname: _text(accountMap['nickname']),
      avatarUrl: _text(accountMap['avatarUrl']),
      hasCustomPassword: accountMap['hasCustomPassword'] == true,
      schoolBound: bindingMap['schoolBound'] == true,
      emailBound: bindingMap['emailBound'] == true,
      wechatBound: bindingMap['wechatBound'] == true,
      qqBound: bindingMap['qqBound'] == true,
      pending: data['pending'] == true,
    );
  }

  static String _text(Object? value, {String fallback = ''}) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }
}

/// 静默建号的结果。
class CampusLoginResult {
  const CampusLoginResult({
    required this.token,
    required this.expiresAt,
    required this.isNewUser,
    required this.studentId,
  });

  final String token;
  final String expiresAt;
  final bool isNewUser;
  final String studentId;
}

/// 学籍认证服务的直连客户端。
///
/// 浏览器与客户端都直接访问 `verify.njust.store`，不经过学校代理服务：代理只
/// 承载 `*.njust.edu.cn` 的信封请求，把 `*.njust.store` 加进白名单会破坏信任域
/// 隔离。
class VerifyAccountService {
  VerifyAccountService({
    this.baseUrl = defaultBaseUrl,
    http.Client? client,
    Duration timeout = const Duration(seconds: 15),
  }) : _client = client ?? DiagnosticHttpClient(label: '账号中心校验'),
       _timeout = timeout;

  static const String defaultBaseUrl = 'https://verify.njust.store';

  final String baseUrl;
  final http.Client _client;
  final Duration _timeout;

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  /// 用学校一次性票据完成静默建号或既有账号归口，返回本服务会话令牌。
  Future<CampusLoginResult> campusLogin({
    required String ticket,
    required String service,
    String? deviceId,
    String? platform,
    String? bearerToken,
    String? userCenterToken,
  }) async {
    final body = <String, dynamic>{'ticket': ticket, 'service': service};
    if (deviceId != null && deviceId.isNotEmpty) body['deviceId'] = deviceId;
    if (platform != null && platform.isNotEmpty) body['platform'] = platform;

    final headers = <String, String>{};
    if (userCenterToken != null && userCenterToken.isNotEmpty) {
      headers['X-UserCenter-Token'] = userCenterToken;
    }
    final data = await _post(
      '/api/auth/campus-login',
      body,
      token: bearerToken,
      extraHeaders: headers,
    );
    final student = data['student'];
    final studentMap = student is Map ? student : const <String, dynamic>{};
    final token = (data['token'] ?? '').toString();
    if (token.isEmpty) {
      throw VerifyApiException(message: '学籍认证服务未返回会话令牌');
    }
    return CampusLoginResult(
      token: token,
      expiresAt: (data['expiresAt'] ?? '').toString(),
      isNewUser: data['isNewUser'] == true,
      studentId: (studentMap['studentId'] ?? '').toString(),
    );
  }

  /// 读取当前账号档案与绑定状态。
  Future<VerifyProfile> fetchProfile(String token) async {
    final data = await _get('/api/user/profile', token: token);
    return VerifyProfile.fromData(data);
  }

  /// 免旧密码设置账号中心独立密码。
  ///
  /// 服务端契约要求同时提交 `password` 与 `confirmPassword`，且会拒绝未知字段，
  /// 因此这里必须按服务端的字段名提交。
  Future<void> setPassword({
    required String token,
    required String password,
    required String confirmPassword,
  }) async {
    await _post('/api/user/set-password', <String, dynamic>{
      'password': password,
      'confirmPassword': confirmPassword,
    }, token: token);
  }

  Future<Map<String, dynamic>> _get(String path, {String? token}) async {
    final response = await _client
        .get(_uri(path), headers: _headers(token))
        .timeout(_timeout);
    return _decode(response);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    String? token,
    Map<String, String>? extraHeaders,
  }) async {
    final headers = _headers(token, json: true);
    if (extraHeaders != null) headers.addAll(extraHeaders);
    final response = await _client
        .post(_uri(path), headers: headers, body: jsonEncode(body))
        .timeout(_timeout);
    return _decode(response);
  }

  Map<String, String> _headers(String? token, {bool json = false}) {
    final headers = <String, String>{'Accept': 'application/json'};
    if (json) headers['Content-Type'] = 'application/json';
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Map<String, dynamic> _decode(http.Response response) {
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) json = decoded.cast<String, dynamic>();
    } on FormatException {
      json = null;
    }

    if (json == null) {
      throw VerifyApiException(
        message: '学籍认证服务返回了无法解析的响应',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = json['data'];
      if (data is Map) return data.cast<String, dynamic>();
      return const <String, dynamic>{};
    }

    final error = json['error'];
    final errorMap = error is Map ? error : const <String, dynamic>{};
    throw VerifyApiException(
      message: (errorMap['message'] ?? '请求失败').toString(),
      code: (errorMap['code'] ?? 'unknown').toString(),
      statusCode: response.statusCode,
    );
  }

  void close() => _client.close();
}
