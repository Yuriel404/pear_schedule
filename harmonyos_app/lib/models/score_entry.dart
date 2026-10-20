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
