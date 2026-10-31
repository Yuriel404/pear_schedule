import '../models/course_block_data.dart';

/// 学期报告里的一项指标。
class ReportMetric {
  const ReportMetric({
    required this.label,
    required this.value,
    required this.detail,
    required this.stars,
  });

  final String label;
  final String value;

  /// 该维度的吐槽，由分数档决定。
  final String detail;

  /// 0–5 星，用于分享卡片的星级展示。
  final int stars;
}

/// 学期报告：全部由本地课表推算，不发请求、不涉及成绩。
///
/// 评级是**规则**而非模型生成的：同一份课表永远得到同一个等级，用户才会
/// 信任；文案则按「最突出的维度 + 分档」组合，避免千篇一律。
class SemesterReport {
  const SemesterReport({
    required this.courseCount,
    required this.totalSessions,
    required this.earlySessions,
    required this.maxChain,
    required this.crossBuildingCount,
    required this.weekendSessions,
    required this.weekendCourseNames,
    required this.busiestDayName,
    required this.busiestDaySessions,
    required this.favoriteRoom,
    required this.favoriteRoomVisits,
    required this.weekCount,
    required this.metrics,
    required this.score,
    required this.grade,
    required this.gradeAlias,
    required this.comment,
  });

  final int courseCount;

  /// 按周展开后的总课节数。
  final int totalSessions;

  /// 第 1 节的次数（按周展开）。
  final int earlySessions;

  /// 单日最长连堂节数。
  final int maxChain;

  /// 同一天里连续两节课换楼的次数。
  final int crossBuildingCount;

  final int weekendSessions;

  /// 被统计为周末课的课程名，用于让用户核对（当前周看不到不代表整学期没有）。
  final List<String> weekendCourseNames;

  final String busiestDayName;
  final int busiestDaySessions;
  final String favoriteRoom;
  final int favoriteRoomVisits;
  final int weekCount;
  final List<ReportMetric> metrics;

  /// 总分：四维合计（0–12）折算到 0–100。
  final int score;

  final String grade;

  /// 等级别名，例如 S 对应「天谴开局」。
  final String gradeAlias;

  final String comment;

  /// 0–3 分折算成 0–5 星：1→2、2→3、3→5。
  static int starsOf(int score) => (score * 5 / 3).round();

  bool get isEmpty => totalSessions == 0;

  static const _dayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  /// 从课表推算。忽略没有周次的课（教务没给周次时无法展开）。
  factory SemesterReport.fromCourses(List<CourseBlockData> courses) {
    if (courses.isEmpty) {
      return SemesterReport.empty();
    }

    var totalSessions = 0;
    var earlySessions = 0;
    var weekendSessions = 0;
    var maxChain = 0;
    var maxWeek = 0;
    final roomVisits = <String, int>{};
    final daySessions = List<int>.filled(7, 0);
    final dayBlocks = <int, List<CourseBlockData>>{};
    final weekendCourses = <String>[];

    for (final course in courses) {
      final weeks = course.activeWeeks.isEmpty ? 1 : course.activeWeeks.length;
      final sessions = course.sectionCount * weeks;
      totalSessions += sessions;

      if (course.startSection <= 0) earlySessions += weeks;
      if (course.dayIndex >= 5) {
        weekendSessions += sessions;
        final name = course.title.trim();
        if (name.isNotEmpty && !weekendCourses.contains(name)) {
          weekendCourses.add(name);
        }
      }
      if (course.sectionCount > maxChain) maxChain = course.sectionCount;

      final day = course.dayIndex.clamp(0, 6);
      daySessions[day] += sessions;
      dayBlocks.putIfAbsent(day, () => []).add(course);

      final room = course.location.trim();
      if (room.isNotEmpty) {
        roomVisits[room] = (roomVisits[room] ?? 0) + sessions;
      }
      for (final week in course.activeWeeks) {
        if (week > maxWeek) maxWeek = week;
      }
    }

    // 跨楼：同一天内按节次排序，相邻两门课不在同一地点就记一次。
    var crossBuilding = 0;
    for (final blocks in dayBlocks.values) {
      final sorted = [...blocks]
        ..sort((a, b) => a.startSection.compareTo(b.startSection));
      for (var i = 1; i < sorted.length; i += 1) {
        final previous = sorted[i - 1].location.trim();
        final current = sorted[i].location.trim();
        if (previous.isNotEmpty && current.isNotEmpty && previous != current) {
          crossBuilding += 1;
        }
      }
    }

    var busiestDay = 0;
    for (var i = 1; i < daySessions.length; i += 1) {
      if (daySessions[i] > daySessions[busiestDay]) busiestDay = i;
    }

    final favoriteEntry = roomVisits.entries.isEmpty
        ? null
        : (roomVisits.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value))).first;

    final earlyScore = _score(earlySessions, 10, 5, 1);
    final chainScore = _score(maxChain, 9, 7, 5);
    final crossScore = _score(crossBuilding, 15, 8, 3);
    final weekendScore = _score(weekendSessions, 4, 2, 1);
    final total = earlyScore + chainScore + crossScore + weekendScore;

    final grade = switch (total) {
      >= 9 => 'S',
      >= 6 => 'A',
      >= 3 => 'B',
      _ => 'C',
    };
    final gradeAlias = switch (grade) {
      'S' => '天谴开局',
      'A' => '高压模式',
      'B' => '正常难度',
      _ => '养生局',
    };

    // 谁最突出，就用谁的口径吐槽。
    final strongest = [
      (score: earlyScore, detail: _earlyDetail(earlyScore, earlySessions)),
      (score: chainScore, detail: _chainDetail(chainScore, maxChain)),
      (score: crossScore, detail: _crossDetail(crossScore, crossBuilding)),
      (score: weekendScore, detail: _weekendDetail(weekendScore, weekendSessions)),
    ]..sort((a, b) => b.score.compareTo(a.score));

    final comment = strongest.first.score == 0
        ? '这学期课表很轻松，几乎没有连轴转的时候。'
        : strongest.first.detail;

    final metrics = [
      ReportMetric(
        label: '早八',
        value: '$earlySessions 次',
        detail: _earlyDetail(earlyScore, earlySessions),
        stars: starsOf(earlyScore),
      ),
      ReportMetric(
        label: '最长连堂',
        value: '$maxChain 节',
        detail: _chainDetail(chainScore, maxChain),
        stars: starsOf(chainScore),
      ),
      ReportMetric(
        label: '跨楼',
        value: '$crossBuilding 次',
        detail: _crossDetail(crossScore, crossBuilding),
        stars: starsOf(crossScore),
      ),
      ReportMetric(
        label: '周末课',
        value: '$weekendSessions 节',
        detail: _weekendDetail(weekendScore, weekendSessions),
        stars: starsOf(weekendScore),
      ),
    ];

    return SemesterReport(
      courseCount: courses.length,
      totalSessions: totalSessions,
      earlySessions: earlySessions,
      maxChain: maxChain,
      crossBuildingCount: crossBuilding,
      weekendSessions: weekendSessions,
      weekendCourseNames: weekendCourses,
      busiestDayName: _dayNames[busiestDay],
      busiestDaySessions: daySessions[busiestDay],
      favoriteRoom: favoriteEntry?.key ?? '暂无',
      favoriteRoomVisits: favoriteEntry?.value ?? 0,
      weekCount: maxWeek == 0 ? 1 : maxWeek,
      metrics: metrics,
      score: (total / 12 * 100).round(),
      grade: grade,
      gradeAlias: gradeAlias,
      comment: comment,
    );
  }

  factory SemesterReport.empty() {
    return const SemesterReport(
      courseCount: 0,
      totalSessions: 0,
      earlySessions: 0,
      maxChain: 0,
      crossBuildingCount: 0,
      weekendSessions: 0,
      weekendCourseNames: [],
      busiestDayName: '—',
      busiestDaySessions: 0,
      favoriteRoom: '暂无',
      favoriteRoomVisits: 0,
      weekCount: 0,
      metrics: [],
      score: 0,
      grade: 'C',
      gradeAlias: '养生局',
      comment: '还没有课表数据，先同步一次课表再来看看。',
    );
  }

  /// 三维分档：达到 high 记 3、mid 记 2、low 记 1，否则 0。
  static int _score(int value, int high, int mid, int low) {
    if (value >= high) return 3;
    if (value >= mid) return 2;
    if (value >= low) return 1;
    return 0;
  }

  static String _earlyDetail(int score, int count) {
    return switch (score) {
      3 => '早八 $count 次，你不是在早起，是在修行。',
      2 => '早八 $count 次，作息已经被课程表接管。',
      1 => '偶尔一次早八，还算人类作息。',
      _ => '一次早八都没有，这学期睡得很饱。',
    };
  }

  static String _chainDetail(int score, int chain) {
    return switch (score) {
      3 => '最长连堂 $chain 节，建议直接把宿舍搬到教学楼。',
      2 => '单日最长 $chain 节，中间记得起来走动。',
      1 => '连着的课不多，节奏还算舒服。',
      _ => '没有连堂，课间足够跑去买杯咖啡。',
    };
  }

  static String _crossDetail(int score, int count) {
    return switch (score) {
      3 => '换楼 $count 次，你的课间不是课间，是越野。',
      2 => '换楼 $count 次，路上时间要算进日程。',
      1 => '偶尔换楼，影响不大。',
      _ => '几乎不用换楼，省下的时间都是自己的。',
    };
  }

  static String _weekendDetail(int score, int count) {
    return switch (score) {
      3 => '周末还有 $count 节课，周末对你来说只是传说。',
      2 => '周末 $count 节课，休息日要掐着点过。',
      1 => '偶尔一节周末课，忍忍就过去了。',
      _ => '周末完全自由，这点值得庆祝。',
    };
  }
}
