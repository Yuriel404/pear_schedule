import 'schedule_snapshot.dart';

/// 房间会话：本地保存的「我是谁」。
///
/// 房间没有账号体系，成员身份由创建或加入时服务端下发的一对
/// [memberId] 与 [token] 决定。丢掉它们就只能重新加入。
class RoomSession {
  const RoomSession({
    required this.code,
    required this.memberId,
    required this.token,
    required this.nickname,
    required this.expiresAt,
    this.pin = '',
  });

  final String code;
  final String memberId;
  final String token;
  final String nickname;
  final int expiresAt;

  /// 创建或加入时输入的 4 位访问密码，仅保存在本机以便分享和显示。
  final String pin;

  bool get isExpired =>
      expiresAt > 0 &&
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >= expiresAt;

  Map<String, Object?> toJson() => {
    'code': code,
    'memberId': memberId,
    'token': token,
    'nickname': nickname,
    'expiresAt': expiresAt,
    'pin': pin,
  };

  static RoomSession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code']?.toString() ?? '';
    final memberId = raw['memberId']?.toString() ?? '';
    final token = raw['token']?.toString() ?? '';
    if (code.isEmpty || memberId.isEmpty || token.isEmpty) return null;
    return RoomSession(
      code: code,
      memberId: memberId,
      token: token,
      nickname: raw['nickname']?.toString() ?? '',
      expiresAt: (raw['expiresAt'] as num?)?.toInt() ?? 0,
      pin: raw['pin']?.toString() ?? '',
    );
  }
}

/// 房间成员。
class RoomMember {
  const RoomMember({
    required this.id,
    required this.nickname,
    required this.isOwner,
    required this.snapshot,
  });

  final String id;
  final String nickname;
  final bool isOwner;
  final ScheduleSnapshot snapshot;

  /// 从服务端成员视图还原；快照损坏时返回 null，避免一条坏数据带崩整页。
  static RoomMember? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final snapshot = ScheduleSnapshot.fromJsonObject(
      (raw['snapshot'] as Map?) ?? const {},
    );
    if (snapshot == null) return null;
    return RoomMember(
      id: id,
      nickname: raw['nickname']?.toString() ?? '',
      isOwner: raw['owner'] == true,
      snapshot: snapshot,
    );
  }
}

/// 房间快照（服务端下发）。
class RoomInfo {
  const RoomInfo({
    required this.code,
    required this.expiresAt,
    required this.ownerId,
    required this.members,
  });

  final String code;
  final int expiresAt;
  final String ownerId;
  final List<RoomMember> members;

  bool get isExpired =>
      expiresAt > 0 &&
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >= expiresAt;

  DateTime? get expiresAtTime => expiresAt == 0
      ? null
      : DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000);

  static RoomInfo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code']?.toString() ?? '';
    if (code.isEmpty) return null;
    return RoomInfo(
      code: code,
      expiresAt: (raw['expiresAt'] as num?)?.toInt() ?? 0,
      ownerId: raw['ownerId']?.toString() ?? '',
      members: [
        for (final item in (raw['members'] as List<dynamic>? ?? const []))
          ?RoomMember.fromJson(item),
      ],
    );
  }
}
