/// 实验教学管理系统（syjx）的数据模型。
///
/// 接口契约见 `docs/实验教学管理系统接口.md`。这里只做纯数据与纯解析，
/// 不发请求，方便单测。
library;

/// 一条实验教学任务。
///
/// 服务端把时间塞在一个单元格里，形如：
/// `2026-11-11 19:00-20:35 第12周星期三11-12节 (实验:2026-11-30)`
/// 所以 [rawWhen] 保留原文，其余字段由 [parseWhen] 拆出来。
class ExperimentTask {
  const ExperimentTask({
    required this.semester,
    required this.courseName,
    required this.courseCode,
    this.courseStatus = '',
    this.credits = '',
    this.courseHours = '',
    required this.index,
    required this.name,
    required this.hours,
    required this.teacher,
    required this.rawWhen,
    required this.place,
    required this.action,
    this.date,
    this.startTime = '',
    this.endTime = '',
    this.week = 0,
    this.weekday = 0,
    this.period = '',
    this.reportDue = '',
  });

  /// 学期编号，形如 `2026-2027-1`（末位 1 是夏秋学期，不是第一学期）。
  final String semester;

  /// 课程名，去掉 `[课程号]` 前缀后的部分。
  final String courseName;

  /// 课程号，例如 `01022201`。
  final String courseCode;

  /// 课程状态：`未完成` / `已完成`。取自课程下拉框标签开头的方括号。
  final String courseStatus;

  /// 课程学分，字符串原样，可能为空。
  final String credits;

  /// 课程总学时（与单次实验的 [hours] 不同），可能为空。
  final String courseHours;

  /// 实验在本课程内的序号。
  final String index;

  /// 实验名称。
  final String name;

  /// 学时数（字符串，服务端原样）。
  final String hours;

  final String teacher;

  /// 时间单元格原文，含报告截止日期。
  final String rawWhen;

  final String place;

  /// 操作列：`完成` / `未开课` / 空。
  final String action;

  /// 实验日期。为空表示这一条还没有排定时间。
  final DateTime? date;

  /// 起止时刻，格式 `HH:mm`。
  final String startTime;
  final String endTime;

  /// 教学周次（第几周）。
  final int week;

  /// 星期，1 = 周一 … 7 = 周日。
  final int weekday;

  /// 节次原文，例如 `11-12节`、`13-晚上2节`、`中午2节-8节`。
  final String period;

  /// 报告提交截止日期，格式 `yyyy-MM-dd`，可能为空。
  final String reportDue;

  /// 是否已排定具体时间。
  bool get scheduled => date != null;

  /// 诊断日志用的完整字段快照。
  Map<String, dynamic> toJson() => {
    'semester': semester,
    'courseName': courseName,
    'courseCode': courseCode,
    'courseStatus': courseStatus,
    'credits': credits,
    'courseHours': courseHours,
    'index': index,
    'name': name,
    'hours': hours,
    'teacher': teacher,
    'rawWhen': rawWhen,
    'place': place,
    'action': action,
    'date': date?.toIso8601String(),
    'startTime': startTime,
    'endTime': endTime,
    'week': week,
    'weekday': weekday,
    'period': period,
    'reportDue': reportDue,
  };

  /// `19:00-20:35`。
  String get timeRange =>
      startTime.isEmpty && endTime.isEmpty ? '' : '$startTime-$endTime';

  /// 时间单元格的分段，只用于排版，不改写任何文字。
  ///
  /// 原文形如 `2026-11-27 16:40-18:15 第14周星期五9-10节 (实验:2026-12-04)`，
  /// 界面上贴成一行很难读，拆成日期、时段、周次节次、报告截止四段分行显示。
  /// 切不开时原样返回整串。
  List<String> get whenParts {
    if (rawWhen.isEmpty) return const [];
    final match = _whenSplitRegExp.firstMatch(rawWhen);
    if (match == null) return [rawWhen];
    return [
      for (var i = 1; i <= 4; i++) (match.group(i) ?? '').trim(),
    ].where((part) => part.isNotEmpty).toList(growable: false);
  }

  /// 实验本体信息的几段文字（地点、学时、教师），同样不用中点拼接。
  List<String> get metaParts {
    final parts = <String>[];
    if (place.isNotEmpty) parts.add(place);
    if (hours.isNotEmpty) parts.add('$hours 学时');
    if (teacher.isNotEmpty) parts.add(teacher);
    return parts;
  }

  /// 服务端偶尔把分钟写成一位（`14:0`、`19:0`），所以时刻这里只要求
  /// `数字:数字`，位数交给 [ExperimentTask._normalizeClock] 补齐。
  static const _timePattern =
      r'(\d{4}-\d{2}-\d{2})\s+(\d{1,2}:\d{1,2})-(\d{1,2}:\d{1,2})\s+'
      r'第(\d+)周星期([一二三四五六日天])\s*([^\s(]+)';
  static final RegExp _timeRegExp = RegExp(_timePattern);
  static final RegExp _dueRegExp = RegExp(r'实验:(\d{4}-\d{2}-\d{2})');

  /// 只用于把时间单元格拆成便于阅读的几段，匹配失败就整串展示。
  static final RegExp _whenSplitRegExp = RegExp(
    r'(\d{4}-\d{2}-\d{2})\s*'
    r'(\d{1,2}:\d{1,2}\s*-\s*\d{1,2}:\d{1,2})\s*'
    r'(第\d+周星期[一二三四五六日天]\s*[^\s(]*)\s*'
    r'(\([^)]*\))?',
  );
  static final RegExp _courseRegExp = RegExp(r'\[(\d+)\]\s*([^:]+)');

  /// 课程下拉框的标签形如 `[未完成][01020501]单片机原理及应用:2学分8学时`，
  /// 开头的方括号是课程状态，末尾是学分与课程总学时。
  static final RegExp _statusRegExp = RegExp(r'^\s*\[([^\]]+)\]');
  static final RegExp _creditRegExp = RegExp(
    r':\s*([\d.]+)\s*学分\s*([\d.]+)\s*学时',
  );

  static const _weekdayMap = {
    '一': 1,
    '二': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '日': 7,
    '天': 7,
  };

  /// 解析单元格原文。拿不到日期时返回的 [date] 为 null，其余字段保持默认值。
  static ExperimentTask parse({
    required String semester,
    required String courseLabel,
    required String index,
    required String name,
    required String hours,
    required String teacher,
    required String when,
    required String place,
    required String action,
  }) {
    final courseMatch = _courseRegExp.firstMatch(courseLabel);
    final courseCode = courseMatch?.group(1) ?? '';
    final courseName = courseMatch?.group(2)?.trim() ?? courseLabel.trim();
    final statusMatch = _statusRegExp.firstMatch(courseLabel);
    final creditMatch = _creditRegExp.firstMatch(courseLabel);

    final match = _timeRegExp.firstMatch(when);
    final dueMatch = _dueRegExp.firstMatch(when);
    return ExperimentTask(
      semester: semester,
      courseName: courseName,
      courseCode: courseCode,
      courseStatus: statusMatch?.group(1)?.trim() ?? '',
      credits: creditMatch?.group(1) ?? '',
      courseHours: creditMatch?.group(2) ?? '',
      index: index,
      name: name,
      hours: hours,
      teacher: teacher,
      rawWhen: when,
      place: place,
      action: action,
      date: match == null ? null : DateTime.tryParse(match.group(1) ?? ''),
      startTime: _normalizeClock(match?.group(2) ?? ''),
      endTime: _normalizeClock(match?.group(3) ?? ''),
      week: int.tryParse(match?.group(4) ?? '') ?? 0,
      weekday: _weekdayMap[match?.group(5)] ?? 0,
      period: match?.group(6) ?? '',
      reportDue: dueMatch?.group(1) ?? '',
    );
  }

  /// 服务端有把 `14:0` 写成两位数不补零的情况，统一补成 `14:00`。
  static String _normalizeClock(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return value;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return value;
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  /// 星期中文，用于界面。
  String get weekdayLabel {
    const names = ['一', '二', '三', '四', '五', '六', '日'];
    if (weekday < 1 || weekday > 7) return '';
    return '周${names[weekday - 1]}';
  }

  /// 星期全称，`星期六`。
  String get weekdayFullLabel {
    const names = ['一', '二', '三', '四', '五', '六', '日'];
    if (weekday < 1 || weekday > 7) return '';
    return '星期${names[weekday - 1]}';
  }

  /// 日期与时刻：`2026-12-05 16:40-18:15`。
  ///
  /// 解析不出日期时退回时间单元格的第一段原文。
  String get scheduleDateLine {
    if (date == null) return whenParts.isEmpty ? '' : whenParts.first;
    final dateText =
        '${date!.year.toString().padLeft(4, '0')}-'
        '${date!.month.toString().padLeft(2, '0')}-'
        '${date!.day.toString().padLeft(2, '0')}';
    if (startTime.isEmpty) return dateText;
    return '$dateText $startTime-$endTime';
  }

  /// 周次、星期、节次：`第15周 星期六 9-10节`。
  String get scheduleWeekLine {
    if (date == null) return '';
    final parts = <String>[];
    if (week > 0) parts.add('第$week周');
    if (weekday > 0) parts.add(weekdayFullLabel);
    if (period.isNotEmpty) parts.add(period);
    return parts.join(' ');
  }

  /// 左侧时间轴用的短日期：`10-26`。没有日期时为空。
  String get shortDate {
    final value = date;
    if (value == null) return '';
    return '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
  }
}

/// 学期下拉项。
class ExperimentSemester {
  const ExperimentSemester({required this.value, required this.label});

  /// `2026-2027-1`
  final String value;

  /// `2026-2027-1夏秋学期`
  final String label;

  Map<String, dynamic> toJson() => {'value': value, 'label': label};

  /// 界面上的短标签：去掉与 value 重复的前缀。
  String get shortLabel {
    final text = label.replaceFirst(value, '').trim();
    return text.isEmpty ? label : text;
  }
}

/// 一门课程及其名下的全部实验项目。
///
/// 学生真正的关注点是「这门课还有几个实验没做」，所以界面主分组是课程，
/// 而不是日期。
class ExperimentCourse {
  const ExperimentCourse({
    required this.code,
    required this.name,
    required this.status,
    required this.credits,
    required this.courseHours,
    required this.tasks,
  });

  final String code;
  final String name;

  /// `未完成` / `已完成`，可能为空（老数据没有方括号前缀）。
  final String status;

  final String credits;
  final String courseHours;
  final List<ExperimentTask> tasks;

  bool get finished => status == '已完成';

  int get total => tasks.length;

  /// 已排定具体时间的实验数。
  int get scheduled => tasks.where((t) => t.scheduled).length;

  /// 还没排课的实验数。
  int get unscheduled => total - scheduled;

  /// 操作列标记为「完成」的实验数。
  int get finishedCount => tasks.where((t) => t.action.contains('完成')).length;

  /// 卡片副标题的几段文字。不用中点拼接，交给界面按标签排布。
  ///
  /// 不显示「已排定 N」：排定只说明排了时间，既不代表上过也不代表完成，
  /// 对判断进度没有帮助。要显示就显示「已完成 N」，那才是真进度。
  List<String> get metaParts {
    final parts = <String>[];
    if (code.isNotEmpty) parts.add(code);
    if (credits.isNotEmpty) parts.add('$credits 学分');
    if (courseHours.isNotEmpty) parts.add('$courseHours 学时');
    parts.add('$total 个实验');
    if (finishedCount > 0) parts.add('已完成 $finishedCount');
    return parts;
  }
}

/// 一次拉取的结果。
class ExperimentSnapshot {
  const ExperimentSnapshot({
    required this.semesters,
    required this.tasks,
    required this.semester,
  });

  final List<ExperimentSemester> semesters;

  /// 只包含当前选中学期的任务，已按日期与开始时刻排序。
  final List<ExperimentTask> tasks;

  /// 当前选中学期编号。
  final String semester;

  /// 已排定时间、且日期不早于今天的任务。
  List<ExperimentTask> get upcoming {
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    return tasks
        .where((t) => t.date != null && !t.date!.isBefore(start))
        .toList(growable: false);
  }

  /// 按课程聚合。未完成在前，已完成在后，组内按课程号稳定排序。
  List<ExperimentCourse> get courses {
    final buckets = <String, List<ExperimentTask>>{};
    for (final task in tasks) {
      final key = '${task.courseCode}|${task.courseName}';
      buckets.putIfAbsent(key, () => <ExperimentTask>[]).add(task);
    }
    final result = buckets.entries.map((entry) {
      final items = entry.value;
      final first = items.first;
      return ExperimentCourse(
        code: first.courseCode,
        name: first.courseName,
        status: first.courseStatus,
        credits: first.credits,
        courseHours: first.courseHours,
        tasks: items,
      );
    }).toList();

    result.sort((a, b) {
      if (a.finished != b.finished) return a.finished ? 1 : -1;
      return a.code.compareTo(b.code);
    });
    return result;
  }

  /// 未完成的课程。
  List<ExperimentCourse> get unfinishedCourses =>
      courses.where((c) => !c.finished).toList(growable: false);

  /// 已完成的课程。
  List<ExperimentCourse> get finishedCourses =>
      courses.where((c) => c.finished).toList(growable: false);
}
