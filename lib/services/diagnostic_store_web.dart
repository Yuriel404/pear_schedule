import 'dart:convert';

import 'diagnostic_store_types.dart';
import 'preferences_service.dart';

/// Web 没有文件系统，用 localStorage（SharedPreferences）按段保存。
///
/// 每段一个键，另用一个索引键记录段 id 顺序，从而支持列举与按段清理。
DiagnosticStore createDiagnosticStore(PreferencesService preferences) =>
    PreferencesDiagnosticStore(preferences);

class PreferencesDiagnosticStore extends DiagnosticStore {
  PreferencesDiagnosticStore(this._storage);

  static const _segmentKeyPrefix = 'diagnostic_segment_';
  static const _indexKey = 'diagnostic_segment_ids';

  final PreferencesService _storage;

  String _keyFor(String id) => '$_segmentKeyPrefix$id';

  Future<List<String>> _ids() async {
    final prefs = await _storage.open();
    final raw = prefs.getString(_indexKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((item) => item.toString())
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveIds(List<String> ids) async {
    final prefs = await _storage.open();
    await prefs.setString(_indexKey, jsonEncode(ids));
  }

  @override
  Future<List<DiagnosticSegment>> listSegments() async {
    final prefs = await _storage.open();
    final segments = <DiagnosticSegment>[];
    for (final id in await _ids()) {
      final content = prefs.getString(_keyFor(id)) ?? '';
      segments.add(DiagnosticSegment.fromId(id, content.length));
    }
    segments.sort((left, right) => left.createdAt.compareTo(right.createdAt));
    return segments;
  }

  @override
  Future<String> readSegment(String id) async {
    final prefs = await _storage.open();
    return prefs.getString(_keyFor(id)) ?? '';
  }

  @override
  Future<void> appendSegment(String id, String chunk) async {
    final prefs = await _storage.open();
    final current = prefs.getString(_keyFor(id)) ?? '';
    await prefs.setString(_keyFor(id), '$current$chunk');
    final ids = await _ids();
    if (!ids.contains(id)) {
      await _saveIds([...ids, id]);
    }
  }

  @override
  Future<void> deleteSegment(String id) async {
    final prefs = await _storage.open();
    await prefs.remove(_keyFor(id));
    final ids = await _ids();
    if (ids.contains(id)) {
      await _saveIds(ids.where((item) => item != id).toList());
    }
  }
}
