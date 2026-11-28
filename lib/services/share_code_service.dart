import 'package:http/http.dart' as http;

import '../models/share_payload.dart';
import 'share_api_client.dart';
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
    : _api = ShareApiClient(client: client, baseUrl: baseUrl);

  final ShareApiClient _api;

  bool get isAvailable => _api.isAvailable;

  /// 创建本站分享码。
  Future<CreatedShareCode> create({
    required ShareSchedulePayload payload,
    String owner = '',
  }) async {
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

  /// 生成 .ics 日历短链。
  ///
  /// 由服务端渲染日历文件并写入存储（本地目录或对象存储），返回可直接
  /// 交给课表机器人的链接。链接有效期由服务端配置，默认 60 分钟。
  Future<IcsLink> createIcs({
    required ShareSchedulePayload payload,
    String owner = '',
  }) async {
    final body = await _api.post('/api/v1/ics/shares', {
      'owner': owner,
      'payload': payload.toJson(),
    });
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
    final payload = body['payload'];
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
