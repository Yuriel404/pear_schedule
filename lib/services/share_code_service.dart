import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/share_payload.dart';
import 'share_api_client.dart';
import 'share_ics_renderer.dart';
import 'share_service_base.dart';

export 'share_service_base.dart';

/// 创建成功后的分享码。
class CreatedShareCode {
  const CreatedShareCode({
    required this.code,
    required this.expiresAt,
    required this.ttlSeconds,
  });

  final String code;
  final DateTime expiresAt;
  final int ttlSeconds;
}

/// 生成成功后的日历短链。
class IcsLink {
  const IcsLink({
    required this.code,
    required this.url,
    required this.expiresAt,
    required this.ttlSeconds,
    required this.eventCount,
    required this.bytes,
    required this.warnings,
  });

  final String code;
  final String url;
  final DateTime expiresAt;
  final int ttlSeconds;
  final int eventCount;
  final int bytes;
  final List<String> warnings;
}

/// 从服务器取回的分享内容。
class FetchedShare {
  const FetchedShare({
    required this.code,
    required this.owner,
    required this.title,
    required this.source,
    required this.expiresAt,
    required this.views,
    required this.payload,
  });

  final String code;
  final String owner;
  final String title;
  final String source;
  final DateTime? expiresAt;
  final int views;
  final ShareSchedulePayload payload;
}

/// 分享服务客户端。
///
/// 只做三件事：创建本站分享码、读取本站分享码、解析 WakeUp 分享口令。
/// 所有网络错误都转成 [ShareCodeException]，界面只需展示消息。
class ShareCodeService {
  ShareCodeService({http.Client? client, String? baseUrl})
    : _api = ShareApiClient(client: client, baseUrl: baseUrl),
      _baseUrl = (baseUrl ?? ShareServiceEndpoints.baseUrl).trim();

  final ShareApiClient _api;
  final String _baseUrl;

  bool get isAvailable => _api.isAvailable;

  /// 创建本站分享码。
  ///
  /// 优先走预签名直传：正文直接 PUT 到对象存储，服务端只校验并登记元数据；
  /// 服务端未启用直传或该链路失败时，自动退回普通 JSON 上传。
  Future<CreatedShareCode> create({
    required ShareSchedulePayload payload,
    String owner = '',
  }) async {
    final direct = await _tryCreateDirect(payload: payload, owner: owner);
    if (direct != null) return direct;

    final body = await _api.post('/api/v1/shares', {
      'owner': owner,
      'payload': payload.toJson(),
    });
    final code = body['code']?.toString() ?? '';
    if (code.isEmpty) {
      throw const ShareCodeException('分享服务未返回分享码');
    }
    final expiresAt = (body['expiresAt'] as num?)?.toInt() ?? 0;
    return CreatedShareCode(
      code: code,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000),
      ttlSeconds: (body['ttlSeconds'] as num?)?.toInt() ?? 0,
    );
  }

  Future<CreatedShareCode?> _tryCreateDirect({
    required ShareSchedulePayload payload,
    required String owner,
  }) async {
    try {
      final ticket = await _api.post('/api/v1/shares/upload-url', {
        'owner': owner,
      });
      final code = ticket['code']?.toString() ?? '';
      final uploadUrl = ticket['uploadUrl']?.toString() ?? '';
      final rawFields = ticket['fields'];
      if (code.isEmpty || uploadUrl.isEmpty || rawFields is! Map) return null;
      final fields = <String, String>{
        for (final entry in rawFields.entries)
          entry.key.toString(): entry.value.toString(),
      };
      await _api.uploadToPresignedPost(
        Uri.parse(uploadUrl),
        fields,
        utf8.encode(jsonEncode(payload.toJson())),
      );
      final body = await _api.post('/api/v1/shares/$code/complete', {
        'owner': owner,
      });
      final createdCode = body['code']?.toString() ?? '';
      if (createdCode.isEmpty) return null;
      final expiresAt = (body['expiresAt'] as num?)?.toInt() ?? 0;
      return CreatedShareCode(
        code: createdCode,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000),
        ttlSeconds: (body['ttlSeconds'] as num?)?.toInt() ?? 0,
      );
    } on ShareCodeException {
      // 没有直传能力的服务端、旧版本服务端或对象存储链路异常时走内联上传。
      return null;
    }
  }

  /// 生成 .ics 日历短链。
  ///
  /// 优先在客户端本地渲染 `.ics`，通过预签名 POST 直传对象存储，再由服务端
  /// 校验并登记链接；服务端未启用直传或本地渲染失败时，退回原来的服务端
  /// 渲染接口。
  Future<IcsLink> createIcs({
    required ShareSchedulePayload payload,
    String owner = '',
  }) async {
    final direct = await _tryCreateIcsDirect(payload: payload, owner: owner);
    if (direct != null) return direct;

    final body = await _api.post('/api/v1/ics/shares', {
      'owner': owner,
      'payload': payload.toJson(),
    });
    return _icsLinkFrom(body);
  }

  Future<IcsLink?> _tryCreateIcsDirect({
    required ShareSchedulePayload payload,
    required String owner,
  }) async {
    try {
      final ticket = await _api.post('/api/v1/ics/upload-url', const {});
      final code = ticket['code']?.toString() ?? '';
      final uploadUrl = ticket['uploadUrl']?.toString() ?? '';
      final rawFields = ticket['fields'];
      if (code.isEmpty || uploadUrl.isEmpty || rawFields is! Map) return null;
      final fields = <String, String>{
        for (final entry in rawFields.entries)
          entry.key.toString(): entry.value.toString(),
      };
      final host = Uri.tryParse(_baseUrl)?.host ?? '';
      final rendered = renderShareIcs(
        payload,
        code: code,
        uidDomain: host.isEmpty ? 'pear-schedule' : host,
      );
      if (rendered.eventCount == 0) return null;
      await _api.uploadToPresignedPost(
        Uri.parse(uploadUrl),
        fields,
        utf8.encode(rendered.content),
      );
      final body = await _api.post('/api/v1/ics/$code/complete', {
        'owner': owner,
        'title': payload.title,
        'school': payload.school,
      });
      return _icsLinkFrom(body);
    } on ShareCodeException {
      return null;
    } on FormatException {
      return null;
    }
  }

  IcsLink _icsLinkFrom(Map<String, dynamic> body) {
    final url = body['url']?.toString() ?? '';
    if (url.isEmpty) {
      throw const ShareCodeException('服务未返回日历链接');
    }
    final expiresAt = (body['expiresAt'] as num?)?.toInt() ?? 0;
    return IcsLink(
      code: body['code']?.toString() ?? '',
      url: url,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000),
      ttlSeconds: (body['ttlSeconds'] as num?)?.toInt() ?? 0,
      eventCount: (body['eventCount'] as num?)?.toInt() ?? 0,
      bytes: (body['bytes'] as num?)?.toInt() ?? 0,
      warnings: [
        for (final item in (body['warnings'] as List<dynamic>? ?? const []))
          item.toString(),
      ],
    );
  }

  /// 读取本站分享码。
  Future<FetchedShare> fetch(String code) async {
    final normalized = _normalizeCode(code);
    final body = await _api.get('/api/v1/shares/$normalized');
    Object? payload = body['payload'];
    if (payload is! Map<String, dynamic>) {
      final payloadUrl = body['payloadUrl']?.toString() ?? '';
      if (payloadUrl.isNotEmpty) {
        payload = await _api.getJsonFromUrl(Uri.parse(payloadUrl));
      }
    }
    if (payload is! Map<String, dynamic>) {
      throw const ShareCodeException('分享内容为空');
    }
    final expiresAt = (body['expiresAt'] as num?)?.toInt() ?? 0;
    return FetchedShare(
      code: body['code']?.toString() ?? normalized,
      owner: body['owner']?.toString() ?? '',
      title: body['title']?.toString() ?? '',
      source: body['source']?.toString() ?? '',
      expiresAt: expiresAt == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000),
      views: (body['views'] as num?)?.toInt() ?? 0,
      payload: ShareSchedulePayload.fromJson(payload),
    );
  }

  /// 解析 WakeUp 分享口令。
  ///
  /// 解析在服务端完成：客户端不持有 WakeUp 的协议常量与设备标识，
  /// 也不需要内置其安装包。
  Future<ShareSchedulePayload> importWakeup(String code) async {
    final normalized = _normalizeCode(code);
    final body = await _api.post('/api/v1/wakeup/import', {'code': normalized});
    final payload = body['payload'];
    if (payload is! Map<String, dynamic>) {
      throw const ShareCodeException('口令解析结果为空');
    }
    return ShareSchedulePayload.fromJson(payload);
  }

  String _normalizeCode(String code) {
    final normalized = code.trim().toLowerCase();
    if (normalized.length != 32 ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(normalized)) {
      throw const ShareCodeException('分享码应为 32 位十六进制字符');
    }
    return normalized;
  }

  void dispose() => _api.dispose();
}
