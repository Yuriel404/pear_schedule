/// 日志级别。
///
/// `WARN` 与 `ERROR` 都必须进入告警流：前者表示"最终也许成功，但过程不正常"，
/// 后者表示"这次真的失败了"。两者都不允许静默。
/// 命名刻意避开 `DiagnosticLevel`：Flutter 的 foundation 已占用该名字
/// （见 `package:flutter/src/foundation/diagnostics.dart`）。
enum LogLevel { debug, info, warn, error }

extension LogLevelLabel on LogLevel {
  String get label => switch (this) {
    LogLevel.debug => 'DEBUG',
    LogLevel.info => 'INFO',
    LogLevel.warn => 'WARN',
    LogLevel.error => 'ERROR',
  };

  /// 是否需要进入告警流。
  bool get needsAlert => this == LogLevel.warn || this == LogLevel.error;
}

/// 日志模块标签，用于过滤与告警去重。
enum LogModule { ui, http, parse, sync, db }

/// 事件类型 → 级别。
///
/// 强制 WARN / ERROR 的规则集中登记在这里，避免各个调用点随手决定级别——
/// "重试后成功""缓存回退""解析不完整"这类**最终成功但过程异常**的情况，
/// 一旦交给调用方判断，就很容易被写成 INFO 而静默掉。
const Map<String, LogLevel> diagnosticEventLevels = {
  // 解析透明度
  'empty_result': LogLevel.info,
  'parse_incomplete': LogLevel.warn,
  'parse_failed': LogLevel.error,
  // 网络与重试
  'network_failed': LogLevel.error,
  'sync_failed': LogLevel.error,
  'retry_succeeded': LogLevel.warn,
  'timeout_succeeded': LogLevel.warn,
  'redirect_loop': LogLevel.warn,
  // 缓存与会话
  'cache_fallback': LogLevel.warn,
  'session_reuse_anomaly': LogLevel.warn,
  'session_expired': LogLevel.warn,
  // 存储与安全
  'db_write_failed': LogLevel.error,
  'log_write_failed': LogLevel.warn,
  'redact_failed': LogLevel.error,
  // 决策与操作
  'decision': LogLevel.info,
  'user_action': LogLevel.info,
  'sync_result': LogLevel.info,
};

/// 事件类型的中文说明，用于告警条与报告标题。
const Map<String, String> diagnosticEventTitles = {
  'empty_result': '接口返回空结果',
  'parse_incomplete': '解析不完整',
  'parse_failed': '解析失败',
  'network_failed': '网络失败',
  'sync_failed': '同步失败',
  'retry_succeeded': '重试后成功',
  'timeout_succeeded': '超时后成功',
  'redirect_loop': '重定向异常',
  'cache_fallback': '退回缓存',
  'session_reuse_anomaly': '会话复用异常',
  'session_expired': '会话失效',
  'db_write_failed': '写入失败',
  'log_write_failed': '日志写入降级',
  'redact_failed': '脱敏失败',
  'decision': '决策',
  'user_action': '用户操作',
  'sync_result': '同步结果',
};

/// 取事件应使用的级别；未登记的事件按 INFO 处理。
LogLevel levelForEvent(String eventType) =>
    diagnosticEventLevels[eventType] ?? LogLevel.info;

String titleForEvent(String eventType) =>
    diagnosticEventTitles[eventType] ?? eventType;

/// 是否是「网络类」失败（连不上、超时、握手失败），用于把 ERROR 分成
/// `network_failed` 与 `sync_failed` 两类。
///
/// 注意：错误向上传递时会被 `replaceFirst('Exception: ', '')` 截断一次，
/// `SocketException: SocketFailed host lookup` 会变成 `SocketFailed host lookup`，
/// 所以除异常类名外，还必须识别截断后的文本，否则真机上的断网会被误判成
/// 「同步失败」而不是「网络失败」。
bool looksLikeNetworkFailure(String message) {
  const markers = [
    'SocketException',
    'SocketFailed',
    'Failed host lookup',
    'TimeoutException',
    'HandshakeException',
    'ClientException',
    'XMLHttpRequest',
    'Connection',
    '网络',
    '超时',
  ];
  return markers.any(message.contains);
}

/// 告警去重键。
///
/// 有 `trace_id` 时按「一次操作 + 事件类型」去重（同一次操作内的同一问题只提醒
/// 一次）；没有 `trace_id` 时退化为「模块 + 事件类型」的滑动窗口聚合。
String diagnosticAlertKey({
  required LogModule module,
  required String eventType,
  String? traceId,
}) {
  final scope = (traceId == null || traceId.isEmpty) ? module.name : traceId;
  return '$scope.$eventType';
}
