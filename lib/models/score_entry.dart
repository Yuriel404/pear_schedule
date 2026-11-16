class ScoreEntry {
  const ScoreEntry({
    required this.semester,
    required this.courseCode,
    required this.courseName,
    required this.score,
    required this.scoreFlag,
    required this.credit,
    required this.totalHours,
    required this.assessmentMethod,
    required this.courseAttribute,
    required this.courseNature,
    this.teacher = '',
    this.recordCount = 1,
  });

  final String semester;
  final String courseCode;
  final String courseName;
  final String score;
  final String scoreFlag;
  final String credit;
  final String totalHours;
  final String assessmentMethod;
  final String courseAttribute;
  final String courseNature;

  /// 任课教师。
  ///
  /// 教务成绩表**不保证**有这一列（有就取回来，没有就是空串）；界面会用本人
  /// 课表里同名课程的教师兜底，见 `ScoresViewModel.teacherOf`。
  final String teacher;

  /// 同一学期、同一课程在教务成绩表里的记录条数。
  ///
  /// `xsfs=all` 会把正考、补考、重修各存一行；展示与统计按课程合并后，
  /// 这个字段让界面仍然能说明「这门课考了几次」。原始解析出来的记录恒为 1。
  final int recordCount;

  String get title => courseName.isEmpty ? '未命名课程' : courseName;

  /// 课程身份：学期 + 课程号（课程号缺失时退回课程名）。
  ///
  /// 只用于「把同一门课的多条记录归到一组」，不含分数，因此改分、补考、
  /// 重修都不会让它变成另一门课。
  String get groupKey {
    final code = courseCode.trim();
    return [
      semester.trim(),
      code.isEmpty ? 'name:${courseName.trim()}' : code,
    ].join('|');
  }

  ScoreEntry withRecordCount(int count) {
    return ScoreEntry(
      semester: semester,
      courseCode: courseCode,
      courseName: courseName,
      score: score,
      scoreFlag: scoreFlag,
      credit: credit,
      totalHours: totalHours,
      assessmentMethod: assessmentMethod,
      courseAttribute: courseAttribute,
      courseNature: courseNature,
      teacher: teacher,
      recordCount: count,
    );
  }

  /// 仅用于界面展示的「模拟成绩」副本，不写回仓储、不影响真实成绩。
  ScoreEntry withSimulatedScore(String value) {
    return ScoreEntry(
      semester: semester,
      courseCode: courseCode,
      courseName: courseName,
      score: value.trim(),
      scoreFlag: scoreFlag,
      credit: credit,
      totalHours: totalHours,
      assessmentMethod: assessmentMethod,
      courseAttribute: courseAttribute,
      courseNature: courseNature,
      teacher: teacher,
      recordCount: recordCount,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'semester': semester,
      'courseCode': courseCode,
      'courseName': courseName,
      'score': score,
      'scoreFlag': scoreFlag,
      'credit': credit,
      'totalHours': totalHours,
      'assessmentMethod': assessmentMethod,
      'courseAttribute': courseAttribute,
      'courseNature': courseNature,
      'teacher': teacher,
    };
  }

  factory ScoreEntry.fromJson(Map<String, dynamic> json) {
    return ScoreEntry(
      semester: json['semester']?.toString() ?? '',
      courseCode: json['courseCode']?.toString() ?? '',
      courseName: json['courseName']?.toString() ?? '',
      score: json['score']?.toString() ?? '',
      scoreFlag: json['scoreFlag']?.toString() ?? '',
      credit: json['credit']?.toString() ?? '',
      totalHours: json['totalHours']?.toString() ?? '',
      assessmentMethod: json['assessmentMethod']?.toString() ?? '',
      courseAttribute: json['courseAttribute']?.toString() ?? '',
      courseNature: json['courseNature']?.toString() ?? '',
      teacher: json['teacher']?.toString() ?? '',
    );
  }

  String get subtitle {
    final parts = <String>[
      if (courseCode.isNotEmpty) courseCode,
      if (score.isNotEmpty) score,
    ];
    return parts.join('  |  ');
  }
}

/// 把成绩文本折算成百分制数值。
///
/// 等级制按学校现行对照表折算；无法识别（`不合格`、`缺考`、`缓考` 等）
/// 返回 null。成绩页用它算加权均分与 GPA，「选课情况汇总」用它判断是否
/// 通过（>= 60）。
double? parseScoreNumber(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  switch (trimmed) {
    case '优':
      return 90;
    case '优-':
      return 87;
    case '良+':
      return 83;
    case '良':
      return 80;
    case '良-':
      return 76;
    case '中+':
      return 73;
    case '中':
      return 70;
    case '中-':
      return 66;
    case '及格':
      return 60;
    default:
      return double.tryParse(trimmed.replaceAll(',', '.'));
  }
}

/// 一次成绩变动：某门课（学期 + 课程号）新增或减少了若干条记录。
///
/// 不区分正考 / 补考 / 重修，也不判断“是不是新出分”：教务表里多出一条记录、
/// 少一条记录、或某条记录的分数变了，都算一次变动。
class ScoreChange {
  const ScoreChange({
    required this.semester,
    required this.courseCode,
    required this.courseName,
    this.added = const [],
    this.removed = const [],
  });

  final String semester;
  final String courseCode;
  final String courseName;

  /// 本次新出现的记录。同一条记录可能有多份（例如补考又考了相同分数）。
  final List<ScoreEntry> added;

  /// 本次不再返回的记录。
  final List<ScoreEntry> removed;

  bool get isEmpty => added.isEmpty && removed.isEmpty;

  /// 只有记录消失、没有任何新增。
  bool get isRemovalOnly => added.isEmpty;

  String get title => courseName.isEmpty ? '未命名课程' : courseName;
}

/// 把同一学期、同一课程的多条成绩记录合并成一条展示用条目。
///
/// 教务用 `xsfs=all` 时会返回正考 / 补考 / 重修的每一行（同课程号、同学期、
/// 不同分数或学时）。成绩页和统计都必须按课程去重：否则一门课会显示成多行，
/// 学分与 GPA 也会重复累加。
///
/// 代表条目取「折算后分数最高」的那条；折算不出来（缺考、不合格）时保留
/// 组内第一条。`recordCount` 记录合并了多少条，界面临近显示“共 N 次”。
List<ScoreEntry> collapseScoreEntries(Iterable<ScoreEntry> entries) {
  final groups = <String, List<ScoreEntry>>{};
  for (final entry in entries) {
    groups.putIfAbsent(entry.groupKey, () => <ScoreEntry>[]).add(entry);
  }
  return [for (final group in groups.values) _representativeScore(group)];
}

ScoreEntry _representativeScore(List<ScoreEntry> group) {
  var best = group.first;
  var bestScore = parseScoreNumber(best.score);
  for (final entry in group.skip(1)) {
    final score = parseScoreNumber(entry.score);
    if (score == null) continue;
    if (bestScore == null || score > bestScore) {
      best = entry;
      bestScore = score;
    }
  }
  return group.length == 1 ? best : best.withRecordCount(group.length);
}
