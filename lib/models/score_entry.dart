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

  String get title => courseName.isEmpty ? '未命名课程' : courseName;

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
