import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'diagnostic/alert_center.dart';
import 'diagnostic/diagnostic_level.dart';
import 'diagnostic/response_body.dart';
import 'diagnostic_sink.dart';
import 'diagnostic_store.dart';
import 'device_model_service.dart';
import 'preferences_service.dart';

/// 界面内存窗口条数。磁盘上的历史由 [DiagnosticPolicy] 控制。
const _maxEntries = 200;

/// 一次 HTTP 交互的完整记录。
///
/// 请求与响应都按原样保存：URL、请求头、请求体、响应头与响应正文都不改写。
/// 只有这样，用户拿这份日志复现问题时才对得上真实请求。
class DiagnosticHttpRecord {
  const DiagnosticHttpRecord({
    required this.method,
    required this.url,
    this.requestHeaders = const {},
    this.requestBody = '',
    this.responseHeaders = const {},
    this.statusCode,
    this.reasonPhrase,
    this.durationMs,
    this.connectMs,
    this.ttfbMs,
    this.downloadMs,
    this.redirectCount = 0,
    this.timingSource = 'http',
    this.response,
    this.error = '',
  });

  factory DiagnosticHttpRecord.fromJson(Map<String, dynamic> json) {
    Map<String, String> readMap(Object? raw) => {
      for (final entry in (raw as Map?)?.entries ?? const <MapEntry>[])
        entry.key.toString(): entry.value.toString(),
    };
    final rawResponse = json['response'];
    final response = rawResponse is Map
        ? ResponseBody.fromJson(Map<String, Object?>.from(rawResponse))
        // 兼容更早的段落：那时正文存在 responseBody 里，同样是完整原文，
        // 直接读回来即可，不截断、不改写。
        : ResponseBody.fromLegacyText(
            json['responseBody']?.toString() ?? '',
            (json['responseByteLength'] as num?)?.toInt() ?? 0,
          );
    return DiagnosticHttpRecord(
      method: json['method']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      requestHeaders: readMap(json['requestHeaders']),
      requestBody: json['requestBody']?.toString() ?? '',
      responseHeaders: readMap(json['responseHeaders']),
      statusCode: (json['statusCode'] as num?)?.toInt(),
      reasonPhrase: json['reasonPhrase']?.toString(),
      durationMs: (json['durationMs'] as num?)?.toInt(),
      connectMs: (json['connectMs'] as num?)?.toInt(),
      ttfbMs: (json['ttfbMs'] as num?)?.toInt(),
      downloadMs: (json['downloadMs'] as num?)?.toInt(),
      redirectCount: (json['redirectCount'] as num?)?.toInt() ?? 0,
      timingSource: json['timingSource']?.toString() ?? 'http',
      response: response,
      error: json['error']?.toString() ?? '',
    );
  }

  final String method;
  final String url;
  final Map<String, String> requestHeaders;
  final String requestBody;
  final Map<String, String> responseHeaders;
  final int? statusCode;
  final String? reasonPhrase;

  /// 整条请求（含重定向）的墙钟耗时。
  final int? durationMs;

  /// 建连接耗时：DNS + TCP + TLS，到请求可以发出为止。
  ///
  /// 用来区分「连不上」和「连上了没响应」：连接耗时很长说明卡在建连，
  /// 连接很快但 TTFB 很长说明服务端不吐数据。
  final int? connectMs;

  /// 首字节耗时：请求发出 → 响应头到达。
  final int? ttfbMs;

  /// 响应头到达 → 正文字节读完的耗时。
  final int? downloadMs;
  final int redirectCount;

  /// 耗时来源：`http` 为本次请求实测；`probe` 为独立探针（不等价于本请求）。
  final String timingSource;

  /// 响应正文（原文，未脱敏、未摘要）。
  final ResponseBody? response;

  /// 请求失败（没有拿到响应）时的异常原文。
  ///
  /// [statusCode] 为空且本字段非空 = 这次请求根本没走完（断网、超时、握手
  /// 失败、被重定向策略拦下）；[statusCode] 有值 = 服务端确实回了响应。
  final String error;

  bool get failedWithoutResponse => statusCode == null;

  int get responseByteLength => response?.byteLength ?? 0;

  Map<String, dynamic> toJson() => {
    'method': method,
    'url': url,
    'requestHeaders': requestHeaders,
    'requestBody': requestBody,
    'responseHeaders': responseHeaders,
    'statusCode': statusCode,
    'reasonPhrase': reasonPhrase,
    'durationMs': durationMs,
    'connectMs': connectMs,
    'ttfbMs': ttfbMs,
    'downloadMs': downloadMs,
    'redirectCount': redirectCount,
    'timingSource': timingSource,
    if (response != null) 'response': response!.toJson(),
    if (error.isNotEmpty) 'error': error,
  };

  String get statusLine {
    final code = statusCode;
    if (code == null) {
      return error.isEmpty ? '无响应' : '请求失败';
    }
    final reason = reasonPhrase?.trim() ?? '';
    return reason.isEmpty ? '$code' : '$code $reason';
  }

  String get sizeLabel {
    if (responseByteLength <= 0) return '';
    final kiloBytes = responseByteLength / 1024;
    return '  ${kiloBytes < 10 ? kiloBytes.toStringAsFixed(1) : kiloBytes.round()}KB';
  }

  /// 展示用的耗时摘要：总耗时 / 连接 / 首字节 / 下载 / 跳转次数。
  String get timingLabel {
    final parts = <String>[
      if (durationMs != null) '${durationMs}ms',
      if (connectMs != null) '连接 ${connectMs}ms',
      if (ttfbMs != null) 'TTFB ${ttfbMs}ms',
      if (downloadMs != null) '下载 ${downloadMs}ms',
      if (redirectCount > 0) '跳转 $redirectCount 次',
    ];
    return parts.isEmpty ? '' : '  ${parts.join('  ')}';
  }
}

/// 一条诊断记录：用户操作、操作步骤、解析结果，或是一次完整的 HTTP 交互。
class DiagnosticEntry {
  const DiagnosticEntry({
    required this.at,
    required this.step,
    this.detail = '',
    this.isError = false,
    this.isResult = false,
    this.isAction = false,
    this.http,
    this.level,
    this.module = '',
    this.eventType = '',
  });

  factory DiagnosticEntry.fromJson(Map<String, dynamic> json) {
    final rawHttp = json['http'];
    return DiagnosticEntry(
      at: DateTime.tryParse(json['at']?.toString() ?? '') ?? DateTime.now(),
      step: json['step']?.toString() ?? '',
      detail: json['detail']?.toString() ?? '',
      isError: json['error'] == true,
      isResult: json['result'] == true,
      isAction: json['action'] == true,
      level: _readLevel(json['level']),
      module: json['module']?.toString() ?? '',
      eventType: json['eventType']?.toString() ?? '',
      http: rawHttp is Map
          ? DiagnosticHttpRecord.fromJson(Map<String, dynamic>.from(rawHttp))
          : null,
    );
  }

  final DateTime at;
  final String step;
  final String detail;
  final bool isError;

  /// 解析结果（如“12 门课程：…”），与操作步骤区分展示。
  final bool isResult;

  /// 用户操作（打开页面、点击入口、保存图片等）。
  final bool isAction;
  final DiagnosticHttpRecord? http;

  /// 事件级别。null 表示旧数据，按 [isError] 推导，保证历史日志照常展示。
  final LogLevel? level;

  /// 产生该事件的模块（`http` / `parse` / `sync` / `db` / `ui`）。
  final String module;

  /// 事件类型，例如 `retry_succeeded`，与告警规则表一一对应。
  final String eventType;

  LogLevel get effectiveLevel =>
      level ?? (isError ? LogLevel.error : LogLevel.info);

  bool get isNetwork => http != null;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'step': step,
    'detail': detail,
    'error': isError,
    'result': isResult,
    'action': isAction,
    if (level != null) 'level': level!.name,
    if (module.isNotEmpty) 'module': module,
    if (eventType.isNotEmpty) 'eventType': eventType,
    if (http != null) 'http': http!.toJson(),
  };

  /// 展示用标签：`[失败] ` / `[操作] ` / `[结果] ` / 空。
  String get tag {
    if (level != null) {
      return switch (level!) {
        LogLevel.error => '[失败] ',
        LogLevel.warn => '[告警] ',
        LogLevel.debug => '[调试] ',
        LogLevel.info => '',
      };
    }
    if (isError) return '[失败] ';
    if (isAction) return '[操作] ';
    if (isResult) return '[结果] ';
    return '';
  }

  /// 列表里显示的一行摘要。
  String toLine() {
    final time = formatDiagnosticTime(at);
    final record = http;
    if (record == null) {
      final body = detail.isEmpty ? step : '$step $detail';
      return '$time  $tag${body.replaceAll('\n', '  ')}';
    }
    final label = step.isEmpty ? '' : '$step  ';
    return '$time  [HTTP] $label${record.method} ${record.url}  →  '
        '${record.statusLine}${record.sizeLabel}';
  }

  /// 报告里的完整内容（可多行）。
  List<String> toReportLines() {
    final record = http;
    if (record == null) {
      final prefix = '${formatDiagnosticTime(at)}  $tag';
      final body = detail.isEmpty ? step : '$step  $detail';
      return ['$prefix$body'.replaceAll('\n', '\n    ')];
    }

    final lines = <String>[
      '${formatDiagnosticTime(at)}  [HTTP]${step.isEmpty ? '' : '  $step'}',
      '  ${record.method} ${record.url}',
      '  → ${record.statusLine}${record.sizeLabel}${record.timingLabel}',
    ];
    if (record.error.isNotEmpty) {
      lines.add('  失败原因: ${record.error}');
    }
    if (record.requestHeaders.isNotEmpty) {
      lines.add('  请求头: ${_headerLine(record.requestHeaders)}');
    }
    if (record.requestBody.isNotEmpty) {
      lines.add('  请求体: ${record.requestBody}');
    }
    if (record.responseHeaders.isNotEmpty) {
      lines.add('  响应头: ${_headerLine(record.responseHeaders)}');
    }
    final response = record.response;
    if (response == null || response.isEmpty) {
      lines.add(record.failedWithoutResponse ? '  响应体: [未收到响应]' : '  响应体: [空]');
    } else {
      lines.add(
        '  响应体: kind=${response.kind}  ${response.byteLength}B'
        '${response.bodyTruncated ? '  正文已截断' : ''}',
      );
      if (response.title.isNotEmpty) {
        lines.add('  页面标题: ${response.title}');
      }
      if (response.body.isNotEmpty) {
        lines
          ..add('  正文:')
          ..addAll(response.body.split('\n').map((line) => '    $line'));
      }
    }
    return lines;
  }
}

LogLevel? _readLevel(Object? raw) {
  final name = raw?.toString();
  if (name == null || name.isEmpty) return null;
  for (final level in LogLevel.values) {
    if (level.name == name) return level;
  }
  return null;
}

String _headerLine(Map<String, String> headers) {
  return headers.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('  ');
}

String formatDiagnosticTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

/// 诊断日志。分片落盘、自动清理，用户可以在「关于 → 诊断日志」查看、导出或关闭。
class DiagnosticLog extends ChangeNotifier implements DiagnosticSink {
  DiagnosticLog(
    this._storage,
    this._store, {
    this.policy = const DiagnosticPolicy(),
    DiagnosticAlertCenter? alerts,
  }) : _alerts = alerts {
    // 告警变化要驱动界面刷新；让界面只订阅日志本身，订阅点越少越不容易漏刷。
    _alerts?.addListener(notifyListeners);
    current = this;
    activeDiagnosticSink = this;
  }

  static const _enabledStorageKey = 'diagnostic_enabled';

  /// 把记录同时打到控制台（Android logcat / 桌面终端）。
  ///
  /// 默认关闭，构建时用 `--dart-define=DIAG_TO_LOGCAT=true` 打开。用处是：
  /// 排查「页面一直停在骨架屏」这类问题时，可以直接 `adb logcat` 看请求，
  /// 不必先让用户在界面上打开日志开关、复现、再手动导出。
  ///
  /// 正式包不打开，不往 logcat 写业务数据。
  static const bool _mirrorToConsole = bool.fromEnvironment('DIAG_TO_LOGCAT');

  /// 当前活跃实例，只为「把外部 SDK 的输出转投进来」而存在。
  ///
  /// Clarity 用它自己的 `print` 打日志（`[Clarity] X: ...`），没有回调接口；
  /// 要让它出现在应用内诊断日志里，唯一入口是在 `main()` 拦当前 Zone 的
  /// print——而那里拿不到 BuildContext、也就够不到 AppScope 持有的实例，
  /// 所以留这么一个静态入口：随构造写入，随 [dispose] 清空（比对 identity，
  /// 避免把后继实例误清掉）。
  static DiagnosticLog? current;

  final PreferencesService _storage;
  final DiagnosticStore _store;

  /// 分割与保留策略：单段大小、段数上限、保留时长。
  final DiagnosticPolicy policy;

  /// 告警中心；为空时不产生告警（例如只关心落盘内容的测试场景）。
  final DiagnosticAlertCenter? _alerts;

  final List<DiagnosticEntry> _entries = [];
  // 默认关闭：只有用户在「诊断日志」页主动打开后才开始记录。
  bool _enabled = false;
  bool _restored = false;
  bool _disposed = false;

  /// 写盘串行队列。
  ///
  /// 日志常在同一毫秒内连续产生多条（一次同步会同时产生报文与解析结果），
  /// 而 Web 端存储是「读—改—写」，并发写会互相覆盖丢记录，因此必须排队。
  Future<void> _writeChain = Future<void>.value();

  /// 是否记录日志。默认关闭；关闭后不再写入新日志，已保存内容仍可查看/导出。
  bool get isEnabled => _enabled;

  /// 界面内存里保留的条数上限（磁盘上的历史由 [policy] 控制）。
  int get maxEntries => _maxEntries;

  /// 按时间正序（最早在前）。界面通常需要倒序展示。
  List<DiagnosticEntry> get entries => List.unmodifiable(_entries);
  List<DiagnosticEntry> get recentFirst => _entries.reversed.toList();
  bool get isEmpty => _entries.isEmpty;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _alerts?.removeListener(notifyListeners);
    if (identical(current, this)) current = null;
    if (identical(activeDiagnosticSink, this)) activeDiagnosticSink = null;
    super.dispose();
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    try {
      final prefs = await _storage.open();
      await prefs.setBool(_enabledStorageKey, value);
    } catch (_) {
      // 开关持久化失败不影响本次会话。
    }
  }

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final prefs = await _storage.open();
      // 没存过开关时保持关闭，日志不默认采集。
      _enabled = prefs.getBool(_enabledStorageKey) ?? false;
      // 启动时先按策略清理一次，避免上次遗留的段长期占用空间。
      await _store.prune(policy);
      final restored = await _loadRecentEntries();
      if (restored.isNotEmpty) {
        _entries
          ..clear()
          ..addAll(restored);
      }
      notifyListeners();
    } catch (_) {
      // 诊断日志缺席或损坏时忽略，不影响主流程。
    }
  }

  /// 存储占用概况，用于界面提示。
  Future<DiagnosticStorageInfo> storageInfo() async {
    try {
      final segments = await _store.listSegments();
      var bytes = 0;
      for (final segment in segments) {
        bytes += segment.size;
      }
      return DiagnosticStorageInfo(
        segmentCount: segments.length,
        bytes: bytes,
        oldestAt: segments.isEmpty ? null : segments.first.createdAt,
      );
    } catch (_) {
      return const DiagnosticStorageInfo(segmentCount: 0, bytes: 0);
    }
  }

  Future<List<DiagnosticEntry>> _loadRecentEntries() async {
    final segments = await _store.listSegments();
    final lines = <String>[];
    for (final segment in segments.reversed) {
      final content = await _store.readSegment(segment.id);
      lines.insertAll(0, _nonEmptyLines(content));
      if (lines.length >= _maxEntries) break;
    }
    final recent = lines.length > _maxEntries
        ? lines.sublist(lines.length - _maxEntries)
        : lines;
    return recent.map(_decodeEntry).whereType<DiagnosticEntry>().toList();
  }

  static List<String> _nonEmptyLines(String content) =>
      content.split('\n').where((line) => line.trim().isNotEmpty).toList();

  DiagnosticEntry? _decodeEntry(String line) {
    try {
      return DiagnosticEntry.fromJson(
        Map<String, dynamic>.from(jsonDecode(line) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  /// 日志开关关闭时，可选地把这一条打到控制台（见 [_mirrorToConsole]）。
  void _mirror({
    required String step,
    String detail = '',
    bool isError = false,
    DiagnosticHttpRecord? http,
  }) {
    if (!_mirrorToConsole) return;
    final tag = isError ? '[失败] ' : '';
    if (http != null) {
      debugPrint(
        '[diag] $tag$step${step.isEmpty ? '' : '  '}'
        '${http.method} ${http.url} → ${http.statusLine}'
        '${http.timingLabel}'
        '${http.error.isEmpty ? '' : '\n        原因: ${http.error}'}',
      );
      return;
    }
    debugPrint('[diag] $tag$step${detail.isEmpty ? '' : '  $detail'}');
  }

  /// 记录一条操作日志；[isResult] 表示这是解析结果（App 侧拿到的数据概览）。
  @override
  void add({
    required String step,
    required String detail,
    bool isError = false,
    bool isResult = false,
    bool isAction = false,
  }) {
    if (!_enabled) {
      _mirror(step: step, detail: detail, isError: isError);
      return;
    }
    _push(
      DiagnosticEntry(
        at: DateTime.now(),
        step: step,
        detail: detail,
        isError: isError,
        isResult: isResult,
        isAction: isAction,
      ),
    );
  }

  /// 记录一次用户操作，例如「打开 校园工具」「保存图片到相册」。
  ///
  /// 失败原因放在 [detail] 里，避免出现“点了没反应但日志里什么都没有”。
  void addAction(String action, {String detail = '', bool isError = false}) {
    add(step: action, detail: detail, isError: isError, isAction: true);
  }

  /// Clarity 的日志行形如 `[Clarity] I: Clarity activated! ...`。
  static final RegExp _clarityLine = RegExp(
    r'^\[Clarity\] ([A-Z]): (.*)$',
    dotAll: true,
  );

  /// 把控制台里的一行调试输出转投进诊断日志。
  ///
  /// Zone 的 print 钩子会收到**所有** print（包括 Flutter 框架自己的）：
  /// - `[Clarity]` 走 [addClarityLine]，保留既有级别语义；
  /// - 其他以 `[` 开头的行（应用自己的 `[image-cache]`、`[BLE]`、`[prefs]`、
  ///   `[ip]`、`[qr]` 等调试输出）记为 DEBUG，方便离线排查；
  /// - `[diag]` 是诊断日志自己的控制台镜像，忽略以免递归；
  /// - 其余框架噪声不掺进业务日志。
  void addConsoleLine(String line) {
    if (!_enabled) return;
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    if (_clarityLine.hasMatch(trimmed)) {
      addClarityLine(line);
      return;
    }
    if (trimmed.startsWith('[diag]')) return;
    if (!trimmed.startsWith('[')) return;
    _push(
      DiagnosticEntry(
        at: DateTime.now(),
        step: '控制台',
        detail: line,
        level: LogLevel.debug,
      ),
    );
  }

  /// 把 Clarity SDK 的一行输出转投进诊断日志。
  ///
  /// 只认 `[Clarity]` 前缀：Zone 的 print 钩子会收到**所有** print（包括
  /// Flutter 框架自己的），不筛就会往业务日志里掺无关内容。
  ///
  /// `V`（verbose）级直接丢弃——SDK 会逐帧打印「Ignoring RenderXxx」，
  /// 实测十几秒就能刷出上百条，把内存窗口（[maxEntries] 条）冲垮却毫无排障
  /// 价值。其余 `D` / `I` / `W` / `E` / `A` 照收：「Clarity activated!」是
  /// 一条 `I`，凭它就能判断初始化成功与否。
  void addClarityLine(String line) {
    if (!_enabled) return;
    final match = _clarityLine.firstMatch(line.trim());
    if (match == null) return;
    final flag = match.group(1)!;
    if (flag == 'V') return;
    final detail = match.group(2)!.trim();
    if (detail.isEmpty) return;
    _push(
      DiagnosticEntry(
        at: DateTime.now(),
        step: 'Clarity',
        detail: detail,
        isError: flag == 'E',
        level: switch (flag) {
          'E' => LogLevel.error,
          'W' => LogLevel.warn,
          'D' => LogLevel.debug,
          _ => LogLevel.info,
        },
      ),
    );
  }

  /// 记录一条结构化事件：级别由 [diagnosticEventLevels] 决定，WARN / ERROR 会
  /// 进入告警流。
  ///
  /// 返回 true 表示产生了**新**告警（界面据此决定是否提示用户）；同一问题在
  /// 窗口内重复出现只累加计数，不反复打扰。
  bool addEvent({
    required LogModule module,
    required String eventType,
    required String step,
    String detail = '',
    String? traceId,
  }) {
    if (!_enabled) {
      _mirror(
        step: step,
        detail: detail,
        isError: levelForEvent(eventType) == LogLevel.error,
      );
      return false;
    }
    final level = levelForEvent(eventType);
    _push(
      DiagnosticEntry(
        at: DateTime.now(),
        step: step,
        detail: detail,
        isError: level == LogLevel.error,
        level: level,
        module: module.name,
        eventType: eventType,
      ),
    );
    return _alerts?.record(
          module: module,
          eventType: eventType,
          message: detail.isEmpty ? step : '$step：$detail',
          traceId: traceId,
        ) ??
        false;
  }

  /// 当前活跃告警（WARN / ERROR），按最近发生时间倒序。
  List<DiagnosticAlert> get alerts => _alerts?.active ?? const [];

  bool get hasAlerts => alerts.isNotEmpty;

  /// 记录一次完整的 HTTP 交互，包含请求与响应原文。
  @override
  void addHttp({
    required String method,
    required String url,
    Map<String, String> requestHeaders = const {},
    String requestBody = '',
    Map<String, String> responseHeaders = const {},
    List<int> responseBytes = const [],
    int? statusCode,
    String? reasonPhrase,
    int? durationMs,
    int? connectMs,
    int? ttfbMs,
    int? downloadMs,
    int redirectCount = 0,
    String timingSource = 'http',
    String label = '',
    String? responseNote,
    String error = '',
  }) {
    if (!_enabled) {
      _mirror(
        step: label,
        isError: error.isNotEmpty || statusCode == null || statusCode >= 400,
        http: DiagnosticHttpRecord(
          method: method.toUpperCase(),
          url: url,
          statusCode: statusCode,
          reasonPhrase: reasonPhrase,
          durationMs: durationMs,
          connectMs: connectMs,
          ttfbMs: ttfbMs,
          downloadMs: downloadMs,
          error: error,
        ),
      );
      return;
    }
    final record = DiagnosticHttpRecord(
      method: method.toUpperCase(),
      // 原样记录：URL、请求头、请求体、响应头与正文都不改写，
      // 否则用户复现问题时对不上真实请求。
      url: url,
      requestHeaders: requestHeaders,
      requestBody: requestBody,
      responseHeaders: responseHeaders,
      // [responseNote] 非空时整体替换响应正文：个别接口的响应会夹带他人
      // 联系方式（如 PC 端咨询列表的 LXFS 字段），正文不能落盘，只记录
      // 一个说明。状态码 / 头部 / 计时照常保留，排查链路不受影响。
      response: responseNote != null
          ? ResponseBody(
              kind: 'text',
              byteLength: responseBytes.length,
              title: '',
              body: responseNote,
              bodyTruncated: false,
            )
          : readResponseBody(
              responseBytes,
              contentType:
                  responseHeaders['content-type'] ??
                  responseHeaders['Content-Type'],
            ),
      statusCode: statusCode,
      reasonPhrase: reasonPhrase,
      durationMs: durationMs,
      connectMs: connectMs,
      ttfbMs: ttfbMs,
      downloadMs: downloadMs,
      redirectCount: redirectCount,
      timingSource: timingSource,
      error: error,
    );
    _push(
      DiagnosticEntry(
        at: DateTime.now(),
        step: label,
        isError:
            error.isNotEmpty || statusCode == null || statusCode >= 400,
        http: record,
      ),
    );
  }

  Future<void> clear() async {
    _entries.clear();
    _alerts?.clear();
    _restored = true;
    notifyListeners();
    // 排在写队列末尾，避免清空时仍在进行的追加把内容又写回来。
    await _enqueueWrite(_store.clear);
  }

  /// 读取磁盘上保留的全部日志（旧 → 新），不做条数或体积裁剪。
  Future<List<DiagnosticEntry>> _storedEntries() async {
    final segments = await _store.listSegments();
    final entries = <DiagnosticEntry>[];
    for (final segment in segments) {
      final content = await _store.readSegment(segment.id);
      entries.addAll(
        _nonEmptyLines(content).map(_decodeEntry).whereType<DiagnosticEntry>(),
      );
    }
    return entries;
  }

  /// 生成可导出的文本报告：磁盘上保留的全部日志，磁盘为空时退回内存缓存。
  ///
  /// 内容按原样输出，包含完整响应正文；不做脱敏。
  Future<String> buildReport({String? appVersion}) async {
    // 两台设备对比同一问题时，报告得能自证"这是哪台"。
    final deviceModel = await DeviceModelService.model();
    final buffer = StringBuffer()
      ..writeln('== 梨课程诊断报告 ==')
      ..writeln(
        '版本：${appVersion?.trim().isNotEmpty == true ? appVersion!.trim() : '未知'}',
      )
      ..writeln('平台：${diagnosticPlatformLabel()}')
      ..writeln('设备：$deviceModel')
      ..writeln('导出时间：${formatDiagnosticTime(DateTime.now())}')
      ..writeln(
        '说明：[操作] 为用户操作，[HTTP] 为网络报文，[结果] 为 App 解析出的数据概览，[告警] 为需留意的问题，[失败] 为错误。',
      )
      ..writeln('      请求与响应均按原样记录，未做脱敏或改写；分享前请自行确认内容。')
      ..writeln('日志记录开关：${_enabled ? '已打开' : '已关闭（默认关闭）'}');

    // 告警汇总放在最前面：报告首先是用来回答"现在出了什么问题"的。
    final activeAlerts = alerts;
    buffer.writeln('');
    buffer.writeln('== 告警汇总（${activeAlerts.length}）==');
    if (activeAlerts.isEmpty) {
      buffer.writeln('无告警。');
    } else {
      for (final alert in activeAlerts) {
        buffer.writeln(
          '${alert.isError ? '[错误]' : '[告警]'} ${alert.module.name}/'
          '${alert.eventType}  ${alert.displayTitle}  ${alert.message}',
        );
      }
    }

    final stored = await _storedEntries();
    final entries = stored.isEmpty ? _entries : stored;
    buffer
      ..writeln(
        '记录条数：${entries.length}（日志上限 ${policy.maxSegments} 段 × '
        '${formatDiagnosticBytes(policy.segmentMaxBytes)} ≈ '
        '${formatDiagnosticBytes(policy.maxTotalBytes)}，保留 ${policy.maxAge.inDays} 天）',
      )
      ..writeln('----------------------------------------');
    if (entries.isEmpty) {
      buffer.writeln(
        _enabled
            ? '（暂无记录，请先复现一次问题再导出）'
            : '（日志记录默认关闭：请先在「诊断日志」页打开开关，再复现一次问题后导出）',
      );
      return buffer.toString();
    }
    for (final entry in entries) {
      buffer.writeln(entry.toReportLines().join('\n'));
      buffer.writeln();
    }
    return buffer.toString();
  }

  String buildEntryReport(DiagnosticEntry entry) {
    return [
      '== 梨课程诊断记录 ==',
      '平台：${diagnosticPlatformLabel()}',
      '时间：${entry.at.toIso8601String()}',
      '----------------------------------------',
      ...entry.toReportLines(),
    ].join('\n');
  }

  void _push(DiagnosticEntry entry) {
    _entries.add(entry);
    _trim();
    notifyListeners();
    final line = '${jsonEncode(entry.toJson())}\n';
    unawaited(_enqueueWrite(() => _store.append(line, policy)));
  }

  void _trim() {
    // 只按条数裁剪窗口；每条记录的响应体都保持完整原文。
    final overflow = _entries.length - _maxEntries;
    if (overflow > 0) {
      _entries.removeRange(0, overflow);
    }
  }

  /// 把写操作排到队列末尾，保证按顺序执行，失败也不影响后续。
  Future<void> _enqueueWrite(Future<void> Function() task) {
    Future<void> run() async {
      try {
        await task();
      } catch (_) {
        // 诊断日志写盘失败不影响主流程。
      }
    }

    final next = _writeChain.then((_) => run());
    _writeChain = next;
    return next;
  }
}

String diagnosticPlatformLabel() {
  if (kIsWeb) return 'Web';
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return 'Android';
    case TargetPlatform.iOS:
      return 'iOS';
    case TargetPlatform.windows:
      return 'Windows';
    case TargetPlatform.macOS:
      return 'macOS';
    case TargetPlatform.linux:
      return 'Linux';
    case TargetPlatform.fuchsia:
      return 'Fuchsia';
  }
}

/// 诊断日志在磁盘上的占用概况。
class DiagnosticStorageInfo {
  const DiagnosticStorageInfo({
    required this.segmentCount,
    required this.bytes,
    this.oldestAt,
  });

  /// 当前日志段（文件）数量。
  final int segmentCount;

  /// 占用字节数（Web 上按字符数近似）。
  final int bytes;

  /// 最早一段的创建时间。
  final DateTime? oldestAt;
}

String formatDiagnosticBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kiloBytes = bytes / 1024;
  if (kiloBytes < 1024) return '${kiloBytes.round()} KB';
  return '${(kiloBytes / 1024).toStringAsFixed(1)} MB';
}
