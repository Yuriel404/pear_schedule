import 'department_ref.dart';
import 'teacher_ref.dart';

/// 教师名单页（`kbxx_teacher`）一次抓取的产物。
///
/// 除了教师列表，还带一份「院系编号 → 名称」映射：教师课表里的「教师所在院系」
/// 列给的是编号（`001`），要显示成「机械工程学院」得靠这份表翻译。院系会增删
/// 改名，所以每次同步名单都一起刷新，不写死在代码里。
class TeacherDirectory {
  const TeacherDirectory({
    this.teachers = const [],
    this.departments = const [],
  });

  final List<TeacherRef> teachers;
  final List<DepartmentRef> departments;

  bool get isEmpty => teachers.isEmpty;
  int get teacherCount => teachers.length;

  /// 诊断日志用的完整字段快照（含全部教师与院系映射）。
  Map<String, dynamic> toJson() => {
    'teachers': teachers.map((teacher) => teacher.toJson()).toList(),
    'departments': departments.map((department) => department.toJson()).toList(),
  };

  /// 院系编号 → 名称；编号为空、或这份名单没抓到院系表时返回 null。
  ///
  /// 查不到就返回 null 而不是原样返回编号：让调用方自己决定是显示编号还是
  /// 干脆不显示院系，不要把「001」当成院系名糊到标题里。
  String? departmentNameOf(String? code) {
    final normalized = code?.trim() ?? '';
    if (normalized.isEmpty) return null;
    for (final department in departments) {
      if (department.code == normalized) return department.name;
    }
    return null;
  }
}
