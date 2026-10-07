import 'preferences_service.dart';
import 'teacher_directory_store_types.dart';

/// Web 端没有可直接写文件的便利方式，用 localStorage 保存同一份 JSON。
///
/// 与诊断日志的 Web 实现同一套取舍：内容只有一份且不大，
/// 重在"刷新页面不需要重新抓全校教师"。
TeacherDirectoryStore createTeacherDirectoryStore(
  PreferencesService preferences,
) => PreferencesTeacherDirectoryStore(preferences);

class PreferencesTeacherDirectoryStore extends TeacherDirectoryStore {
  PreferencesTeacherDirectoryStore(this._storage);

  static const _documentKey = 'teacher_directory_document';

  final PreferencesService _storage;

  @override
  Future<String?> readDocument() async {
    final prefs = await _storage.open();
    final content = prefs.getString(_documentKey);
    return (content == null || content.trim().isEmpty) ? null : content;
  }

  @override
  Future<void> writeDocument(String content) async {
    final prefs = await _storage.open();
    await prefs.setString(_documentKey, content);
  }

  @override
  Future<void> clear() async {
    final prefs = await _storage.open();
    await prefs.remove(_documentKey);
  }
}
