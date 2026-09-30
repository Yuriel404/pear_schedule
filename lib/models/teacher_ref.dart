/// 教务「教师课表」下拉框里的一个教师选项。
///
/// 教务只在 `kbcx/kbxx_teacher` 页面一次性给出全部教师（约 4190 名），
/// 不提供服务端关键词搜索：App 抓一次后在本地检索，
/// 由 `TeacherScheduleRepository` 负责缓存与同步。
class TeacherRef {
  const TeacherRef({required this.id, required this.name});

  /// 教务内部教师编号：可能是纯数字（`30047`）、GUID，
  /// 也可能是 `wjXXX` 这类外来兼职教师编号——一律按不透明字符串处理。
  final String id;
  final String name;

  /// 姓名或工号包含关键词即命中；教务没有服务端搜索，这就是全部检索能力。
  bool matches(String keyword) {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    return name.contains(trimmed) || id.contains(trimmed);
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
