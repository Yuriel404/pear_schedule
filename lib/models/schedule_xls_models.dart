/// 课表「打印导出」接口（`xskb_print.do`，BIFF8 .xls）的解析结果模型。
///
/// 该接口是教务系统唯一同时给出「课程 + 时间 + 周次 + 教室」且包含单周调课
/// 的数据源（页面网格会漏掉调课格子，明细列表没有周次），解析器的输出
/// 以这里的类型为准。
library;

/// 打印导出里的一条正常排课（网格区 R03–R07 × 星期一–星期日）。
class XlsScheduleLesson {
  const XlsScheduleLesson({
    required this.courseName,
    required this.teacher,
    required this.classroom,
    required this.weekRaw,
    required this.weeks,
    required this.dayIndex,
    required this.bigSectionIndex,
  });

  /// 课程名，如「航天火工品技术」。
  final String courseName;

  /// 教师姓名（含职称），如「吴立志(副研究员)」；缺段时为空串。
  final String teacher;

  /// 教室，如「Ⅳ-C102」；缺段时为空串。
  final String classroom;

  /// 周次的原始写法，如 `11[单周]`、`5-6,8-12[周]`；仅用于展示与排障。
  final String weekRaw;

  /// 展开后的上课周次（升序去重），如 `11[单周]` → `[11]`。
  ///
  /// 注意单双周的语义：标注作用于**展开后的集合**，`11[单周]` 是
  /// 「仅第 11 周」，不是「所有单周都上」。
  final List<int> weeks;

  /// 星期几，0 = 星期一 … 6 = 星期日。
  final int dayIndex;

  /// 大节序号，0 = 第一大节 … 4 = 第五大节。
  final int bigSectionIndex;

  /// 该大节对应的小节起点（0-based，与 [CourseBlockData.startSection] 对齐）。
  int get startSection => switch (bigSectionIndex) {
    0 => 0, // 第一大节 01-03
    1 => 3, // 第二大节 04-05
    2 => 5, // 第三大节 06-07
    3 => 7, // 第四大节 08-10
    4 => 10, // 第五大节 11-13
    _ => 0,
  };

  /// 该大节对应的小节数。
  int get sectionCount => switch (bigSectionIndex) {
    0 => 3,
    1 => 2,
    2 => 2,
    3 => 3,
    4 => 3,
    _ => 1,
  };

  Map<String, dynamic> toJson() => {
    'courseName': courseName,
    'teacher': teacher,
    'classroom': classroom,
    'weekRaw': weekRaw,
    'weeks': weeks,
    'dayIndex': dayIndex,
    'bigSectionIndex': bigSectionIndex,
    'startSection': startSection,
    'sectionCount': sectionCount,
  };

  @override
  String toString() =>
      'XlsScheduleLesson($courseName, 周$weekRaw, day$dayIndex, '
      '大节$bigSectionIndex, $classroom, $teacher)';
}

/// 打印导出底部的集中实践课（R09 之后的行，网格与明细列表里都没有）。
class XlsPracticeCourse {
  const XlsPracticeCourse({
    required this.name,
    required this.weeks,
    required this.hours,
    required this.teacher,
    required this.studentId,
  });

  /// 实践课名称，如「高分子成型综合实验」。
  final String name;

  /// 实践周次（升序去重），来自「3-4周(50学时)」这类单元格。
  final List<int> weeks;

  /// 学时数；单元格没写学时时为 null。
  final int? hours;

  /// 指导教师。
  final String teacher;

  /// 学号（合班实践时可能是多人，这里取导出原文）。
  final String studentId;

  Map<String, dynamic> toJson() => {
    'name': name,
    'weeks': weeks,
    'hours': hours,
    'teacher': teacher,
    'studentId': studentId,
  };

  @override
  String toString() =>
      'XlsPracticeCourse($name, 周$weeks, ${hours ?? '?'}学时, $teacher)';
}

/// 一次打印导出的完整解析结果。
class XlsScheduleData {
  const XlsScheduleData({
    required this.lessons,
    required this.practices,
    this.rawSemesterLine = '',
  });

  /// 正常排课块（含单周调课这类网格里没有的格子）。
  final List<XlsScheduleLesson> lessons;

  /// 集中实践课（无具体节次，展示时不要混进课时网格）。
  final List<XlsPracticeCourse> practices;

  /// 「学年学期：… 班级：… 打印日期：…」原文，供核对学期用。
  final String rawSemesterLine;

  @override
  String toString() =>
      'XlsScheduleData(${lessons.length} 节课, ${practices.length} 门实践)';
}
