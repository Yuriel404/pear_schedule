import 'course_slot.dart';
import 'week_spec.dart';

/// 教师课表查询（`kbcx/kbxx_teacher_ifr`）表格里的一行 —— 12 列结构化结果。
///
/// 列顺序由教务页面决定：序号 / 上课班级 / 排课人数 / 开课编号 / 开课课程 /
/// 授课教师 / 教师所在院系 / 开课时间 / 上课地点 / 上课周次 / 单双周 / 分组名。
/// 「开课时间」是一串紧凑编码，解析见 [parseTimeCode]。
class TeacherCourseEntry {
  const TeacherCourseEntry({
    required this.serialNo,
    required this.className,
    required this.capacity,
    required this.courseCode,
    required this.courseName,
    required this.teacher,
    required this.department,
    required this.timeCode,
    required this.location,
    required this.weeksText,
    required this.oddEvenText,
    required this.groupName,
  });

  final String serialNo;

  /// 上课班级；合班课时是逗号分隔的多个班，交给 [classNames] 拆开。
  final String className;
  final String capacity;
  final String courseCode;
  final String courseName;
  final String teacher;

  /// 教师所在院系（教务给的多是院系编号，如 `000`）。
  final String department;

  /// 「开课时间」列原文，例如 `5080910`。
  final String timeCode;
  final String location;

  /// 「上课周次」列原文，例如 `7-11`。
  final String weeksText;

  /// 「单双周」列原文（`全周` / `单周` / `双周`）。
  final String oddEvenText;
  final String groupName;

  /// 解析后的上课格子；一行可能有多个时段，也可能一个都解析不出来。
  List<CourseSlot> get slots => parseTimeCodes(timeCode);

  /// 解析后的上课周次；为空表示教务没给出可用信息（界面按「周次未知」处理）。
  List<int> get activeWeeks =>
      parseActiveWeeks(weeksText: weeksText, oddEvenText: oddEvenText);

  bool get hasKnownWeeks => activeWeeks.isNotEmpty;

  /// 卡片上展示的课程名：体育课这类带分组的课程把分组拼在后面。
  String get displayName =>
      groupName.isEmpty ? courseName : '$courseName-$groupName';

  /// 展示与「查看课程大纲」用的课程编号。
  ///
  /// 教务「开课编号」列是 `课程号-课序号`（真实样本 `YT000105-0`），`-0` 是
  /// 这条开课记录的教学班序号，不属于课程号；大纲库按纯课程号索引，带上它
  /// 会查不到。展示一律剥掉后缀，但 [courseCode] 原文保持不变——跨页去重
  /// 指纹（`_rowFingerprint`）必须用它，否则同一门课的不同教学班会撞成一行。
  String get courseCodeForDisplay =>
      courseCode.trim().replaceFirst(RegExp(r'-\d{1,3}$'), '');

  /// 合班课拆出来的班级列表。
  List<String> get classNames {
    return className
        .split(RegExp(r'[,，、]+'))
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  /// 网课等没有实体教室的记录地点为空，界面需要一个稳定占位。
  String get displayLocation => location.isEmpty ? '地点未知' : location;

  /// 诊断日志用的完整字段快照。
  Map<String, dynamic> toJson() => {
    'serialNo': serialNo,
    'className': className,
    'capacity': capacity,
    'courseCode': courseCode,
    'courseName': courseName,
    'teacher': teacher,
    'department': department,
    'timeCode': timeCode,
    'location': location,
    'weeksText': weeksText,
    'oddEvenText': oddEvenText,
    'groupName': groupName,
    'activeWeeks': activeWeeks,
    'slots': [
      for (final slot in slots)
        {
          'dayIndex': slot.dayIndex,
          'startSection': slot.startSection,
          'sectionCount': slot.sectionCount,
        },
    ],
  };

  /// 解析「开课时间」列里可能存在的多个时段编码。
  ///
  /// 一行可以在多个时间上课，页面会把它们放在相邻文本里，按空白切开逐个解析；
  /// 解析失败的片段直接跳过，不影响其余时段。
  static List<CourseSlot> parseTimeCodes(String raw) {
    final slots = <CourseSlot>[];
    for (final token in raw.split(RegExp(r'\s+')).map((item) => item.trim())) {
      if (token.isEmpty) {
        continue;
      }
      final slot = parseTimeCode(token);
      if (slot != null) {
        slots.add(slot);
      }
    }
    return slots;
  }

  /// 单个「开课时间」编码。
  ///
  /// 编码格式（样本验证：`5080910` = 周五 8、9、10 节；`2111213` = 周二 11、12、13 节）：
  /// 首位是星期（1=周一…7=周日），其余部分每两位一节，**列出占用的每一节**。
  /// 因此只要把剩余部分两两分组取最小/最大节号，就能还原连续的一段。
  static CourseSlot? parseTimeCode(String token) {
    if (!RegExp(r'^\d+$').hasMatch(token)) {
      // 教务若改回「星期五 8-10 节」这类写法，这里宁可解析不出来也不猜，
      // 错误地错开一格比不显示更难发现。
      return null;
    }
    if (token.length < 3 || token.length.isEven) {
      return null;
    }
    final day = int.tryParse(token.substring(0, 1));
    if (day == null || day < 1 || day > 7) {
      return null;
    }
    final sections = <int>{};
    final rest = token.substring(1);
    for (var index = 0; index + 2 <= rest.length; index += 2) {
      final section = int.tryParse(rest.substring(index, index + 2));
      if (section == null || section < 1 || section > 14) {
        return null;
      }
      sections.add(section);
    }
    if (sections.isEmpty) {
      return null;
    }
    final start = sections.reduce((left, right) => left < right ? left : right);
    final end = sections.reduce((left, right) => left > right ? left : right);
    return (
      dayIndex: day - 1,
      startSection: start - 1,
      sectionCount: end - start + 1,
    );
  }

  /// 周次表达式 + 单双周标记 → 实际上课周次列表。
  ///
  /// 周次用 `WeekSpec` 解析（支持 `7-11`、`4-6,8-15` 等写法）；
  /// 教务把「单双周」放在独立一列，这里补上层过滤。
  static List<int> parseActiveWeeks({
    required String weeksText,
    required String oddEvenText,
  }) {
    final normalized = weeksText
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('周次', '')
        .replaceAll('周', '');
    final parsed = WeekSpec.parse(normalized, minWeek: 1, maxWeek: 30);
    if (!parsed.isValid || parsed.weeks.isEmpty) {
      return const [];
    }
    final wantsOdd = oddEvenText.contains('单');
    final wantsEven = oddEvenText.contains('双');
    final weeks = parsed.weeks.where((week) {
      // 「全周」两个标记都没有 → 全部保留。
      if (!wantsOdd && !wantsEven) {
        return true;
      }
      return wantsOdd ? week.isOdd : week.isEven;
    }).toList()..sort();
    return weeks;
  }
}
