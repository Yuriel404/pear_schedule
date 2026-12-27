import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'exam_info_key.g.dart';
import 'exam_info_key_codec.dart';
import 'managed_http_client.dart';

/// 一条座位记录，来自 `GET /api/v1/seat?sid=<学号>`。
class ExamSeatHit {
  const ExamSeatHit({
    required this.course,
    required this.examDate,
    required this.examStart,
    required this.location,
    required this.roomNo,
    required this.room,
    required this.seat,
    required this.name,
    this.examEnd = '',
    this.teacher = '',
    this.noticeId = '',
    this.noticeUrl = '',
    this.sourceUrl = '',
  });

  /// 课程名，取自签到单原文。
  final String course;

  /// 考试日期，`YYYY-MM-DD`。
  final String examDate;

  /// 开始时刻，`HH:MM`。
  final String examStart;

  /// 结束时刻，`HH:MM`。缺失时为空串。
  final String examEnd;

  /// 任课教师 / 监考教师。缺失时为空串。
  final String teacher;

  /// 楼栋，例如 `第 I 教学楼`。
  final String location;

  /// 考场编号，例如 `第3考场`。
  final String roomNo;

  /// 教室号，例如 `I-105`。
  final String room;

  /// 座位号。
  final String seat;

  /// 姓名。
  final String name;

  /// 对应通知的 ID。
  final String noticeId;

  /// 研究生院官网原文地址。
  final String noticeUrl;

  /// 签到单的上游 xlsx 地址，可直接用浏览器下载。
  final String sourceUrl;

  factory ExamSeatHit.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString().trim() ?? '';
    return ExamSeatHit(
      course: text('course'),
      examDate: text('exam_date'),
      examStart: text('exam_start'),
      examEnd: text('exam_end'),
      location: text('location'),
      roomNo: text('room_no'),
      room: text('room'),
      seat: text('seat'),
      name: text('name'),
      teacher: text('teacher'),
      noticeId: text('notice_id'),
      noticeUrl: text('notice_url'),
      sourceUrl: text('source_url'),
    );
  }

  /// 组合成 App 通用考试时间文本：`YYYY-MM-DD HH:MM~HH:MM`。
  ///
  /// 只有开始时刻时退化为 `YYYY-MM-DD HH:MM`；没有开始时刻只有日期时用日期。
  /// [parseExamTimeRange] 对这两种都有兜底。
  String get examTimeText {
    final date = examDate.trim();
    final start = examStart.trim();
    final end = examEnd.trim();
    if (date.isEmpty) {
      return end.isEmpty ? start : '$start~$end';
    }
    if (start.isEmpty) {
      return date;
    }
    if (end.isEmpty) {
      return '$date $start';
    }
    return '$date $start~$end';
  }

  /// 课程名归一：全角罗马数字转 ASCII，去掉空白与各类括号，转大写。
  ///
  /// 门户页面写「高等工程数学I」，签到单原文可能是「高等工程数学Ⅰ」，
  /// 不归一就永远匹配不上。
  static String normalizeCourseName(String value) {
    return value
        .replaceAll('\u00a0', ' ')
        .replaceAll('Ⅰ', 'I')
        .replaceAll('Ⅱ', 'II')
        .replaceAll('Ⅲ', 'III')
        .replaceAll(RegExp(r'[\s（）()\[\]【】]'), '')
        .toUpperCase();
  }

  /// 与课表里的考试条目比对：日期必须相同，课程名归一后相等。
  ///
  /// 两处课程名的一方只是另一方的一部分（例如签到单多了班级后缀）时也算命中，
  /// 但要求较短的一侧至少四个字符，避免「数学」这类过短的词误匹配。
  bool matches({required String date, required String normalizedCourse}) {
    if (date.isEmpty || examDate.isEmpty || date != examDate) {
      return false;
    }
    final mine = normalizeCourseName(course);
    if (mine.isEmpty || normalizedCourse.isEmpty) {
      return false;
    }
    if (mine == normalizedCourse) {
      return true;
    }
    final shorter = mine.length <= normalizedCourse.length
        ? mine
        : normalizedCourse;
    final longer = mine.length <= normalizedCourse.length
        ? normalizedCourse
        : mine;
    return shorter.length >= 4 && longer.contains(shorter);
  }
}

/// 考试信息服务客户端。
///
/// 直连 `https://exam-info.njust.store`，按文档用 HMAC-SHA256 签名请求。
/// 密钥经 `--dart-define=EXAM_INFO_KEY` 注入（十六进制密文），见
/// `exam_info_key_codec.dart`。密钥缺失时 [isConfigured] 为 false，调用方
/// 直接跳过座位查询，不影响其他功能。
class ExamInfoService {
  const ExamInfoService({http.Client? client, String? secret})
    : _client = client,
      _secretOverride = secret;

  /// 测试注入用；为空时按统一请求管理器的 `content` 车道发请求。
  final http.Client? _client;

  /// 测试注入用；为空时从 `--dart-define=EXAM_INFO_KEY` 解码。
  final String? _secretOverride;

  static const String _baseUrl = 'https://exam-info.njust.store';
  static const String _seatPath = '/api/v1/seat';
  static const String _keyId = 'app';
  static const Duration _timeout = Duration(seconds: 12);
  static const Duration _cacheTtl = Duration(minutes: 5);

  static String? _cachedEnvSecret;
  static final Map<String, _CachedSeats> _cache = <String, _CachedSeats>{};

  String get _secret {
    final override = _secretOverride;
    if (override != null) {
      return override;
    }
    final cached = _cachedEnvSecret;
    if (cached != null) {
      return cached;
    }
    // 混淆后的密钥直接写在源码生成的常量里（见 exam_info_key.g.dart），
    // 不再依赖构建期 --dart-define 注入。
    final decoded = decodeExamInfoKey(kEncodedExamInfoKey);
    _cachedEnvSecret = decoded;
    return decoded;
  }

  /// 是否配置了密钥。未配置时座位查询一律跳过。
  bool get isConfigured => _secret.isNotEmpty;

  /// 按学号查座位。返回 null 表示请求失败（网络、签名、服务端错误），
  /// 返回空列表表示该学号没有座位记录。
  ///
  /// 失败不外抛：座位号只是展示字段，不能让整次考试同步失败。
  Future<List<ExamSeatHit>?> fetchSeats(String sid) async {
    final query = 'sid=${Uri.encodeQueryComponent(sid)}';
    final cached = _cache[query];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.hits;
    }
    final secret = _secret;
    if (secret.isEmpty || sid.trim().isEmpty) {
      return null;
    }

    final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000)
        .toString();
    final nonce = _buildNonce();
    final canonical = <String>[
      'GET',
      _seatPath,
      query,
      timestamp,
      nonce,
    ].join('\n');
    final signature = Hmac(
      sha256,
      utf8.encode(secret),
    ).convert(utf8.encode(canonical)).toString();

    final client =
        _client ?? managedHttpClient(lane: 'content', label: '考试座位查询');
    final ownsClient = _client == null;
    try {
      final response = await client
          .get(
            Uri.parse('$_baseUrl$_seatPath?$query'),
            headers: <String, String>{
              'X-Key-Id': _keyId,
              'X-Timestamp': timestamp,
              'X-Nonce': nonce,
              'X-Signature': signature,
              'Accept': 'application/json',
            },
          )
          .timeout(_timeout);
      if (response.statusCode != 200) {
        return null;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        return null;
      }
      final rawHits = decoded['hits'];
      if (rawHits is! List) {
        return const <ExamSeatHit>[];
      }
      final hits = <ExamSeatHit>[
        for (final item in rawHits)
          if (item is Map)
            ExamSeatHit.fromJson(Map<String, dynamic>.from(item)),
      ];
      _cache[query] = _CachedSeats(
        hits: hits,
        expiresAt: DateTime.now().add(_cacheTtl),
      );
      return hits;
    } catch (_) {
      // 座位查询是附加信息：超时、证书、解析异常都在这里终止，调用方降级。
      return null;
    } finally {
      // 自建的客户端用完即关；外部注入的客户端由调用方负责生命周期。
      if (ownsClient) client.close();
    }
  }

  /// 服务端要求每次请求的随机串不重复，用时间戳加随机字节降低碰撞概率。
  static String _buildNonce() {
    final random = Random.secure();
    final bytes = List<int>.generate(8, (_) => random.nextInt(256));
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${DateTime.now().microsecondsSinceEpoch}-$hex';
  }
}

class _CachedSeats {
  const _CachedSeats({required this.hits, required this.expiresAt});

  final List<ExamSeatHit> hits;
  final DateTime expiresAt;
}
