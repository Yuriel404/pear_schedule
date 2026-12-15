import 'dart:convert';

import 'package:http/http.dart' as http;

import 'managed_http_client.dart';

import '../models/app_credits.dart';
import '../models/common_links.dart';
import '../models/remote_feature_flags.dart';
import '../models/remote_notice.dart';
import '../models/semester_date_catalog.dart';
import 'app_user_agent.dart';
import 'diagnostic_http_client.dart';
import 'diagnostic_log.dart';
import 'remote_endpoints.dart';
import 'server_clock.dart';

/// 远端内容（更新信息、公告）的读取。
///
/// 这个模块的设计前提是「它随时可能失效」：地址写错、CDN 掉线、网关返回半截
/// HTML、字段改名、被运营商劫持插广告……都属于正常情况，而不是异常。
///
/// 因此**任何一个环节出问题都只返回空结果**：不抛异常、不弹提示、不产生用户
/// 可见的错误。上层拿不到数据就什么都不做，效果等同于没调用过。
class RemoteContentService {
  RemoteContentService({
    http.Client? client,
    this.timeout = const Duration(seconds: 8),
    DiagnosticLog? diagnostics,
    ServerClock? clock,
  }) : _client = client,
       _diagnostics = diagnostics,
       _clock = clock;

  /// 更新信息（`version` / `notes`）。
  static final Uri updateUri = Uri.parse(RemoteEndpoints.packageInfoUrl);

  /// 公告列表。
  static final Uri noticeUri = Uri.parse(RemoteEndpoints.noticeUrl);

  /// 云端校历：一个文件里包含全部学期的开学日期。
  static final Uri semesterDateUri = Uri.parse(
    RemoteEndpoints.semesterDatesUrl,
  );

  /// 常用链接表：分组、条目与地址，可随时在 CDN 上增删替换。
  static final Uri commonLinksUri = Uri.parse(RemoteEndpoints.commonLinksUrl);

  /// 功能开关：控制审核中 / 灰度功能是否对用户可见。
  static final Uri featureFlagsUri = Uri.parse(RemoteEndpoints.featureFlagsUrl);

  /// 感谢名单：分组与成员（头像可选）。
  static final Uri creditsUri = Uri.parse(RemoteEndpoints.creditsUrl);

  /// 外部传入的 HTTP 客户端；为空时每次请求自建并及时关闭（便于测试注入）。
  final http.Client? _client;

  /// 诊断日志；为空时完全不记，保证模块可以独立使用。
  final DiagnosticLog? _diagnostics;

  /// 服务器时间校准；为空时不做校准（事件时刻全部沿用设备时间）。
  final ServerClock? _clock;

  /// 单次请求超时。这两个接口都是"有就用、没有就算了"，不值得让用户等。
  final Duration timeout;

  /// 统一请求头：CDN 侧日志据此区分 App 版本（Web 端该头由浏览器接管，
  /// 设置也会被忽略，因此两种平台共用同一份常量）。
  static final Map<String, String> _requestHeaders = {
    'User-Agent': AppUserAgent.client,
  };

  /// 拉取更新信息。请求失败、响应为空、或解析不出 → null。
  Future<RemoteUpdate?> fetchUpdate() async {
    final payload = await _getJson(updateUri, '更新信息');
    if (payload == null) return null;
    return RemoteUpdate.tryParse(payload);
  }

  /// 拉取公告。请求失败、响应为空、或解析不出 → 空列表。
  Future<List<RemoteNotice>> fetchNotices() async {
    final payload = await _getJson(noticeUri, '公告');
    if (payload == null) return const [];
    return RemoteNotice.tryParseList(payload);
  }

  /// 拉取常用链接表。请求失败、响应为空、或解析不出 → 内置兜底表。
  ///
  /// 这里只负责「远端有什么」，缓存与兜底策略在 CommonLinksRepository。
  Future<CommonLinksCatalog> fetchCommonLinks() async {
    final payload = await _getJson(commonLinksUri, '常用链接');
    if (payload == null) return CommonLinksCatalog.builtIn;
    return CommonLinksCatalog.tryParse(payload);
  }

  /// 拉取感谢名单。请求失败、响应为空、或解析不出 → 内置名单。
  ///
  /// 与其他远端内容一样静默失败：名单只是致谢，拉不到也不该在「关于」里冒出
  /// 一条网络错误。缓存策略在 CreditsRepository。
  Future<AppCreditsCatalog> fetchCredits() async {
    final payload = await _getJson(creditsUri, '感谢名单');
    if (payload == null) return AppCreditsCatalog.builtIn;
    return AppCreditsCatalog.tryParse(payload);
  }

  /// 拉取功能开关。请求失败、响应为空、或解析不出 → 全关。
  ///
  /// 与其他接口一样静默失败：拿不到配置就把所有功能当作未开启，
  /// 宁可让新功能暂时不可见，也不能因为 CDN 故障意外放开审核中的功能。
  Future<RemoteFeatureFlags> fetchFeatureFlags() async {
    final payload = await _getJson(featureFlagsUri, '功能开关');
    if (payload == null) return RemoteFeatureFlags.disabled;
    return RemoteFeatureFlags.tryParse(payload);
  }

  /// 拉取云端校历。请求失败、响应为空、或解析不出 → null。
  ///
  /// 「拉到一份文件但里面没有任何学期」与「完全拉不到」是不同的结果：
  /// 前者返回空校历（界面据此提示"云端暂未提供该学期"），后者返回 null。
  Future<SemesterDateCatalog?> fetchSemesterDates() async {
    final payload = await _getJson(semesterDateUri, '云端校历');
    if (payload == null) return null;
    return SemesterDateCatalog.tryParse(payload);
  }

  /// 唯一的网络出口：所有失败都在这里被吃掉，绝不上抛。
  Future<Object?> _getJson(Uri uri, String label) async {
    final client =
        _client ??
        managedHttpClient(
          lane: 'content',
          label: '远程内容',
          inner: DiagnosticHttpClient(sink: _diagnostics, label: label),
        );
    final ownsClient = _client == null;
    try {
      final response = await client
          .get(uri, headers: _requestHeaders)
          .timeout(timeout);
      // 任何一个响应都带着服务器的 `Date`：不论后面解析成功与否，先把这一刻
      // 用来校准设备时钟（零额外请求——客户端本来就要打这几个地址）。
      _syncClock(response);
      if (response.statusCode != 200) {
        _log('$label 获取失败', 'HTTP ${response.statusCode}  $uri');
        return null;
      }
      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        _log('$label 响应为空', '$uri');
        return null;
      }
      // 远端偶尔会发非 UTF-8 内容；allowMalformed 保证这里不会因编码问题中断。
      final text = utf8.decode(bytes, allowMalformed: true).trim();
      if (text.isEmpty) {
        _log('$label 响应为空', '$uri');
        return null;
      }
      return jsonDecode(text);
    } catch (error) {
      // 网络异常、超时、非 JSON 内容……对用户仍然静默（没有数据就是没有
      // 数据），但必须落进诊断日志：之前这里什么都不记，「这次请求到底
      // 有没有发出去、败在哪」完全无从排查，上层还会拿旧缓存继续判定。
      _log('$label 获取失败', error.toString());
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// 只写诊断日志。它不面向用户，因此不算"可见反馈"。
  void _log(String step, String detail) {
    _diagnostics?.add(step: step, detail: detail);
  }

  /// 用响应头的 `Date` 校准设备时钟。
  ///
  /// 头**缺失**是正常的（有些中间层不发）：静默跳过，不记日志，免得每个请求
  /// 都往诊断日志里塞一条。头**存在但解析不出**才算异常，记一条便于排查。
  void _syncClock(http.Response response) {
    final clock = _clock;
    if (clock == null) return;
    final date = response.headers['date'];
    if (clock.observe(date: date, age: response.headers['age'])) return;
    if (date == null) return;
    _log('服务器时间校准失败', 'Date: $date');
  }
}
