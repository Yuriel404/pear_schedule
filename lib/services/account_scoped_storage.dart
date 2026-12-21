import 'package:shared_preferences/shared_preferences.dart';

/// 把本地存档键按学号分区：`<base>::<学号>`；未登录（没有学号）落到 `guest`。
///
/// 与课表仓库的自定义课程 / 备注分档同一口径（`<base>::<学号>`），
/// 这样切换账号时用户自己产生的数据不会在账号之间互相读到。
String accountScopedStorageKey(String base, String? studentId) {
  final normalized = (studentId ?? '').trim();
  return '$base::${normalized.isEmpty ? 'guest' : normalized}';
}

/// 协作数据（同学快照、房间会话与缓存）的旧版全局键。
///
/// 旧版本不区分学号：这些数据只有一份。升级后第一次确定账号时把它们一次性
/// 归到该学号并删除全局键，避免以后切到别的学号时又读到上一号的数据。
const List<String> legacyCollaborationStorageKeys = [
  'peer_schedule_snapshots',
  'share_room_session',
  'share_room_cache',
];

/// 旧版以字符串落盘的键（房间会话、房间缓存）。
const List<String> _legacyStringKeys = [
  'share_room_session',
  'share_room_cache',
];

/// 旧版以字符串列表落盘的键（同学课表快照）。
const List<String> _legacyStringListKeys = ['peer_schedule_snapshots'];

/// 把旧版协作存档迁移到 [studentId] 对应的分档。
///
/// 只在已经确定学号（非演示、非空）时调用；目标分档已有数据时以分档为准，
/// 并清掉全局键，保证迁移是“一次性消费”，之后换号不会再次读到。
Future<void> migrateLegacyCollaborationStorage(String? studentId) async {
  final owner = (studentId ?? '').trim();
  if (owner.isEmpty || owner == 'demo') return;
  final prefs = await SharedPreferences.getInstance();
  for (final base in _legacyStringKeys) {
    final legacy = prefs.getString(base);
    if (legacy == null) continue;
    final scoped = accountScopedStorageKey(base, owner);
    if (!prefs.containsKey(scoped)) {
      await prefs.setString(scoped, legacy);
    }
    await prefs.remove(base);
  }
  for (final base in _legacyStringListKeys) {
    final legacy = prefs.getStringList(base);
    if (legacy == null) continue;
    final scoped = accountScopedStorageKey(base, owner);
    if (!prefs.containsKey(scoped)) {
      await prefs.setStringList(scoped, legacy);
    }
    await prefs.remove(base);
  }
}
