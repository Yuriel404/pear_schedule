import 'dart:convert';

import 'preferences_service.dart';

/// 保存下来的登录会话：Cookie 列表 + 写入时间。
class PersistedSession {
  const PersistedSession({required this.cookies, required this.savedAt});

  final List<Map<String, dynamic>> cookies;
  final DateTime savedAt;

  /// 是否还在可复用窗口内。
  bool isFresh(Duration maxAge) {
    final age = DateTime.now().difference(savedAt);
    return !age.isNegative && age <= maxAge;
  }
}

/// 会话 Cookie 的本地存取。
///
/// 只保存学校域下的 Cookie（不含账号密码）；Web 端 Cookie 由浏览器维护，
/// 那边导出为空，因此永远不会落盘。
abstract class SessionPersistence {
  Future<PersistedSession?> read();
  Future<void> write(List<Map<String, dynamic>> cookies);
  Future<void> clear();
}

/// 与账号密码存在同一处（[PreferencesService]），不引入新的存储位置。
class PreferencesSessionPersistence implements SessionPersistence {
  PreferencesSessionPersistence(this._storage);

  static const _key = 'njust_session_cookies';

  final PreferencesService _storage;

  @override
  Future<PersistedSession?> read() async {
    try {
      final prefs = await _storage.open();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final savedAt = (data['savedAt'] as num?)?.toInt() ?? 0;
      final cookies = (data['cookies'] as List?)
          ?.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (savedAt <= 0 || cookies == null || cookies.isEmpty) return null;
      return PersistedSession(
        cookies: cookies,
        savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt),
      );
    } catch (_) {
      // 内容损坏时按“没有保存过”处理。
      return null;
    }
  }

  @override
  Future<void> write(List<Map<String, dynamic>> cookies) async {
    if (cookies.isEmpty) return;
    try {
      final prefs = await _storage.open();
      await prefs.setString(
        _key,
        jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'cookies': cookies,
        }),
      );
    } catch (_) {
      // 保存失败只影响下次免登录，不影响本次会话。
    }
  }

  @override
  Future<void> clear() async {
    try {
      final prefs = await _storage.open();
      await prefs.remove(_key);
    } catch (_) {
      // 忽略清理失败。
    }
  }
}
