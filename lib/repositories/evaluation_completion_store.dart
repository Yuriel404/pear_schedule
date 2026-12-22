import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../services/preferences_service.dart';

/// 记住由教务确认已提交的评教课程。
///
/// 评教完成后，教务成绩列可能仍返回“成绩请评教”占位。成绩页据此把这类课程
/// 显示为“已评教，成绩待公布”，不再继续引导去评教；真实成绩回来后清掉记录。
class EvaluationCompletionStore extends ChangeNotifier {
  EvaluationCompletionStore(this._storage);

  final PreferencesService _storage;

  static const String storageKey = 'evaluated_courses_v1';

  final Map<String, Set<String>> _byAccount = {};
  bool _loaded = false;
  Future<void>? _loading;

  /// 课程身份：有课程编号用编号，缺失时退回课程名。
  static String courseKeyFor({
    required String courseCode,
    required String courseName,
  }) {
    final code = courseCode.trim();
    if (code.isNotEmpty) return 'code:$code';
    return 'name:${courseName.trim()}';
  }

  bool isCompleted(String accountKey, String courseKey) {
    if (accountKey.trim().isEmpty || courseKey.trim().isEmpty) return false;
    return _byAccount[accountKey]?.contains(courseKey) ?? false;
  }

  Set<String> completedKeys(String accountKey) =>
      Set.unmodifiable(_byAccount[accountKey] ?? const <String>{});

  Future<void> restore() {
    if (_loaded) return Future.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await _storage.open();
      final raw = prefs.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final key = entry.key.toString();
            final value = entry.value;
            if (value is List) {
              final keys = <String>{
                for (final item in value)
                  if (item.toString().trim().isNotEmpty) item.toString(),
              };
              if (keys.isNotEmpty) _byAccount[key] = keys;
            }
          }
        }
      }
    } catch (error) {
      debugPrint('[evaluation-completion] 读取失败：$error');
    } finally {
      _loaded = true;
      _loading = null;
      notifyListeners();
    }
  }

  /// 按一次完整的评教列表刷新同步课程状态。
  ///
  /// [pending] 里出现的课程说明还有未提交的评教，立即清掉“已评教”记录；
  /// [submitted] 里且不在 [pending] 的课程标记为已完成。列表里已经消失的课程
  /// 不在这里处理，保留之前的确认结果。
  Future<void> syncFromTasks(
    String accountKey, {
    required Set<String> submitted,
    required Set<String> pending,
  }) async {
    if (accountKey.trim().isEmpty) return;
    await restore();
    final completed = _byAccount.putIfAbsent(accountKey, () => <String>{});
    var changed = false;
    for (final key in pending) {
      if (completed.remove(key)) changed = true;
    }
    for (final key in submitted) {
      if (!pending.contains(key) && completed.add(key)) changed = true;
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> markCompleted(
    String accountKey,
    Iterable<String> courseKeys,
  ) async {
    if (accountKey.trim().isEmpty) return;
    await restore();
    final completed = _byAccount.putIfAbsent(accountKey, () => <String>{});
    var changed = false;
    for (final key in courseKeys) {
      final normalized = key.trim();
      if (normalized.isEmpty) continue;
      if (completed.add(normalized)) changed = true;
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> clearCompleted(
    String accountKey,
    Iterable<String> courseKeys,
  ) async {
    if (accountKey.trim().isEmpty) return;
    await restore();
    final completed = _byAccount[accountKey];
    if (completed == null) return;
    var changed = false;
    for (final key in courseKeys) {
      if (completed.remove(key.trim())) changed = true;
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await _storage.open();
      await prefs.setString(
        storageKey,
        jsonEncode({
          for (final entry in _byAccount.entries)
            if (entry.value.isNotEmpty)
              entry.key: (entry.value.toList()..sort()),
        }),
      );
    } catch (error) {
      debugPrint('[evaluation-completion] 写入失败：$error');
    }
  }
}
