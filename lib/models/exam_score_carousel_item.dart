import 'exam_entry.dart';
import 'score_entry.dart';

/// 应用中心轮播里的一条「新增」提示：新增考试安排或新增成绩。
///
/// 轮播的文案在这里统一生成，应用中心与桌面等其它入口共用同一份数据，
/// 不各自拼字符串。
enum ExamScoreCarouselKind { exam, score }

class ExamScoreCarouselItem {
  const ExamScoreCarouselItem._({
    required this.kind,
    required this.key,
    required this.courseCode,
    required this.courseName,
    required this.detail,
    required this.exams,
    required this.scores,
  });

  factory ExamScoreCarouselItem.fromExam(ExamEntry exam) {
    return ExamScoreCarouselItem._(
      kind: ExamScoreCarouselKind.exam,
      key: [
        'exam',
        exam.courseCode,
        exam.courseName,
        exam.examTime,
        exam.examRoom,
      ].join('|'),
      courseCode: exam.courseCode,
      courseName: exam.title,
      detail: _examDetail(exam),
      exams: [exam],
      scores: const [],
    );
  }

  factory ExamScoreCarouselItem.fromScore(ScoreEntry score) {
    final scoreText = score.score.trim();
    return ExamScoreCarouselItem._(
      kind: ExamScoreCarouselKind.score,
      key: [
        'score',
        score.semester,
        score.courseCode,
        score.courseName,
        scoreText,
        score.scoreFlag.trim(),
        score.totalHours.trim(),
      ].join('|'),
      courseCode: score.courseCode,
      courseName: score.title,
      detail: scoreText.isEmpty ? '' : scoreText,
      exams: const [],
      scores: [score],
    );
  }

  final ExamScoreCarouselKind kind;

  /// 去重用的稳定 key：同一场考试 / 同一条成绩不会被重复展示。
  final String key;

  final String courseCode;

  /// 课程名（考试为考试标题）。
  final String courseName;

  /// 附在课程名后的简短信息：考试是时间地点，成绩是分数。
  final String detail;

  /// 这条轮播对应的原始记录：点击后据此登记「已展示」。
  final List<ExamEntry> exams;
  final List<ScoreEntry> scores;

  bool get isExam => kind == ExamScoreCarouselKind.exam;

  /// 课程名后是否有可直接展示的简短信息。
  bool get hasDetail => detail.isNotEmpty;

  /// 轮播第一行的类型名。
  String get typeLabel => isExam ? '考试通知' : '成绩提醒';

  /// 轮播第二、三行的内容：课程名 + 时间地点或分数，按行拆开。
  List<String> get contentLines => [
    courseName,
    if (hasDetail) detail,
  ];

  static String _examDetail(ExamEntry exam) {
    return [
      if (exam.examRoom.isNotEmpty) exam.examRoom,
      if (exam.examTime.isNotEmpty) exam.examTime,
    ].join(' ');
  }
}
