import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'diagnostic_store.dart';
import 'preferences_service.dart';

/// 界面内存窗口条数。磁盘上的历史由 [DiagnosticPolicy] 控制。
///
/// 这里不做任何条数之外的裁剪：响应体按学校返回的完整原文保存，
/// 便于用日志核对页面结构（例如下拉框、隐藏字段的取值）。
const _maxEntries = 200;

const _sensitiveHeaderNames = {
  'cookie',
  'set-cookie',
  'authorization',
  'proxy-authorization',
};

/// 表单里以凭据类字段名提交的值一律脱敏。
const _sensitiveFieldNames = {
  'password',
  'pwd',
  'passwd',
  'pass',
  'pl',
  'username',
  'user',
  'ul',
  'j_username',
  'ticket',
  'captcha',
  'validatecode',
  'yzm',
};

const _redacted = '******';

/// 一次 HTTP 交互的原始报文。
class DiagnosticHttpRecord {
  const DiagnosticHttpRecord({
    required this.method,
    required this.url,
    required this.requestHeaders,
    required this.requestBody,
    required this.responseHeaders,
    required this.responseBody,
    required this.responseByteLength,
    this.statusCode,
    this.reasonPhrase,
    this.requestBodyHidden = false,
    this.durationMs,
  });

  factory DiagnosticHttpRecord.fromJson(Map<String, dynamic> json) {
    Map<String, String> readMap(Object? raw) => {
      for (final entry in (raw as Map?)?.entries ?? const <MapEntry>[])
        entry.key.toString(): entry.value.toString(),
    };
    return DiagnosticHttpRecord(
      method: json['method']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      requestHeaders: readMap(json['requestHeaders']),
      requestBody: json['requestBody']?.toString() ?? '',
      responseHeaders: readMap(json['responseHeaders']),
      responseBody: json['responseBody']?.toString() ?? '',
      responseByteLength:
          (json['responseByteLength'] as num?)?.toInt() ?? 0,
      statusCode: (json['statusCode'] as num?)?.toInt(),
      reasonPhrase: json['reasonPhrase']?.toString(),
      requestBodyHidden: json['requestBodyHidden'] == true,
      durationMs: (json['durationMs'] as num?)?.toInt(),
    );
  }

  final String method;
  final String url;
  final Map<String, String> requestHeaders;
  final String requestBody;
  final Map<String, String> responseHeaders;

  /// 学校返回的完整响应体原文，不做任何截断。
  final String responseBody;
  final int responseByteLength;
  final int? statusCode;
  final String? reasonPhrase;
  final bool requestBodyHidden;
  final int? durationMs;

  Map<String, dynamic> toJson() => {
    'method': method,
    'url': url,
    'requestHeaders': requestHeaders,
    'requestBody': requestBody,
    'responseHeaders': responseHeaders,
    'responseBody': responseBody,
    'responseByteLength': responseByteLength,
    'statusCode': statusCode,
    'reasonPhrase': reasonPhrase,
    'requestBodyHidden': requestBodyHidden,
    'durationMs': durationMs,
  };

  String get statusLine {
    final code = statusCode;
    if (code == null) return '无响应';
    final reason = reasonPhrase?.trim() ?? '';
    return reason.isEmpty ? '$code' : '$code $reason';
  }

  String get sizeLabel {
    if (responseByteLength <= 0) return '';
    final kiloBytes = responseByteLength / 1024;
    return ' · ${kiloBytes < 10 ? kiloBytes.toStringAsFixed(1) : kiloBytes.round()}KB';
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
      http: rawHttp is Map
          ? DiagnosticHttpRecord.fromJson(
              Map<String, dynamic>.from(rawHttp),
            )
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

  bool get isNetwork => http != null;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'step': step,
    'detail': detail,
    'error': isError,
    'result': isResult,
    'action': isAction,
    if (http != null) 'http': http!.toJson(),
  };

  /// 展示用标签：`[失败] ` / `[操作] ` / `[结果] ` / 空。
  String get tag {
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
      return [
        '$prefix$body'.replaceAll('\n', '\n    '),
      ];
    }

    final lines = <String>[
      '${formatDiagnosticTime(at)}  [HTTP]${step.isEmpty ? '' : '  $step'}',
      '  ${record.method} ${record.url}',
      '  → ${record.statusLine}${record.sizeLabel}'
          '${record.durationMs == null ? '' : ' · ${record.durationMs}ms'}',
    ];
    if (record.requestHeaders.isNotEmpty) {
      lines.add('  请求头: ${_headerLine(record.requestHeaders)}');
    }
    if (record.requestBodyHidden) {
      lines.add('  请求体: [包含账号或密码，已隐藏]');
    } else if (record.requestBody.isNotEmpty) {
      lines.add('  请求体: ${record.requestBody}');
    }
    if (record.responseHeaders.isNotEmpty) {
      lines.add('  响应头: ${_headerLine(record.responseHeaders)}');
    }
    if (record.responseBody.isEmpty) {
      lines.add('  响应体: [空]');
    } else {
      lines
        ..add('  响应体:')
        ..addAll(
          record.responseBody
              .split('\n')
              .map((line) => '    $line'),
        );
    }
    return lines;
  }
}

String _headerLine(Map<String, String> headers) {
  return headers.entries.map((entry) => '${entry.key}=${entry.value}').join(' · ');
}

String formatDiagnosticTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

/// 诊断日志。分片落盘、自动清理，用户可以在「关于 → 诊断日志」查看、导出或关闭。
class DiagnosticLog extends ChangeNotifier {
  DiagnosticLog(
    this._storage,
    this._store, {
    this.policy = const DiagnosticPolicy(),
  });

  static const _enabledStorageKey = 'diagnostic_enabled';

  final PreferencesService _storage;
  final DiagnosticStore _store;

  /// 分割与保留策略：单段大小、段数上限、保留时长。
  final DiagnosticPolicy policy;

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

  static List<String> _nonEmptyLines(String content) => content
      .split('\n')
      .where((line) => line.trim().isNotEmpty)
      .toList();

  DiagnosticEntry? _decodeEntry(String line) {
    try {
      return DiagnosticEntry.fromJson(
        Map<String, dynamic>.from(jsonDecode(line) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  /// 记录一条操作日志；[isResult] 表示这是解析结果（App 侧拿到的数据概览）。
  void add({
    required String step,
    required String detail,
    bool isError = false,
    bool isResult = false,
    bool isAction = false,
  }) {
    if (!_enabled) return;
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

  /// 记录一次完整的 HTTP 交互，包含请求与响应原文。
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
    String label = '',
  }) {
    if (!_enabled) return;
    final record = DiagnosticHttpRecord(
      method: method.toUpperCase(),
      url: url,
      requestHeaders: _maskHeaders(requestHeaders),
      requestBody: _maskRequestBody(url, requestBody),
      requestBodyHidden: _needsHiddenRequestBody(url) && requestBody.isNotEmpty,
      responseHeaders: _maskHeaders(responseHeaders),
      // 完整保存学校返回的原文，便于直接用日志核对页面结构与字段取值。
      responseBody: _decodeBody(responseBytes),
      responseByteLength: responseBytes.length,
      statusCode: statusCode,
      reasonPhrase: reasonPhrase,
      durationMs: durationMs,
    );
    _push(
      DiagnosticEntry(
        at: DateTime.now(),
        step: label,
        isError: statusCode == null || statusCode >= 400,
        http: record,
      ),
    );
  }

  Future<void> clear() async {
    _entries.clear();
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
  /// 响应体按学校返回的完整原文写入，不做截断。
  Future<String> buildReport({String? appVersion}) async {
    final buffer = StringBuffer()
      ..writeln('== 梨课程诊断报告 ==')
      ..writeln('版本：${appVersion?.trim().isNotEmpty == true ? appVersion!.trim() : '未知'}')
      ..writeln('平台：${diagnosticPlatformLabel()}')
      ..writeln('导出时间：${formatDiagnosticTime(DateTime.now())}')
      ..writeln('说明：[操作] 为用户操作，[HTTP] 为网络报文，[结果] 为 App 解析出的数据概览，[失败] 为错误。')
      ..writeln('      请求体中的账号/密码等凭据已隐藏；响应体为学校返回的完整原文，未做截断。')
      ..writeln('日志记录开关：${_enabled ? '已打开' : '已关闭（默认关闭）'}');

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

  String _decodeBody(List<int> bytes) {
    if (bytes.isEmpty) return '';
    return utf8.decode(bytes, allowMalformed: true);
  }

  Map<String, String> _maskHeaders(Map<String, String> headers) {
    return {
      for (final entry in headers.entries)
        entry.key: _sensitiveHeaderNames.contains(entry.key.toLowerCase())
            ? _redacted
            : entry.value,
    };
  }

  bool _needsHiddenRequestBody(String url) {
    final lower = url.toLowerCase();
    return lower.contains('login') ||
        lower.contains('authserver') ||
        lower.contains('logintoxk');
  }

  String _maskRequestBody(String url, String body) {
    if (body.isEmpty) return '';
    if (_needsHiddenRequestBody(url)) return '';
    return body
        .split('&')
        .map((segment) {
          final separator = segment.indexOf('=');
          if (separator <= 0) return segment;
          final name = segment.substring(0, separator).toLowerCase();
          if (!_sensitiveFieldNames.contains(name)) return segment;
          return '${segment.substring(0, separator)}=$_redacted';
        })
        .join('&');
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
