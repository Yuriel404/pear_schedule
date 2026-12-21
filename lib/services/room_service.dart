import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/room.dart';
import '../models/schedule_snapshot.dart';
import 'account_scoped_storage.dart';
import 'share_api_client.dart';
import 'share_service_base.dart';

/// 房间（一起找时间）的客户端。
///
/// 房间把「怎么把课表传给别人」从扫码、复制、蓝牙简化成 8 位数字：
/// 发起人建房，其他人输入房间号和 4 位访问密码加入，各自的课表快照在服务端
/// 存活到房间过期。
/// 共同空闲仍然在本地计算，服务端不下发任何「谁有空」的结论。
class RoomService {
  RoomService({ShareApiClient? api, String? Function()? accountKeyProvider})
    : _api = api ?? ShareApiClient(),
      _accountKeyProvider = accountKeyProvider;

  final ShareApiClient _api;
  final String? Function()? _accountKeyProvider;

  static const String sessionStorageKey = 'share_room_session';
  static const String cacheStorageKey = 'share_room_cache';

  /// 会话与缓存都按学号分区：换号后不能沿用上一个账号的房间身份，
  /// 否则新账号会以旧账号的成员身份读取房间，甚至把新课表传到旧房间。
  String _keyFor(String base) {
    final provider = _accountKeyProvider;
    if (provider == null) return base;
    return accountScopedStorageKey(base, provider());
  }

  bool get isAvailable => _api.isAvailable;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  /// 创建房间，创建者自动成为房主与第一位成员。
  ///
  /// 快照优先直传到 S3，服务端未启用直传时退回内联 JSON 上传。
  Future<RoomSession> create({
    required String nickname,
    required ScheduleSnapshot snapshot,
    required String pin,
  }) async {
    _validatePin(pin);
    final uploadId = await _tryUploadSnapshot(snapshot);
    if (uploadId != null) {
      try {
        final body = await _api.post('/api/v1/rooms', {
          'nickname': nickname,
          'snapshotUploadId': uploadId,
          'password': pin,
        });
        return _sessionFrom(body, nickname, pin);
      } on ShareCodeException {
        // 走下面的内联上传，由服务端给出最终结果或错误。
      }
    }
    final body = await _api.post('/api/v1/rooms', {
      'nickname': nickname,
      'snapshot': snapshot.toJson(),
      'password': pin,
    });
    return _sessionFrom(body, nickname, pin);
  }

  /// 用 8 位房间号和 4 位 PIN 加入。
  Future<RoomSession> join({
    required String code,
    required String nickname,
    required ScheduleSnapshot snapshot,
    required String pin,
  }) async {
    _validatePin(pin);
    final normalized = _normalizeCode(code);
    if (!RegExp(r'^\d{8}$').hasMatch(normalized)) {
      throw const ShareCodeException('房间号是 8 位数字');
    }
    final uploadId = await _tryUploadSnapshot(snapshot);
    if (uploadId != null) {
      try {
        final body = await _api.post('/api/v1/rooms/$normalized/members', {
          'nickname': nickname,
          'snapshotUploadId': uploadId,
          'password': pin,
        });
        return _sessionFrom(body, nickname, pin);
      } on ShareCodeException {
        // 走下面的内联上传。
      }
    }
    final body = await _api.post('/api/v1/rooms/$normalized/members', {
      'nickname': nickname,
      'snapshot': snapshot.toJson(),
      'password': pin,
    });
    return _sessionFrom(body, nickname, pin);
  }

  /// 读取房间全部成员与课表。
  ///
  /// 服务端要求成员 ID 与成员令牌，防止只凭房间号读取房间。
  Future<RoomInfo> fetch(String code, {String? memberId, String? token}) async {
    final headers = <String, String>{};
    if (memberId != null && memberId.isNotEmpty) {
      headers['X-Room-Member-Id'] = memberId;
    }
    if (token != null && token.isNotEmpty) {
      headers['X-Room-Token'] = token;
    }
    final body = await _api.get(
      '/api/v1/rooms/${_normalizeCode(code)}',
      headers: headers.isEmpty ? null : headers,
    );
    await _hydrateRoom(body);
    final room = RoomInfo.fromJson(body);
    if (room == null) {
      throw const ShareCodeException('房间数据不完整');
    }
    return room;
  }

  /// 更新自己的昵称或课表快照。
  Future<RoomInfo> updateSnapshot({
    required RoomSession session,
    required ScheduleSnapshot snapshot,
  }) async {
    final uploadId = await _tryUploadSnapshot(snapshot);
    if (uploadId != null) {
      try {
        final body = await _api.put(
          '/api/v1/rooms/${session.code}/members/${session.memberId}',
          {'token': session.token, 'snapshotUploadId': uploadId},
        );
        await _hydrateRoom(body);
        final room = RoomInfo.fromJson(body);
        if (room != null) return room;
      } on ShareCodeException {
        // 走下面的内联上传。
      }
    }
    final body = await _api.put(
      '/api/v1/rooms/${session.code}/members/${session.memberId}',
      {'token': session.token, 'snapshot': snapshot.toJson()},
    );
    await _hydrateRoom(body);
    final room = RoomInfo.fromJson(body);
    if (room == null) {
      throw const ShareCodeException('房间数据不完整');
    }
    return room;
  }

  Future<String?> _tryUploadSnapshot(ScheduleSnapshot snapshot) async {
    try {
      final ticket = await _api.post('/api/v1/rooms/upload-url', const {});
      final uploadId = ticket['uploadId']?.toString() ?? '';
      final uploadUrl = ticket['uploadUrl']?.toString() ?? '';
      final rawFields = ticket['fields'];
      if (uploadId.isEmpty || uploadUrl.isEmpty || rawFields is! Map) {
        return null;
      }
      final fields = <String, String>{
        for (final entry in rawFields.entries)
          entry.key.toString(): entry.value.toString(),
      };
      await _api.uploadToPresignedPost(
        Uri.parse(uploadUrl),
        fields,
        utf8.encode(jsonEncode(snapshot.toJson())),
      );
      return uploadId;
    } on ShareCodeException {
      return null;
    }
  }

  /// 成员只带 snapshotUrl 时，直接向对象存储下载并补回内联快照。
  Future<void> _hydrateRoom(Map<String, dynamic> body) async {
    final members = body['members'];
    if (members is! List) return;
    await Future.wait([
      for (final member in members)
        if (member is Map &&
            (member['snapshotUrl']?.toString() ?? '').isNotEmpty)
          () async {
            final snapshot = await _api.getJsonFromUrl(
              Uri.parse(member['snapshotUrl'].toString()),
            );
            member['snapshot'] = snapshot;
          }(),
    ]);
  }

  /// 退出房间；房主退出时服务端会把房主转给最早加入的人。
  Future<void> leave(RoomSession session) async {
    await _api.delete(
      '/api/v1/rooms/${session.code}/members/${session.memberId}',
      {'token': session.token, 'actor': session.memberId},
    );
  }

  /// 房主移除成员。
  Future<void> kick(RoomSession session, String memberId) async {
    await _api.delete('/api/v1/rooms/${session.code}/members/$memberId', {
      'token': session.token,
      'actor': session.memberId,
    });
  }

  /// 解散房间（仅房主）。
  Future<void> dissolve(RoomSession session) async {
    await _api.delete('/api/v1/rooms/${session.code}', {
      'token': session.token,
      'memberId': session.memberId,
    });
  }

  String _normalizeCode(String code) {
    return code.trim().replaceAll(RegExp(r'[\s-]+'), '');
  }

  void _validatePin(String pin) {
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw const ShareCodeException('访问密码是 4 位数字');
    }
  }

  RoomSession _sessionFrom(
    Map<String, dynamic> body,
    String nickname,
    String pin,
  ) {
    final code = body['code']?.toString() ?? '';
    final memberId = body['memberId']?.toString() ?? '';
    final token = body['token']?.toString() ?? '';
    if (code.isEmpty || memberId.isEmpty || token.isEmpty) {
      throw const ShareCodeException('服务未返回房间凭证');
    }
    return RoomSession(
      code: code,
      memberId: memberId,
      token: token,
      nickname: nickname,
      expiresAt: (body['expiresAt'] as num?)?.toInt() ?? 0,
      pin: pin,
    );
  }

  /// 读取本机保存的房间身份。
  Future<RoomSession?> loadSession() async {
    final prefs = await _prefs;
    final key = _keyFor(sessionStorageKey);
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return RoomSession.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(RoomSession? session) async {
    final prefs = await _prefs;
    final key = _keyFor(sessionStorageKey);
    if (session == null) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(key, jsonEncode(session.toJson()));
  }

  /// 读取最后一次成功同步的房间内容。
  ///
  /// 房间过期后服务端已经没有数据，但成员刚才看到的内容不该立刻消失，
  /// 所以本地留一份缓存，界面据此标注「已过期，显示的是某时的数据」。
  Future<RoomInfo?> loadCachedRoom() async {
    final prefs = await _prefs;
    final key = _keyFor(cacheStorageKey);
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return RoomInfo.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedRoom(RoomInfo? room) async {
    final prefs = await _prefs;
    final key = _keyFor(cacheStorageKey);
    if (room == null) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(key, jsonEncode(_roomToJson(room)));
  }

  Map<String, Object?> _roomToJson(RoomInfo room) => {
    'code': room.code,
    'expiresAt': room.expiresAt,
    'ownerId': room.ownerId,
    'members': [
      for (final member in room.members)
        {
          'id': member.id,
          'nickname': member.nickname,
          'owner': member.isOwner,
          'snapshot': member.snapshot.toJson(),
        },
    ],
  };

  void dispose() => _api.dispose();
}
