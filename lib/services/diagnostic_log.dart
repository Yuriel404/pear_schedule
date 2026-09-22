import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'preferences_service.dart';

/// 一条诊断记录：谁、什么时候、做了什么、结果如何。
///
/// 只记录操作步骤和页面结构摘要，不记录密码、成绩、课表正文等用户数据。
class DiagnosticEntry {
  const DiagnosticEntry({
    required this.at,
    required this.step,
    required this.detail,
    this.isError = false,
  });

  factory DiagnosticEntry.fromJson(Map<String, dynamic> json) {
    return DiagnosticEntry(
      at: DateTime.tryParse(json['at']?.toString() ?? '') ?? DateTime.now(),
      step: json['step']?.toString() ?? '',
      detail: json['detail']?.toString() ?? '',
      isError: json['error'] == true,
    );
  }

  final DateTime at;
  final String step;
  final String detail;
  final bool isError;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'step': step,
    'detail': detail,
    'error': isError,
  };

  String toLine() {
    final buffer = StringBuffer()
      ..write(formatDiagnosticTime(at))
      ..write('  ');
    if (isError) {
      buffer.write('[错误] ');
    }
    buffer.write(step);
    if (detail.isNotEmpty) {
      buffer
        ..write('  ')
        // 多行明细（如“原因 + 页面结构”）换行后缩进，保证一条记录仍可整体阅读。
        ..write(detail.replaceAll('\n', '\n    '));
    }
    return buffer.toString();
  }
}

String formatDiagnosticTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

/// 环形诊断日志。用户可以在「设置 → 诊断与反馈」里一键复制后反馈问题。
class DiagnosticLog extends ChangeNotifier {
  DiagnosticLog(this._storage);

  static const _storageKey = 'diagnostic_entries';
  static const _maxEntries = 60;

  final PreferencesService _storage;
  final List<DiagnosticEntry> _entries = [];
  bool _restored = false;
  bool _disposed = false;

  List<DiagnosticEntry> get entries => List.unmodifiable(_entries);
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

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    // 启动阶段已有记录时不再覆盖，避免丢掉本次会话更早的内容。
    if (_entries.isNotEmpty) return;
    try {
      final prefs = await _storage.open();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as List<dynamic>;
      _entries.addAll(
        decoded
            .map(
              (item) =>
                  DiagnosticEntry.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .where((entry) => entry.step.isNotEmpty),
      );
      _trim();
      notifyListeners();
    } catch (_) {
      // 诊断日志损坏时忽略，不影响主流程。
    }
  }

  void add({required String step, required String detail, bool isError = false}) {
    _entries.add(
      DiagnosticEntry(
        at: DateTime.now(),
        step: step,
        detail: detail,
        isError: isError,
      ),
    );
    _trim();
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> clear() async {
    _entries.clear();
    _restored = true;
    notifyListeners();
    await _persist();
  }

  /// 生成可直接粘贴给作者的文本报告。
  String buildReport({String? appVersion}) {
    final buffer = StringBuffer()
      ..writeln('== 梨课程诊断报告 ==')
      ..writeln('版本：${appVersion?.trim().isNotEmpty == true ? appVersion!.trim() : '未知'}')
      ..writeln('平台：${diagnosticPlatformLabel()}')
      ..writeln('导出时间：${formatDiagnosticTime(DateTime.now())}')
      ..writeln('记录条数：${_entries.length}')
      ..writeln('----------------');
    if (_entries.isEmpty) {
      buffer.writeln('（暂无记录，请先复现一次问题再复制）');
    } else {
      for (final entry in _entries) {
        buffer.writeln(entry.toLine());
      }
    }
    return buffer.toString();
  }

  void _trim() {
    final overflow = _entries.length - _maxEntries;
    if (overflow > 0) {
      _entries.removeRange(0, overflow);
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await _storage.open();
      await prefs.setString(
        _storageKey,
        jsonEncode(_entries.map((entry) => entry.toJson()).toList()),
      );
    } catch (_) {
      // 诊断日志写盘失败不影响主流程。
    }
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
