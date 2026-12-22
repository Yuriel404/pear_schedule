import 'dart:convert';

import '../services/account_scoped_storage.dart';
import '../services/demo_session.dart';
import '../services/preferences_service.dart';
import 'repository.dart';

/// 「成绩学分」页的模拟成绩层。
///
/// 这是**独立于教务真实成绩的测试数据**，用于回答「如果这门课考了 X 分会怎样」。
/// 它绝不写回 `score_entries`，清除后界面立刻回到教务原始成绩。
///
/// 两层状态：
/// - [_saved]：点过「保存」的模拟成绩，落盘，重启后仍在；
/// - [_pending]：本次编辑，默认只存在内存里，重启即丢失。点保存才并入 [_saved]。
///
/// pending 的值是 `String?`：非空表示覆盖，`null` 表示「撤销这一门的模拟」的墓碑，
/// 这样即使某门课之前保存过模拟值，用户也能在本次运行里把它改回真实成绩。
abstract class ScoreSimulationRepository extends Repository {
  /// 存储键前缀；实际键按学号分档（见 [accountScopedStorageKey]）。
  static const storageKey = 'score_simulations';

  /// 该课程身份当前生效的模拟分数；没有模拟（或本次已撤销）返回 null。
  String? scoreFor(String key);

  /// 本次运行是否有尚未保存的编辑。
  bool get hasPending;

  /// 是否存在任何生效中的模拟（含未保存的）。
  bool get hasAnySimulation;

  /// 是否把模拟层套用到展示与统计上。
  ///
  /// 纯内存开关，默认 true，**不落盘**：重启后总是回到 showSimulations=true，
  /// 方便临时切回教务原始成绩对比，又不会动到 [_saved] / [_pending] 两份存档。
  bool get simulationVisible;
  set simulationVisible(bool value);

  /// 该键是否有本次运行、尚未保存的编辑。
  bool isPending(String key);

  /// 记一笔本次编辑（只进内存）。
  void setScore(String key, String value);

  /// 撤销该键的模拟；若之前保存过，需点保存才真正写回磁盘。
  void removeScore(String key);

  /// 把本次编辑并入已保存层并落盘。
  Future<void> save();

  /// 清空全部模拟（含已保存的），并落盘。
  Future<void> clearAll();

  /// 把旧版本留下的模拟键并入规范键，并清理旧键。
  ///
  /// [aliasKeysByCanonical] 的 value 按优先级排列。规范键已有值时保留规范键；
  /// 本次运行里规范键有未保存编辑（含撤销墓碑）时跳过，等保存流程处理。
  Future<void> migrateLegacyKeys(
    Map<String, List<String>> aliasKeysByCanonical,
  );

  /// 启动时读取已保存层。
  Future<void> restore();
}

class LocalScoreSimulationRepository extends ScoreSimulationRepository {
  LocalScoreSimulationRepository(
    this._storage, {
    DemoSession? demoSession,
    String? Function()? accountKeyProvider,
  }) : _demoSession = demoSession,
       _accountKeyProvider = accountKeyProvider;

  final PreferencesService _storage;
  final DemoSession? _demoSession;

  /// 当前学号；按它分档存取，换号后不读取上一个账号的模拟成绩。
  final String? Function()? _accountKeyProvider;

  String get _storageKey {
    final provider = _accountKeyProvider;
    if (provider == null) return ScoreSimulationRepository.storageKey;
    return accountScopedStorageKey(
      ScoreSimulationRepository.storageKey,
      provider(),
    );
  }

  final Map<String, String> _saved = <String, String>{};
  final Map<String, String?> _pending = <String, String?>{};

  bool _simulationVisible = true;

  @override
  bool get simulationVisible => _simulationVisible;

  @override
  set simulationVisible(bool value) {
    if (_simulationVisible == value) return;
    _simulationVisible = value;
    notifyListeners();
  }

  @override
  String? scoreFor(String key) {
    if (_pending.containsKey(key)) return _pending[key];
    return _saved[key];
  }

  /// 展示层是否套用模拟由 ViewModel 依据 [simulationVisible] 决定；
  /// 这里始终返回存档的真实状态，保证保存 / 清除 / 统计不受开关影响。

  @override
  bool get hasPending => _pending.isNotEmpty;

  @override
  bool get hasAnySimulation {
    if (_pending.values.any((value) => value != null)) return true;
    for (final key in _saved.keys) {
      // 只有「明确撤销」才跳过；未在 pending 里出现的键仍然生效。
      if (_pending.containsKey(key) && _pending[key] == null) continue;
      return true;
    }
    return false;
  }

  @override
  bool isPending(String key) => _pending.containsKey(key);

  @override
  void setScore(String key, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      removeScore(key);
      return;
    }
    _pending[key] = trimmed;
    notifyListeners();
  }

  @override
  void removeScore(String key) {
    if (!_saved.containsKey(key) && !_pending.containsKey(key)) return;
    _pending[key] = null;
    notifyListeners();
  }

  @override
  Future<void> save() async {
    if (_pending.isEmpty) return;
    for (final entry in _pending.entries) {
      if (entry.value == null) {
        _saved.remove(entry.key);
      } else {
        _saved[entry.key] = entry.value!;
      }
    }
    _pending.clear();
    await _persist();
    notifyListeners();
  }

  @override
  Future<void> clearAll() async {
    if (_saved.isEmpty && _pending.isEmpty) return;
    _saved.clear();
    _pending.clear();
    await _persist();
    notifyListeners();
  }

  @override
  Future<void> migrateLegacyKeys(
    Map<String, List<String>> aliasKeysByCanonical,
  ) async {
    if (aliasKeysByCanonical.isEmpty || _saved.isEmpty) return;
    final next = Map<String, String>.of(_saved);
    var changed = false;
    for (final group in aliasKeysByCanonical.entries) {
      final canonical = group.key;
      if (canonical.isEmpty || _pending.containsKey(canonical)) continue;
      final aliases = group.value
          .where(
            (alias) =>
                alias.isNotEmpty &&
                alias != canonical &&
                !_pending.containsKey(alias) &&
                _saved.containsKey(alias),
          )
          .toList(growable: false);
      if (aliases.isEmpty) continue;
      if (!next.containsKey(canonical)) {
        for (final alias in aliases) {
          final value = next[alias];
          if (value == null) continue;
          next[canonical] = value;
          break;
        }
      }
      for (final alias in aliases) {
        if (next.remove(alias) != null) changed = true;
      }
    }
    if (!changed) return;
    await _persistSaved(next);
    _saved
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  @override
  Future<void> restore() async {
    _pending.clear();
    _saved
      ..clear()
      ..addAll(_decode(_storage.getString(_storageKey)));
    notifyListeners();
  }

  Future<void> _persist() => _persistSaved(_saved);

  Future<void> _persistSaved(Map<String, String> saved) async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    final key = _storageKey;
    if (saved.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(saved));
    }
  }

  Map<String, String> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const <String, String>{};
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return {
        for (final entry in map.entries)
          if (entry.value != null && entry.value.toString().trim().isNotEmpty)
            entry.key: entry.value.toString().trim(),
      };
    } catch (_) {
      return const <String, String>{};
    }
  }
}
