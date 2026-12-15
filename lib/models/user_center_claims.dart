import 'dart:convert';

/// 梨课程用户中心签发的 JWT 载荷。
///
/// 用户中心开启 JWT-Custom 后会把 `Tag` 与 `Properties` 写进令牌，因此学籍信息
/// 只能从 JWT 载荷读取；`/api/userinfo` 只返回标准 OIDC 基础字段，不含这两项。
class UserCenterClaims {
  const UserCenterClaims({
    required this.subject,
    required this.tag,
    required this.studentId,
    required this.verifiedBy,
    required this.hasCustomPassword,
    this.name,
    this.displayName,
    this.issuer,
    this.audience = const <String>[],
    this.expiresAt,
  });

  /// 令牌主体，通常是学号。
  final String subject;
  final String? name;
  final String? displayName;
  final String tag;
  final String studentId;
  final String verifiedBy;
  final bool hasCustomPassword;
  final String? issuer;
  final List<String> audience;
  final DateTime? expiresAt;

  /// 是否为已完成学籍核验的学生账号。
  bool get isVerifiedStudent => tag == 'verified_student' && studentId.isNotEmpty;

  /// 从 JWT 载荷构造。缺失字段按空值处理，不抛异常。
  factory UserCenterClaims.fromJson(Map<String, dynamic> json) {
    final properties = <String, dynamic>{};
    final rawProperties = json['properties'];
    if (rawProperties is Map) {
      for (final entry in rawProperties.entries) {
        properties['${entry.key}'] = entry.value;
      }
    }

    final audience = <String>[];
    final rawAudience = json['aud'];
    if (rawAudience is String) {
      audience.add(rawAudience);
    } else if (rawAudience is List) {
      for (final item in rawAudience) {
        if (item is String) audience.add(item);
      }
    }

    return UserCenterClaims(
      subject: _stringOf(json['sub']),
      name: _nullableString(json['name']),
      displayName: _nullableString(json['displayName']),
      tag: _stringOf(json['tag']),
      studentId: _stringOf(properties['student_id']),
      verifiedBy: _stringOf(properties['verified_by']),
      hasCustomPassword: _stringOf(properties['has_custom_password']) == 'true',
      issuer: _nullableString(json['iss']),
      audience: audience,
      expiresAt: _expiryOf(json['exp']),
    );
  }

  static String _stringOf(Object? value) {
    if (value == null) return '';
    if (value is String) return value;
    return value.toString();
  }

  static String? _nullableString(Object? value) {
    final text = _stringOf(value).trim();
    return text.isEmpty ? null : text;
  }

  static DateTime? _expiryOf(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value * 1000, isUtc: true);
    }
    if (value is double) {
      return DateTime.fromMillisecondsSinceEpoch(
        (value * 1000).round(),
        isUtc: true,
      );
    }
    if (value is String) {
      final seconds = int.tryParse(value);
      if (seconds != null) {
        return DateTime.fromMillisecondsSinceEpoch(
          seconds * 1000,
          isUtc: true,
        );
      }
    }
    return null;
  }
}

/// 解析 JWT 载荷，不校验签名。
///
/// 只用于读取用户中心已经签发、且由本端通过 TLS 直连换来的令牌；签名校验在
/// 需要独立验真的第三方应用侧完成，本端不做重复判断。格式错误返回 null。
UserCenterClaims? decodeUserCenterClaims(String jwt) {
  final json = decodeJwtPayload(jwt);
  if (json == null) return null;
  return UserCenterClaims.fromJson(json);
}

/// 取出 JWT 载荷的原始 JSON 对象。格式不合法时返回 null。
Map<String, dynamic>? decodeJwtPayload(String jwt) {
  final parts = jwt.split('.');
  if (parts.length < 2) return null;
  final segment = parts[1];
  if (segment.isEmpty) return null;
  try {
    final normalized = base64Url.normalize(segment);
    final decoded = utf8.decode(base64Url.decode(normalized));
    final json = jsonDecode(decoded);
    if (json is Map<String, dynamic>) return json;
    if (json is Map) return json.cast<String, dynamic>();
    return null;
  } on FormatException {
    return null;
  }
}
