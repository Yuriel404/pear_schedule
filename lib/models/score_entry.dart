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
    this.recordId = '',
    this.retainedScore = '',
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

  /// 同一门课在教务成绩表里的记录条数（含跨学期的补考 / 重修）。
  ///
  /// `xsfs=all` 会把正考、补考、重修各存一行；展示与统计按课程合并后，
  /// 这个字段让界面仍然能说明「这门课考了几次」。原始解析出来的记录恒为 1。
  final int recordCount;

  /// 单条记录的身份：课程身份 + 内容指纹 + 同内容重复序号。
  ///
  /// 由 [assignScoreRecordIds] 在展示前统一写入，**不落存档**；刷新后同一条
  /// 记录仍是同一个 id（补考又考了同一个分数时靠序号区分）。勾选状态靠它记住
  /// 「这门课最终选了哪一次成绩」。
  final String recordId;

  /// 成绩列被教务替换为“请评教”前，本地最后看到的原始成绩。
  ///
  /// 只用于展示与统计兜底；当前教务原始值仍保存在 [score] 中，成绩变动提醒
  /// 继续以 [score] 判断，所以“换成请评教”仍会被识别为一次成绩变动。
  final String retainedScore;

  String get title => courseName.isEmpty ? '未命名课程' : courseName;

  /// 成绩页面用于展示的成绩：评教提示占位时保留最后一次原始成绩。
  String get displayScore =>
      hasEvaluationMarker(score) && retainedScore.trim().isNotEmpty
      ? retainedScore
      : score;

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

  /// 统计口径的课程身份：**课程号，不含学期**。
  ///
  /// 重修 / 补考的成绩可能挂在别的学期下，但它们仍是同一门课，学分、均分、
  /// GPA 都按这个键去重，免得同一门课在几个学期里被累加好几次。
  ///
  /// 课程号缺失（研究生成绩表）时退回「学期 + 课程名」：那种表里同名讲座
  /// 很多，跨学期合并反而会把不同的课并成一门。
  String get courseKey {
    final code = courseCode.trim();
    if (code.isNotEmpty) return 'code:$code';
    return 'semester:${semester.trim()}|name:${courseName.trim()}';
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
      recordId: recordId,
      retainedScore: retainedScore,
    );
  }

  /// 补上稳定身份（见 [recordId]）。只用于展示层，不落存档。
  ScoreEntry withRecordId(String id) {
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
      recordCount: recordCount,
      recordId: id,
      retainedScore: retainedScore,
    );
  }

  /// 保留最后一次非评教成绩，供成绩页在“成绩请评教”期间继续显示。
  ScoreEntry withRetainedScore(String value) {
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
      recordCount: recordCount,
      recordId: recordId,
      retainedScore: value,
    );
  }

  /// 记录内容指纹：分数 + 学时 + 成绩标识。
  ///
  /// 只用来区分「同一门课的第几次成绩」：不含学期，因此刷新后顺序变了也不会
  /// 把已经勾好的那条认成另一条。
  String get recordFingerprint => [score, totalHours, scoreFlag].join('|');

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
      recordId: recordId,
      retainedScore: retainedScore,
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
      if (retainedScore.isNotEmpty) 'retainedScore': retainedScore,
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
      retainedScore: json['retainedScore']?.toString() ?? '',
    );
  }

  String get subtitle {
    final parts = <String>[
      if (courseCode.isNotEmpty) courseCode,
      if (displayScore.isNotEmpty) displayScore,
    ];
    return parts.join('  |  ');
  }
}

/// 等级制课程可录入的成绩，从高到低排列。
///
/// 与 [parseScoreNumber] 的对照表保持一致；`不及格` 无法折算成分数（返回 null），
/// 但模拟时允许选它——"这门挂了会怎样"本来就是模拟的用途之一。
const List<String> scoreGradeOptions = <String>[
  '优',
  '优-',
  '良+',
  '良',
  '良-',
  '中+',
  '中',
  '中-',
  '及格',
  '不及格',
];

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

/// 成绩文本里是否出现教务的评教提示字样。
///
/// 本科教务在需要评教时会用“成绩请评教”这类文本占住成绩列；已评后
/// 也可能出现“已评教”。只认这组字样，普通分数与缺考等状态不会命中。
bool hasEvaluationMarker(String value) => value.contains('评教');

/// 这次成绩变动是否带出了新的评教提示。
///
/// 只检查新增记录：记录被移除可能只是评教完成后换回了正式成绩，不能
/// 仅凭“旧记录条目里曾出现评教字样”就把用户带到评教页。
bool scoreChangeHasEvaluationPrompt(ScoreChange change) {
  return change.added.any(
    (entry) =>
        hasEvaluationMarker(entry.score) ||
        hasEvaluationMarker(entry.scoreFlag),
  );
}

bool scoreChangesHaveEvaluationPrompt(Iterable<ScoreChange> changes) {
  return changes.any(scoreChangeHasEvaluationPrompt);
}

/// 把上一次的原始成绩带到新的“请评教”占位记录上。
///
/// 只改展示用的 [ScoreEntry.retainedScore]；新记录恢复为正式成绩时原样返回。
List<ScoreEntry> carryRetainedScores(
  Iterable<ScoreEntry> latest,
  Iterable<ScoreEntry> previous,
) {
  final byGroup = <String, List<ScoreEntry>>{};
  for (final entry in previous) {
    byGroup.putIfAbsent(entry.groupKey, () => <ScoreEntry>[]).add(entry);
  }
  return [
    for (final entry in latest)
      _carryRetainedScore(entry, byGroup[entry.groupKey] ?? const []),
  ];
}

ScoreEntry _carryRetainedScore(ScoreEntry entry, List<ScoreEntry> previous) {
  if (!hasEvaluationMarker(entry.score)) return entry;
  var retained = '';
  double? retainedNumber;
  for (final old in previous) {
    final text = old.displayScore.trim();
    if (text.isEmpty || hasEvaluationMarker(text)) continue;
    final value = parseScoreNumber(text);
    if (value != null) {
      if (retainedNumber == null || value > retainedNumber) {
        retainedNumber = value;
        retained = text;
      }
    } else if (retained.isEmpty) {
      retained = text;
    }
  }
  if (retained.isEmpty) return entry;
  return entry.withRetainedScore(retained);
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

/// 组内折算分最高的那条记录（不改 `recordCount`）。
///
/// 「默认勾选最高分」用的就是它：同一门课的正考 / 补考 / 重修里挑出最好的
/// 一次；折算不出来（缺考、缓考）时取组内第一条。
ScoreEntry highestScoreEntry(Iterable<ScoreEntry> group) {
  final entries = group.toList(growable: false);
  var best = entries.first;
  var bestScore = parseScoreNumber(best.score);
  for (final entry in entries.skip(1)) {
    final score = parseScoreNumber(entry.score);
    if (score == null) continue;
    if (bestScore == null || score > bestScore) {
      best = entry;
      bestScore = score;
    }
  }
  return best;
}

/// 给每条记录编一个稳定身份（见 [ScoreEntry.recordId]）。
///
/// 勾选状态不能按列表下标记：刷新后教务换一下行序，用户勾好的那条就会变成
/// 另一条成绩。这里用「课程身份 + 内容指纹」做键，同一份成绩重复出现时再加
/// 序号，因此顺序变了也不会认错（一模一样的重复记录互相等价，认成哪条都行）。
List<ScoreEntry> assignScoreRecordIds(Iterable<ScoreEntry> entries) {
  final occurrences = <String, int>{};
  return [
    for (final entry in entries)
      entry.recordId.isNotEmpty
          ? entry
          : entry.withRecordId(_nextRecordId(entry, occurrences)),
  ];
}

String _nextRecordId(ScoreEntry entry, Map<String, int> occurrences) {
  final base = '${entry.courseKey}##${entry.recordFingerprint}';
  final index = occurrences.update(
    base,
    (value) => value + 1,
    ifAbsent: () => 0,
  );
  return '$base#$index';
}

/// 把同一门课**跨学期**的所有记录合并成一条最终结果。
///
/// 教务用 `xsfs=all` 时，重修成绩挂在**重修所在学期**下：原学期只留下那条
/// 不及格，教务再把及格那条登记到新学期的成绩单上。只按 [collapseScoreEntries]
/// 在学期内合并，同一门课就会被当成两门——"原学期一门没过的课"加"新学期一门
/// 过了的课"，学分累加两次、「未通过」也多算一门。
///
/// 累计口径（选课情况汇总、成绩页顶部的累计学分 / 均分 / GPA）必须用这个
/// 函数：代表条目取折算分最高的那条，[ScoreEntry.recordCount] 汇总整门课的
/// 记录条数，因此一门课永远只算一次学分、一次通过。
///
/// 同分时保留先出现的那条（教务按 `序号` 升序返回，即先修读的那次）；全部
/// 折算不出来（缺考、缓考）时同样保留先出现的那条。
List<ScoreEntry> collapseScoreEntriesByCourse(Iterable<ScoreEntry> entries) {
  final byCourse = <String, List<ScoreEntry>>{};
  for (final entry in entries) {
    byCourse.putIfAbsent(entry.courseKey, () => <ScoreEntry>[]).add(entry);
  }
  return [for (final group in byCourse.values) _courseRepresentative(group)];
}

ScoreEntry _courseRepresentative(List<ScoreEntry> group) {
  // 先按学期合并正考 / 补考 / 重修，再在学期之间挑最高分：同学期考三次与
  // 跨学期重修因此共用同一套比较规则。
  final best = highestScoreEntry(collapseScoreEntries(group));
  return group.length == 1 ? best : best.withRecordCount(group.length);
}

/// 成绩文本是否代表通过（>= 60 或明确的合格等级）。
bool isPassedScore(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return false;
  }
  final numeric = parseScoreNumber(trimmed);
  if (numeric != null) {
    return numeric >= 60;
  }
  // 少数课程只给「合格 / 通过」，`parseScoreNumber` 不认识这两种文本，
  // 但它们在语义上就是通过。
  return trimmed == '合格' || trimmed == '通过';
}

/// 学期名的先后比较，**降序**语义：负数表示 [left] 比 [right] 更晚。
///
/// 本科用 `2024-2025-1`，研究生用 `第 1 学期`；同一种格式按数值比较，
/// 解析不出来时退回字符串比较，保证排序稳定。
int compareSemesterNames(String left, String right) {
  final graduateLeft = RegExp(r'^第\s*(\d+)\s*学期$').firstMatch(left.trim());
  final graduateRight = RegExp(r'^第\s*(\d+)\s*学期$').firstMatch(right.trim());
  if (graduateLeft != null || graduateRight != null) {
    final leftValue = graduateLeft == null
        ? 0
        : int.tryParse(graduateLeft.group(1)!) ?? 0;
    final rightValue = graduateRight == null
        ? 0
        : int.tryParse(graduateRight.group(1)!) ?? 0;
    if (leftValue != rightValue) {
      return rightValue.compareTo(leftValue);
    }
    return right.compareTo(left);
  }

  final leftParts = left.split('-').map(int.tryParse).toList();
  final rightParts = right.split('-').map(int.tryParse).toList();
  for (var i = 0; i < 3; i++) {
    final leftValue = i < leftParts.length ? (leftParts[i] ?? 0) : 0;
    final rightValue = i < rightParts.length ? (rightParts[i] ?? 0) : 0;
    if (leftValue != rightValue) {
      return rightValue.compareTo(leftValue);
    }
  }
  return right.compareTo(left);
}

/// 这门课**后来重修通过**的那条记录，没有就返回 null。
///
/// 教务把重修成绩挂在重修所在学期，原学期只留那条不及格；成绩页按学期分组
/// 显示时，用户只会看到原学期红着的那行，误以为教务没登记通过。界面据此在
/// 那行标注「已重修通过」，把后补的成绩说出来。
///
/// 同一门课挂过两次、只通过一次时取**最早**的那次通过（后补的记录通常只有
/// 一条，早的那条更接近"哪学期修完的"）。
ScoreEntry? findLaterPassedAttempt(Iterable<ScoreEntry> all, ScoreEntry entry) {
  if (isPassedScore(entry.score)) {
    return null;
  }
  ScoreEntry? earliest;
  for (final other in all) {
    if (other.courseKey != entry.courseKey) {
      continue;
    }
    if (!isPassedScore(other.score)) {
      continue;
    }
    // compareSemesterNames 是降序语义：负数才是"更晚"。
    if (compareSemesterNames(other.semester, entry.semester) >= 0) {
      continue;
    }
    if (earliest == null ||
        compareSemesterNames(other.semester, earliest.semester) > 0) {
      earliest = other;
    }
  }
  return earliest;
}

/// 这条**及格**记录是不是跨学期重修得来的（更早的学期里挂过）。
///
/// 教务成绩表没有「重修」标记列（`成绩标识` 恒为空），只能按同一门课的历史
/// 推：之前挂过、现在过了，就是重修。界面用它给后补的那条打个「重修」。
bool isRetakePass(Iterable<ScoreEntry> all, ScoreEntry entry) {
  if (!isPassedScore(entry.score)) {
    return false;
  }
  for (final other in all) {
    if (other.courseKey != entry.courseKey) {
      continue;
    }
    if (isPassedScore(other.score)) {
      continue;
    }
    // 正数才是"更早"。
    if (compareSemesterNames(other.semester, entry.semester) <= 0) {
      continue;
    }
    return true;
  }
  return false;
}
