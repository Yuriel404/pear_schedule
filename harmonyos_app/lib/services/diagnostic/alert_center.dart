import 'package:flutter/foundation.dart';

import 'diagnostic_level.dart';

/// 一条聚合后的告警：同一个去重键在窗口内只保留一条，重复次数累加。
class DiagnosticAlert {
  DiagnosticAlert({
    required this.key,
    required this.level,
    required this.module,
    required this.eventType,
    required this.title,
    required this.message,
    required this.at,
  });

  final String key;
  final LogLevel level;
  final LogModule module;
  final String eventType;
  final String title;

  /// 最近一次的消息（同键重复时覆盖为最新的一条）。
  String message;

  /// 最近一次发生时间。
  DateTime at;

  /// 窗口内累计次数。
  int count = 1;

  bool get isError => level == LogLevel.error;

  /// 界面展示用文案，例如「解析不完整 ×3」。
  String get displayTitle => count > 1 ? '$title ×$count' : title;
}

/// 告警中心。
///
/// 只做三件事：判定级别、按去重键合并、在滑动窗口内聚合计数。
/// 界面横幅与导出包都从这里取"当前有什么问题"。
class DiagnosticAlertCenter extends ChangeNotifier {
  DiagnosticAlertCenter({
    this.window = const Duration(minutes: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// 同一去重键在多长时间内算"同一个尚未解决的问题"。
  final Duration window;

  /// 可注入的时钟：滑动窗口的判定必须与事件时间同源，否则无法测试。
  final DateTime Function() _clock;

  final Map<String, DiagnosticAlert> _active = {};

  /// 当前活跃告警，按最近发生时间倒序。
  List<DiagnosticAlert> get active {
    _dropExpired();
    final alerts = _active.values.toList()
      ..sort((left, right) => right.at.compareTo(left.at));
    return List.unmodifiable(alerts);
  }

  bool get hasAlert => active.isNotEmpty;

  /// 记录一条事件；只有 WARN / ERROR 才会进入告警流。
  ///
  /// 返回 true 表示这是一条**新**告警（界面据此决定是否打扰用户）；同一问题在
  /// 窗口内重复出现只会累加 [DiagnosticAlert.count]，不会反复提醒。
  bool record({
    required LogModule module,
    required String eventType,
    required String message,
    String? traceId,
    DateTime? at,
  }) {
    final level = levelForEvent(eventType);
    if (!level.needsAlert) return false;

    final moment = at ?? _clock();
    final key = diagnosticAlertKey(
      module: module,
      eventType: eventType,
      traceId: traceId,
    );

    final existing = _active[key];
    if (existing != null && moment.difference(existing.at) <= window) {
      existing
        ..count += 1
        ..message = message
        ..at = moment;
      notifyListeners();
      return false;
    }

    _active[key] = DiagnosticAlert(
      key: key,
      level: level,
      module: module,
      eventType: eventType,
      title: titleForEvent(eventType),
      message: message,
      at: moment,
    );
    _dropExpired(now: moment);
    notifyListeners();
    return true;
  }

  /// 标记某个问题已解决（例如该模块本次完全正常），避免旧告警长期挂在界面上。
  void resolve(String key) {
    if (_active.remove(key) != null) notifyListeners();
  }

  /// 清空全部告警。
  void clear() {
    if (_active.isEmpty) return;
    _active.clear();
    notifyListeners();
  }

  void _dropExpired({DateTime? now}) {
    if (_active.isEmpty) return;
    final moment = now ?? _clock();
    _active.removeWhere((_, alert) => moment.difference(alert.at) > window);
  }
}
