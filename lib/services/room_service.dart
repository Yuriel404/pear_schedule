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

  static const String collectionStorageKey = 'share_room_collection';

  /// 旧版单房间存档键，仅用于首次加载时迁移。
  static const String sessionStorageKey = 'share_room_session';
  static const String cacheStorageKey = 'share_room_cache';

  /// 服务端已给出正式业务结果的错误码；这些错误换内联上传也会得到同样结果。
  static const Set<String> _finalRoomErrorCodes = {
    'invalid_pin',
    'wrong_pin',
    'invalid_ttl',
    'permanent_limit',
    'rooms_disabled',
    'rate_limited',
    'room_not_found',
    'room_forbidden',
    'nickname_taken',
    'already_joined',
    'room_full',
  };

  bool _canFallbackAfterDirect(ShareCodeException error) =>
      !_finalRoomErrorCodes.contains(error.code);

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
  /// [ttlMinutes] 为空时由服务端使用默认有效期，0 表示永久有效。
  /// 快照优先直传到 S3，服务端未启用直传时退回内联 JSON 上传。
  Future<RoomSession> create({
    required String nickname,
    required ScheduleSnapshot snapshot,
    required String pin,
    int? ttlMinutes,
  }) async {
    _validatePin(pin);
    final uploadId = await _tryUploadSnapshot(snapshot);
    if (uploadId != null) {
      try {
        final body = await _api.post('/api/v1/rooms', {
          'nickname': nickname,
          'snapshotUploadId': uploadId,
          'password': pin,
          'ttlMinutes': ?ttlMinutes,
        });
        return _sessionFrom(body, nickname, pin);
      } on ShareCodeException catch (error) {
        // 直传路径的存储侧失败才退回内联上传；业务拒绝原样抛给调用方。
        if (!_canFallbackAfterDirect(error)) rethrow;
      }
    }
    final body = await _api.post('/api/v1/rooms', {
      'nickname': nickname,
      'snapshot': snapshot.toJson(),
      'password': pin,
      'ttlMinutes': ?ttlMinutes,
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
      } on ShareCodeException catch (error) {
        // 直传路径的存储侧失败才退回内联上传；业务拒绝原样抛给调用方。
        if (!_canFallbackAfterDirect(error)) rethrow;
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
      } on ShareCodeException catch (error) {
        // 走下面的内联上传。
        if (!_canFallbackAfterDirect(error)) rethrow;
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

  /// 读取本机保存的全部房间；旧版单房间存档会自动转换成一个房间。
  Future<RoomCollection> loadRooms() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyFor(collectionStorageKey));
    if (raw != null && raw.isNotEmpty) {
      try {
        final parsed = RoomCollection.fromJson(jsonDecode(raw));
        if (parsed != null) return parsed;
      } catch (_) {
        // 新格式损坏时继续尝试旧版存档。
      }
    }
    return _loadLegacyRooms(prefs);
  }

  RoomCollection _loadLegacyRooms(SharedPreferences prefs) {
    RoomSession? session;
    final sessionRaw = prefs.getString(_keyFor(sessionStorageKey));
    if (sessionRaw != null && sessionRaw.isNotEmpty) {
      try {
        session = RoomSession.fromJson(jsonDecode(sessionRaw));
      } catch (_) {
        session = null;
      }
    }
    if (session == null) return const RoomCollection();
    final rooms = <String, RoomInfo>{};
    final cacheRaw = prefs.getString(_keyFor(cacheStorageKey));
    if (cacheRaw != null && cacheRaw.isNotEmpty) {
      try {
        final cached = RoomInfo.fromJson(jsonDecode(cacheRaw));
        if (cached != null && cached.code == session.code) {
          rooms[session.code] = cached;
        }
      } catch (_) {
        // 忽略损坏的旧缓存，会话身份仍保留。
      }
    }
    return RoomCollection(
      sessions: [session],
      rooms: rooms,
      activeCode: session.code,
    );
  }

  /// 原子写回全部房间；空集合会清掉新键与旧版单房间键。
  Future<void> saveRooms(RoomCollection collection) async {
    final prefs = await _prefs;
    final key = _keyFor(collectionStorageKey);
    if (collection.sessions.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(collection.toJson()));
    }
    await prefs.remove(_keyFor(sessionStorageKey));
    await prefs.remove(_keyFor(cacheStorageKey));
  }

  void dispose() => _api.dispose();
}
