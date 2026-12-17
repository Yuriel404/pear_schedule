import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 凭据的展示类型。
///
/// 这里只描述“本机控制的登录材料”，不包含账号密码。
enum CredentialKind { castgc, cookie, serviceTicket }

extension CredentialKindLabel on CredentialKind {
  String get label => switch (this) {
    CredentialKind.castgc => 'CAS 登录票据',
    CredentialKind.cookie => '会话 Cookie',
    CredentialKind.serviceTicket => 'CAS Service Ticket',
  };
}

/// 凭据当前状态。
enum CredentialStatus { active, expired, missing, invalid, unsupported }

extension CredentialStatusLabel on CredentialStatus {
  String get label => switch (this) {
    CredentialStatus.active => '有效',
    CredentialStatus.expired => '已过期',
    CredentialStatus.missing => '未获取',
    CredentialStatus.invalid => '不可用',
    CredentialStatus.unsupported => '平台不支持',
  };
}

/// 凭据生命周期里会记入日志的动作。
enum CredentialEventAction {
  acquired,
  replaced,
  refreshed,
  expired,
  used,
  failed,
  removed,
  cleared,
}

extension CredentialEventActionLabel on CredentialEventAction {
  String get label => switch (this) {
    CredentialEventAction.acquired => '获取',
    CredentialEventAction.replaced => '更换',
    CredentialEventAction.refreshed => '更新',
    CredentialEventAction.expired => '过期',
    CredentialEventAction.used => '使用',
    CredentialEventAction.failed => '失败',
    CredentialEventAction.removed => '移除',
    CredentialEventAction.cleared => '清除',
  };
}

/// 凭据状态快照。
///
/// [fingerprint] 仅用于判断凭据是否换成新值；
/// [rawValue] 只保存在内存中供确认后查看，不进入日志或持久化存档。
class CredentialRecord {
  const CredentialRecord({
    required this.id,
    required this.kind,
    required this.name,
    required this.scope,
    required this.status,
    this.fingerprint = '',
    this.rawValue,
    this.acquiredAt,
    this.updatedAt,
    this.expiresAt,
    this.lastUsedAt,
    this.useCount = 0,
    this.detail,
    this.error,
  });

  final String id;
  final CredentialKind kind;
  final String name;

  /// Cookie 域名或票据对应的 service。
  final String scope;
  final CredentialStatus status;
  final String fingerprint;

  /// 凭据原文，仅内存可见，序列化时不会写入。
  final String? rawValue;
  final DateTime? acquiredAt;
  final DateTime? updatedAt;
  final DateTime? expiresAt;
  final DateTime? lastUsedAt;
  final int useCount;
  final String? detail;
  final String? error;

  CredentialRecord copyWith({
    CredentialStatus? status,
    String? fingerprint,
    String? rawValue,
    bool clearRawValue = false,
    DateTime? acquiredAt,
    DateTime? updatedAt,
    DateTime? expiresAt,
    DateTime? lastUsedAt,
    int? useCount,
    String? detail,
    String? error,
    bool clearError = false,
  }) {
    return CredentialRecord(
      id: id,
      kind: kind,
      name: name,
      scope: scope,
      status: status ?? this.status,
      fingerprint: fingerprint ?? this.fingerprint,
      rawValue: clearRawValue ? null : rawValue ?? this.rawValue,
      acquiredAt: acquiredAt ?? this.acquiredAt,
      updatedAt: updatedAt ?? this.updatedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      useCount: useCount ?? this.useCount,
      detail: detail ?? this.detail,
      error: clearError ? null : error ?? this.error,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'name': name,
    'scope': scope,
    'status': status.name,
    'fingerprint': fingerprint,
    'acquiredAt': acquiredAt?.millisecondsSinceEpoch,
    'updatedAt': updatedAt?.millisecondsSinceEpoch,
    'expiresAt': expiresAt?.millisecondsSinceEpoch,
    'lastUsedAt': lastUsedAt?.millisecondsSinceEpoch,
    'useCount': useCount,
    'detail': detail,
    'error': error,
  };

  static CredentialRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final name = raw['name']?.toString() ?? '';
    final scope = raw['scope']?.toString() ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    T? byName<T extends Enum>(List<T> values, Object? value) {
      for (final item in values) {
        if (item.name == value) return item;
      }
      return null;
    }

    final kind = byName(CredentialKind.values, raw['kind']);
    final status = byName(CredentialStatus.values, raw['status']);
    if (kind == null || status == null) return null;
    DateTime? time(String key) {
      final value = raw[key];
      if (value is! num) return null;
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }

    return CredentialRecord(
      id: id,
      kind: kind,
      name: name,
      scope: scope,
      status: status,
      fingerprint: raw['fingerprint']?.toString() ?? '',
      acquiredAt: time('acquiredAt'),
      updatedAt: time('updatedAt'),
      expiresAt: time('expiresAt'),
      lastUsedAt: time('lastUsedAt'),
      useCount: (raw['useCount'] as num?)?.toInt() ?? 0,
      detail: raw['detail']?.toString(),
      error: raw['error']?.toString(),
    );
  }
}

/// 一条凭据事件；只含摘要说明，不含 Cookie/ST 原文。
class CredentialEvent {
  const CredentialEvent({
    required this.id,
    required this.credentialId,
    required this.credentialName,
    required this.action,
    required this.at,
    required this.success,
    required this.message,
  });

  final String id;
  final String credentialId;
  final String credentialName;
  final CredentialEventAction action;
  final DateTime at;
  final bool success;
  final String message;

  Map<String, dynamic> toJson() => {
    'id': id,
    'credentialId': credentialId,
    'credentialName': credentialName,
    'action': action.name,
    'at': at.millisecondsSinceEpoch,
    'success': success,
    'message': message,
  };

  static CredentialEvent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final action = CredentialEventAction.values
        .where((item) => item.name == raw['action'])
        .firstOrNull;
    final at = raw['at'];
    if (id.isEmpty || action == null || at is! num) return null;
    return CredentialEvent(
      id: id,
      credentialId: raw['credentialId']?.toString() ?? '',
      credentialName: raw['credentialName']?.toString() ?? '凭据管理器',
      action: action,
      at: DateTime.fromMillisecondsSinceEpoch(at.toInt()),
      success: raw['success'] != false,
      message: raw['message']?.toString() ?? '',
    );
  }
}

/// 从服务层读到的 Cookie 快照。
class CredentialCookieSnapshot {
  const CredentialCookieSnapshot({
    required this.cookies,
    this.username,
    this.localCookiesVisible = true,
    this.demo = false,
  });

  final List<Map<String, dynamic>> cookies;
  final String? username;

  /// Web 端上游 Cookie 保存在代理服务端，客户端看不到。
  final bool localCookiesVisible;
  final bool demo;
}

/// 一次性 ST 的签发与校验结果。
class ServiceTicketProbeResult {
  const ServiceTicketProbeResult({
    required this.issued,
    required this.valid,
    required this.message,
    this.skipped = false,
    this.userLabel,
    this.durationMs,
  });

  final bool issued;
  final bool valid;
  final String message;
  final bool skipped;
  final String? userLabel;
  final int? durationMs;
}

/// 手动更新凭据的结果。
class CredentialRefreshOutcome {
  const CredentialRefreshOutcome({
    required this.success,
    required this.message,
  });

  final bool success;
  final String message;
}

enum CredentialDiagnosticStatus { passed, warning, failed, skipped }

extension CredentialDiagnosticStatusLabel on CredentialDiagnosticStatus {
  String get label => switch (this) {
    CredentialDiagnosticStatus.passed => '通过',
    CredentialDiagnosticStatus.warning => '注意',
    CredentialDiagnosticStatus.failed => '失败',
    CredentialDiagnosticStatus.skipped => '未测试',
  };
}

/// 网络诊断页里的一项凭据测试结果。
class CredentialDiagnosticCheck {
  const CredentialDiagnosticCheck({
    required this.id,
    required this.title,
    required this.status,
    required this.summary,
    this.details = const [],
    this.durationMs,
  });

  final String id;
  final String title;
  final CredentialDiagnosticStatus status;
  final String summary;
  final List<String> details;
  final int? durationMs;
}

/// 凭据值指纹：只用于判断“是否换成了一张新票”，不可用于还原原文。
String credentialFingerprint(String value) {
  if (value.isEmpty) return '';
  return sha256.convert(utf8.encode(value)).toString().substring(0, 16);
}
