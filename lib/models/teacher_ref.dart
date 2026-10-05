/// 教务「教师课表」下拉框里的一个教师选项。
///
/// 教务只在 `kbcx/kbxx_teacher` 页面一次性给出全部教师（约 4190 名），
/// 不提供服务端关键词搜索：App 抓一次后在本地检索，
/// 由 `TeacherScheduleRepository` 负责缓存与同步。
class TeacherRef {
  const TeacherRef({required this.id, required this.name});

  /// 教务内部教师编号，即下拉框 `<option value="...">` 的值。
  ///
  /// **它不是工号**：教务这个下拉里只有「姓名 + 这个编号」，根本没有工号字段。
  /// 实际以 32 位十六进制 GUID 最为常见（`4328BDEA112C4D418CBDF59B59408BF5`），
  /// 也可能出现纯数字或 `wjXXX` 这类外来编号。一律按不透明字符串处理，
  /// 只用于发请求，不向用户承诺它是工号。
  final String id;
  final String name;

  /// 展示用的短编号：只用于在列表里区分同名教师，编号本身对用户没有含义。
  String get displayId => id.length <= 8 ? id : '${id.substring(0, 8)}…';

  /// 是否命中关键词。
  ///
  /// **只按姓名匹配**：教务提供的检索信息就是姓名，编号是内部 GUID，让它参与
  /// 匹配会让「输入工号数字」命中一串 GUID 片段，搜出一堆不相干的人。
  /// 例外：关键词足够长（≥ 8 位，像一段编号）时才比对编号，方便拿着诊断日志
  /// 里的编号反查。
  bool matches(String keyword) {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    if (name.contains(trimmed)) {
      return true;
    }
    return trimmed.length >= 8 && id.contains(trimmed);
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  /// 读回一条缓存；缺少任一字段（或为空）视为无效数据丢弃。
  static TeacherRef? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = raw['id']?.toString().trim() ?? '';
    final name = raw['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    return TeacherRef(id: id, name: name);
  }

  @override
  bool operator ==(Object other) =>
      other is TeacherRef && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => '$name（$id）';
}
