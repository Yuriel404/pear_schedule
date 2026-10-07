/// 教师名单缓存的读写。
///
/// 名单约 4190 条（JSON 约 170KB），刻意不进 SharedPreferences：
/// 那是给小体积键值用的，塞进这么大的字符串会拖慢每次读盘。
abstract class TeacherDirectoryStore {
  /// 读取缓存文档；尚未写入或读取失败时返回 null。
  Future<String?> readDocument();

  Future<void> writeDocument(String content);

  /// 删除缓存（数据损坏时重来的入口）。
  Future<void> clear();
}
