import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'diagnostic_http_client.dart';

/// 用户中心 OAuth2 相关的失败。
class UserCenterAuthException implements Exception {
  UserCenterAuthException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// PKCE 校验对：`verifier` 留在本地，`challenge` 随授权请求发出。
class PkcePair {
  const PkcePair({required this.verifier, required this.challenge});

  final String verifier;
  final String challenge;

  /// 用给定 verifier 计算 challenae，供单元测试与回调恢复使用。
  factory PkcePair.fromVerifier(String verifier) {
    final digest = sha256.convert(ascii.encode(verifier));
    return PkcePair(
      verifier: verifier,
      challenge: base64Url.encode(digest.bytes).replaceAll('=', ''),
    );
  }
}

/// 授权码换来的令牌集合。
class UserCenterToken {
  const UserCenterToken({
    required this.accessToken,
    this.idToken,
    this.refreshToken,
    this.tokenType = 'Bearer',
    this.expiresIn = 0,
  });

  final String accessToken;
  final String? idToken;
  final String? refreshToken;
  final String tokenType;
  final int expiresIn;

  /// 载荷优先取 `id_token`，缺失时退回 `access_token`。
  ///
  /// 两者都由用户中心签发且携带自定义字段，任取其一都能读到 `tag` 与
  /// `properties.student_id`。
  String get claimSource {
    final id = idToken;
    if (id != null && id.isNotEmpty) return id;
    return accessToken;
  }
}

/// 标准 OAuth2 Authorization Code + PKCE 客户端。
///
/// 只在浏览器/客户端直连用户中心，不经过代理服务，也不持有 `Client Secret`。
class UserCenterOAuth {
  UserCenterOAuth({
    this.issuer = defaultIssuer,
    required this.clientId,
    http.Client? client,
    Random? random,
  }) : _client = client ?? DiagnosticHttpClient(label: '账号中心 OAuth'),
       _random = random ?? Random.secure();

  static const String defaultIssuer = 'https://auth2.njust.store';
  static const List<String> defaultScopes = <String>[
    'openid',
    'profile',
    'email',
  ];

  final String issuer;
  final String clientId;
  final http.Client _client;
  final Random _random;

  Uri get _authorizeEndpoint => Uri.parse('$issuer/login/oauth/authorize');
  Uri get _tokenEndpoint =>
      Uri.parse('$issuer/api/login/oauth/access_token');

  /// 生成 `state`。长度 32 字符，仅含 URL 安全字符。
  String createState() => _randomToken(24);

  /// 生成 PKCE 校验对。verifier 取 32 字节随机数的 Base64Url 形式，长度 43。
  PkcePair createPkcePair() => PkcePair.fromVerifier(_randomToken(32));

  String _randomToken(int byteLength) {
    final bytes = List<int>.generate(byteLength, (_) => _random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// 构造授权地址。调用方以顶层跳转方式打开，不使用 iframe 或后台请求。
  Uri buildAuthorizeUrl({
    required Uri redirectUri,
    required String state,
    required PkcePair pkce,
    List<String> scopes = defaultScopes,
  }) {
    return _authorizeEndpoint.replace(
      queryParameters: <String, String>{
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': redirectUri.toString(),
        'scope': scopes.join(' '),
        'state': state,
        'code_challenge': pkce.challenge,
        'code_challenge_method': 'S256',
      },
    );
  }

  /// 用授权码换取令牌。
  Future<UserCenterToken> exchangeCode({
    required String code,
    required Uri redirectUri,
    required String codeVerifier,
  }) async {
    final response = await _client.post(
      _tokenEndpoint,
      headers: const <String, String>{
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
      },
      body: <String, String>{
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'code': code,
        'redirect_uri': redirectUri.toString(),
        'code_verifier': codeVerifier,
      },
    );
    return _parseTokenResponse(response);
  }

  /// 用 `refresh_token` 静默续期。
  Future<UserCenterToken> refresh(String refreshToken) async {
    final response = await _client.post(
      _tokenEndpoint,
      headers: const <String, String>{
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
      },
      body: <String, String>{
        'grant_type': 'refresh_token',
        'client_id': clientId,
        'refresh_token': refreshToken,
      },
    );
    return _parseTokenResponse(response);
  }

  UserCenterToken _parseTokenResponse(http.Response response) {
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) json = decoded.cast<String, dynamic>();
    } on FormatException {
      json = null;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message =
          json?['error_description'] ??
          json?['error'] ??
          '账号中心返回 ${response.statusCode}';
      throw UserCenterAuthException(
        '$message',
        code: json?['error']?.toString(),
      );
    }
    if (json == null) {
      throw UserCenterAuthException('账号中心返回了无法解析的响应');
    }

    final accessToken = (json['access_token'] ?? '').toString();
    if (accessToken.isEmpty) {
      throw UserCenterAuthException('账号中心未返回 access_token');
    }

    final rawExpires = json['expires_in'];
    final expiresIn = rawExpires is int
        ? rawExpires
        : int.tryParse('${rawExpires ?? ''}') ?? 0;

    return UserCenterToken(
      accessToken: accessToken,
      idToken: (json['id_token'] as String?)?.trim(),
      refreshToken: (json['refresh_token'] as String?)?.trim(),
      tokenType: (json['token_type'] as String?)?.trim().isNotEmpty == true
          ? (json['token_type'] as String).trim()
          : 'Bearer',
      expiresIn: expiresIn,
    );
  }

  void close() => _client.close();
}
