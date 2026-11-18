import '../data/schedule_data.dart';
import '../models/course_block_data.dart';

/// 报告的六个「受苦」维度。
///
/// 每一项都从课表直接可算，不需要联网、不涉及成绩；顺序即界面与海报里的
/// 展示顺序，改动顺序会改变「最强项」的判定优先级（同分时靠前者胜出）。
enum ReportAxis { early, chain, cross, weekend, evening, gap }

/// 维度分档的等级别名，避免界面上出现「3 分 / 2 分」这种抽象数字。
const _levelLabels = ['无', '轻微', '明显', '重度'];

/// 学期报告里的一个维度。
class ReportMetric {
  const ReportMetric({
    required this.axis,
    required this.label,
    required this.value,
    required this.unit,
    required this.level,
    required this.stars,
    required this.head,
    required this.detail,
  });

  final ReportAxis axis;

  /// 维度名，例如「早八」。
  final String label;

  /// 数值本体（不带单位），例如 `12`。
  final String value;

  /// 单位，例如 `次`。
  final String unit;

  /// 0–3 的档位。
  final int level;

  /// 0–5 星，用于海报与条形的视觉强度。
  final int stars;

  /// 短语，例如「早八 12 次」，用于拼接总评。
  final String head;

  /// 整句吐槽，随档位变化。
  final String detail;

  String get levelLabel => _levelLabels[level.clamp(0, 3)];

  /// 数值 + 单位，例如 `12 次`。
  String get displayValue => unit.isEmpty ? value : '$value $unit';
}

/// 徽章：满足条件才出现，用来让「同一分数、不同课表」也能看出差别。
class ReportBadge {
  const ReportBadge({
    required this.icon,
    required this.name,
    required this.detail,
  });

  final ReportBadgeIcon icon;
  final String name;
  final String detail;
}

/// 徽章图标种类。service 层不引入 Flutter，图标映射放在界面里做。
enum ReportBadgeIcon {
  alarm,
  link,
  stairs,
  calendar,
  moon,
  coffee,
  seat,
  bolt,
  cake,
  sword,
}

/// 数字冷知识：一条「把课表换算成人能懂的量」。
class ReportFact {
  const ReportFact({
    required this.label,
    required this.value,
    required this.note,
  });

  final String label;
  final String value;
  final String note;
}

/// 报告结尾的一句话。不是建议——学生比谁都懂怎么排课，这里只讲关心的话。
class ReportCare {
  const ReportCare({required this.title, required this.body});

  final String title;
  final String body;
}

/// 教室（据点）统计。
class RoomStat {
  const RoomStat({
    required this.room,
    required this.sessions,
    required this.share,
  });

  final String room;
  final int sessions;

  /// 占总课节的比例，0–1。
  final double share;
}

/// 课程构成里的一类。
class CategoryStat {
  const CategoryStat({
    required this.name,
    required this.sessions,
    required this.share,
  });

  final String name;
  final int sessions;
  final double share;
}

/// 某一周的课节数。
class WeeklyLoad {
  const WeeklyLoad({required this.week, required this.sessions});

  final int week;
  final int sessions;
}

/// 某一天的课节数（周一 → 周日，恒为 7 项）。
class DayLoad {
  const DayLoad({
    required this.name,
    required this.sessions,
    required this.isWeekend,
  });

  final String name;
  final int sessions;
  final bool isWeekend;
}

/// 学期报告：全部由本地课表推算，不发请求、不涉及成绩。
///
/// 评级是**规则**而非模型生成的：同一份课表永远得到同一个等级，用户才会
/// 信任；文案则按「最突出的两个维度 + 分档 + 等级」组合，避免千篇一律。
class SemesterReport {
  const SemesterReport({
    required this.courseCount,
    required this.teacherCount,
    required this.totalSessions,
    required this.totalMinutes,
    required this.weekCount,
    required this.activeDayCount,
    required this.emptyWeekdayNames,
    required this.dayLoad,
    required this.earlySessions,
    required this.earlyDayNames,
    required this.eveningSessions,
    required this.maxChain,
    required this.chainTimes,
    required this.crossBuildingCount,
    required this.weekendSessions,
    required this.weekendCourseNames,
    required this.gapCount,
    required this.maxGapMinutes,
    required this.busiestDayName,
    required this.busiestDaySessions,
    required this.lightestDayName,
    required this.lightestDaySessions,
    required this.favoriteRoom,
    required this.favoriteRoomVisits,
    required this.topRooms,
    required this.buildingCount,
    required this.earliestStartText,
    required this.latestEndText,
    required this.peakSectionText,
    required this.morningSessions,
    required this.afternoonSessions,
    required this.nightSessions,
    required this.weeklyLoad,
    required this.busiestWeek,
    required this.busiestWeekSessions,
    required this.lightestWeek,
    required this.lightestWeekSessions,
    required this.categories,
    required this.metrics,
    required this.badges,
    required this.facts,
    required this.care,
    required this.score,
    required this.grade,
    required this.gradeAlias,
    required this.title,
    required this.titleNote,
    required this.comment,
  });

  final int courseCount;
  final int teacherCount;

  /// 按周展开后的总课节数。
  final int totalSessions;

  /// 按周展开后的总分钟数（按真实上下课时刻累计）。
  final int totalMinutes;

  final int weekCount;

  /// 一周里有几天要上课（1–7）。
  final int activeDayCount;

  /// 工作日里完全没课的那几天（周末不算「没课」，它是默认休息）。
  final List<String> emptyWeekdayNames;

  /// 周一到周日各自的课节数，恒为 7 项，用于「一周的节奏」柱状图。
  final List<DayLoad> dayLoad;

  /// 第 1 节的次数（按周展开）。
  final int earlySessions;

  /// 有早八的那几天。
  final List<String> earlyDayNames;

  /// 晚课节数（19:00 及以后开始的课，按周展开）。
  final int eveningSessions;

  /// 单日最长连堂节数。
  final int maxChain;

  /// 连堂 ≥ 3 节的情况出现了几次（按天 × 周计）。
  final int chainTimes;

  /// 同一天里连续两节课换楼的次数。
  final int crossBuildingCount;

  final int weekendSessions;

  /// 被统计为周末课的课程名，用于让用户核对（当前周看不到不代表整学期没有）。
  final List<String> weekendCourseNames;

  /// 单日内相邻两节课间隔 ≥ 2 小时的次数（学期累计，按周展开）。
  final int gapCount;

  /// 单日最长空档（分钟）。
  final int maxGapMinutes;

  final String busiestDayName;
  final int busiestDaySessions;
  final String lightestDayName;
  final int lightestDaySessions;

  final String favoriteRoom;
  final int favoriteRoomVisits;

  /// 出勤最多的三个地点，用于「据点」条形图。
  final List<RoomStat> topRooms;

  /// 去重后的楼栋数（按地点前缀粗分）。
  final int buildingCount;

  final String earliestStartText;
  final String latestEndText;

  /// 最常上课的节次，例如「第 3 节」。
  final String peakSectionText;

  final int morningSessions;
  final int afternoonSessions;
  final int nightSessions;

  /// 每周课节数（第 1 周 → 最后一周，空周记 0）。
  final List<WeeklyLoad> weeklyLoad;
  final int busiestWeek;
  final int busiestWeekSessions;
  final int lightestWeek;
  final int lightestWeekSessions;

  final List<CategoryStat> categories;
  final List<ReportMetric> metrics;
  final List<ReportBadge> badges;
  final List<ReportFact> facts;
  /// 结尾的关心话（不是建议）。
  final List<ReportCare> care;

  /// 总分：六维合计（0–18）折算到 0–100。
  final int score;

  final String grade;

  /// 等级别名，例如 S 对应「天谴开局」。
  final String gradeAlias;

  /// 称号，由最突出的维度（或某项特殊条件）决定，例如「早八特困生」。
  final String title;

  /// 称号的一句话解释，避免只看到一个梗却不知道为什么。
  final String titleNote;

  final String comment;

  /// 0–3 分折算成 0–5 星：1→2、2→3、3→5。
  static int starsOf(int score) => (score * 5 / 3).round();

  bool get isEmpty => totalSessions == 0;

  /// 总学时（小时，一位小数）。
  String get totalHoursText =>
      (totalMinutes / 60).toStringAsFixed(totalMinutes % 60 == 0 ? 0 : 1);

  /// 六维档位合计（0–18），界面上用来显示「共 x/18」。
  int get levelTotal =>
      metrics.fold(0, (sum, metric) => sum + metric.level);

  static const _dayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  /// 节次起止时刻（距零点分钟）。与 `schedule_data.dart` 的展示时间同源，
  /// 换成解析是为了能算时长；`网课` 那一项不是时刻，单独处理。
  static final List<int> _sectionStarts =
      scheduleTimes.map(_minuteOf).whereType<int>().toList();

  static final List<int> _sectionEnds =
      scheduleEndTimes.map(_minuteOf).whereType<int>().toList();

  static int? _minuteOf(String text) {
    final parts = text.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    return hour * 60 + minute;
  }

  /// 某门课（某个周次）的真实起止分钟；拿不到时刻时返回 null。
  static ({int start, int end})? _clockOf(CourseBlockData course) {
    final startIndex = course.startSection;
    final endIndex = course.startSection + course.sectionCount - 1;
    if (startIndex < 0 ||
        endIndex >= _sectionStarts.length ||
        endIndex >= _sectionEnds.length) {
      return null;
    }
    return (start: _sectionStarts[startIndex], end: _sectionEnds[endIndex]);
  }

  static String _hm(int minute) {
    final hour = (minute ~/ 60).toString().padLeft(2, '0');
    final rest = (minute % 60).toString().padLeft(2, '0');
    return '$hour:$rest';
  }

  /// 课程构成分类的关键词表，**顺序即优先级**（先命中先归类）。
  static const _categoryRules = <(String, List<String>)>[
    ('实验', ['实验', '上机', '实训']),
    ('实习', ['实习', '实践', '见习']),
    ('设计', ['设计', '课程论文', '大作业']),
    ('体育', ['体育', '健美操', '瑜伽', '田径', '球']),
    ('外语', ['英语', '外语', '日语', '德语', '法语']),
    ('数理', ['数学', '高数', '线代', '线性代数', '概率', '统计', '物理', '化学']),
    ('思政', ['思想政治', '马克思', '毛泽东', '近代史', '形势与政策', '习近平', '军事理论']),
    ('信息', ['程序', '计算机', '数据', '算法', '软件', '网络', '人工智能', '信息']),
  ];

  /// 从课表推算。忽略没有周次的课（教务没给周次时无法展开）。
  factory SemesterReport.fromCourses(List<CourseBlockData> courses) {
    if (courses.isEmpty) {
      return SemesterReport.empty();
    }

    var totalSessions = 0;
    var totalMinutes = 0;
    var earlySessions = 0;
    var eveningSessions = 0;
    var morningSessions = 0;
    var afternoonSessions = 0;
    var nightSessions = 0;
    var weekendSessions = 0;
    var maxChain = 0;
    var chainTimes = 0;
    var maxWeek = 0;
    var earliestStart = 24 * 60;
    var latestEnd = 0;
    final roomVisits = <String, int>{};
    final daySessions = List<int>.filled(7, 0);
    final dayBlocks = <int, List<CourseBlockData>>{};
    final weekendCourses = <String>[];
    final earlyDays = <String>{};
    final buildings = <String>{};
    final teachers = <String>{};
    final sectionHistogram = List<int>.filled(13, 0);
    final categorySessions = <String, int>{};
    final weekSessions = <int, int>{};

    for (final course in courses) {
      final weeks = course.activeWeeks.isEmpty ? 1 : course.activeWeeks.length;
      final perWeek = course.sectionCount;
      final sessions = perWeek * weeks;
      totalSessions += sessions;

      final day = course.dayIndex.clamp(0, 6);
      daySessions[day] += sessions;
      dayBlocks.putIfAbsent(day, () => []).add(course);

      // 早八：08:00 开始（第 1 节）。
      if (course.startSection <= 0) {
        earlySessions += weeks;
        earlyDays.add(_dayNames[day]);
      }

      // 晚课：19:00 及以后开始。
      if (course.startSection >= 10) {
        eveningSessions += sessions;
      }

      // 时段分布按「每个小节落在哪个时段」算，一节算一格。
      for (var i = 0; i < perWeek; i += 1) {
        final section = course.startSection + i;
        if (section >= 0 && section < sectionHistogram.length) {
          sectionHistogram[section] += weeks;
        }
        if (section < 5) {
          morningSessions += weeks;
        } else if (section < 10) {
          afternoonSessions += weeks;
        } else {
          nightSessions += weeks;
        }
      }

      if (day >= 5) {
        weekendSessions += sessions;
        final name = course.title.trim();
        if (name.isNotEmpty && !weekendCourses.contains(name)) {
          weekendCourses.add(name);
        }
      }

      if (perWeek > maxChain) maxChain = perWeek;
      if (perWeek >= 3) chainTimes += weeks;

      final room = course.location.trim();
      if (room.isNotEmpty) {
        roomVisits[room] = (roomVisits[room] ?? 0) + sessions;
        buildings.add(_buildingOf(room));
      }

      final teacher = course.teacher.trim();
      if (teacher.isNotEmpty) teachers.add(teacher);

      // 课程构成：按课名归类，同一门课只记一次课节数。
      final category = _categoryOf(course.title);
      categorySessions[category] =
          (categorySessions[category] ?? 0) + sessions;

      final clock = _clockOf(course);
      if (clock != null) {
        totalMinutes += (clock.end - clock.start) * weeks;
        if (clock.start < earliestStart) earliestStart = clock.start;
        if (clock.end > latestEnd) latestEnd = clock.end;
      } else {
        // 拿不到时刻（网课 / 节次越界）按每节 45 分钟估，不让总学时凭空少一截。
        totalMinutes += 45 * sessions;
      }

      for (final week in course.activeWeeks) {
        if (week > maxWeek) maxWeek = week;
        weekSessions[week] = (weekSessions[week] ?? 0) + perWeek;
      }
    }

    // 跨楼与空档：同一天内按起始时间排序后逐对比较。
    var crossBuilding = 0;
    var gapCount = 0;
    var maxGapMinutes = 0;
    for (final blocks in dayBlocks.values) {
      final sorted = [...blocks]..sort((a, b) {
          final left = _clockOf(a)?.start ?? a.startSection * 50;
          final right = _clockOf(b)?.start ?? b.startSection * 50;
          return left.compareTo(right);
        });
      for (var i = 1; i < sorted.length; i += 1) {
        final previous = sorted[i - 1];
        final current = sorted[i];
        final before = previous.location.trim();
        final after = current.location.trim();
        if (before.isNotEmpty && after.isNotEmpty && before != after) {
          crossBuilding += 1;
        }

        final previousClock = _clockOf(previous);
        final currentClock = _clockOf(current);
        if (previousClock == null || currentClock == null) continue;
        final gap = currentClock.start - previousClock.end;
        if (gap <= 0) continue;
        if (gap > maxGapMinutes) maxGapMinutes = gap;
        if (gap >= 120) {
          // 空档按两门课重叠周次的次数累计，单周课不会算成整学期都空着。
          gapCount += _overlapWeeks(previous, current);
        }
      }
    }

    var busiestDay = 0;
    var lightestDay = 0;
    for (var i = 1; i < daySessions.length; i += 1) {
      if (daySessions[i] > daySessions[busiestDay]) busiestDay = i;
      if (daySessions[i] < daySessions[lightestDay]) lightestDay = i;
    }

    final emptyWeekdays = <String>[
      for (var i = 0; i < 5; i += 1)
        if (daySessions[i] == 0) _dayNames[i],
    ];

    final sortedRooms = roomVisits.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final favoriteEntry = sortedRooms.isEmpty ? null : sortedRooms.first;
    final topRooms = <RoomStat>[
      for (final entry in sortedRooms.take(3))
        RoomStat(
          room: entry.key,
          sessions: entry.value,
          share: totalSessions == 0 ? 0 : entry.value / totalSessions,
        ),
    ];

    final sortedCategories = categorySessions.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final categories = <CategoryStat>[
      for (final entry in sortedCategories)
        CategoryStat(
          name: entry.key,
          sessions: entry.value,
          share: totalSessions == 0 ? 0 : entry.value / totalSessions,
        ),
    ];

    final weeklyLoad = <WeeklyLoad>[
      for (var week = 1; week <= (maxWeek == 0 ? 1 : maxWeek); week += 1)
        WeeklyLoad(week: week, sessions: weekSessions[week] ?? 0),
    ];
    var busiestWeek = 1;
    var lightestWeek = 1;
    var busiestWeekSessions = 0;
    var lightestWeekSessions = 1 << 20;
    for (final point in weeklyLoad) {
      if (point.sessions > busiestWeekSessions) {
        busiestWeek = point.week;
        busiestWeekSessions = point.sessions;
      }
      if (point.sessions < lightestWeekSessions) {
        lightestWeek = point.week;
        lightestWeekSessions = point.sessions;
      }
    }

    final peakSection = sectionHistogram.indexOf(
      sectionHistogram.reduce((a, b) => a > b ? a : b),
    );

    final earlyScore = _score(earlySessions, 10, 5, 1);
    final chainScore = _score(maxChain, 9, 7, 5);
    final crossScore = _score(crossBuilding, 15, 8, 3);
    final weekendScore = _score(weekendSessions, 4, 2, 1);
    final eveningScore = _score(eveningSessions, 8, 4, 1);
    final gapScore = _score(gapCount, 6, 3, 1);
    final total =
        earlyScore + chainScore + crossScore + weekendScore + eveningScore +
        gapScore;

    final grade = switch (total) {
      >= 14 => 'S',
      >= 10 => 'A',
      >= 5 => 'B',
      _ => 'C',
    };
    final gradeAlias = switch (grade) {
      'S' => '极限模式',
      'A' => '高压模式',
      'B' => '正常难度',
      _ => '养生局',
    };

    final metrics = <ReportMetric>[
      ReportMetric(
        axis: ReportAxis.early,
        label: '早八',
        value: '$earlySessions',
        unit: '次',
        level: earlyScore,
        stars: starsOf(earlyScore),
        head: '早八 $earlySessions 次',
        detail: _earlyDetail(earlyScore, earlySessions),
      ),
      ReportMetric(
        axis: ReportAxis.chain,
        label: '连堂',
        value: '$maxChain',
        unit: '节',
        level: chainScore,
        stars: starsOf(chainScore),
        head: '最长连堂 $maxChain 节',
        detail: _chainDetail(chainScore, maxChain, chainTimes),
      ),
      ReportMetric(
        axis: ReportAxis.cross,
        label: '跨楼',
        value: '$crossBuilding',
        unit: '次',
        level: crossScore,
        stars: starsOf(crossScore),
        head: '跨楼 $crossBuilding 次',
        detail: _crossDetail(crossScore, crossBuilding),
      ),
      ReportMetric(
        axis: ReportAxis.weekend,
        label: '周末课',
        value: '$weekendSessions',
        unit: '节',
        level: weekendScore,
        stars: starsOf(weekendScore),
        head: '周末 $weekendSessions 节课',
        detail: _weekendDetail(weekendScore, weekendSessions),
      ),
      ReportMetric(
        axis: ReportAxis.evening,
        label: '晚课',
        value: '$eveningSessions',
        unit: '节',
        level: eveningScore,
        stars: starsOf(eveningScore),
        head: '晚课 $eveningSessions 节',
        detail: _eveningDetail(eveningScore, eveningSessions),
      ),
      ReportMetric(
        axis: ReportAxis.gap,
        label: '空窗',
        value: '$gapCount',
        unit: '次',
        level: gapScore,
        stars: starsOf(gapScore),
        head: '长空窗 $gapCount 次',
        detail: _gapDetail(gapScore, gapCount, maxGapMinutes),
      ),
    ];

    final ranked = [...metrics]
      ..sort((a, b) => b.level.compareTo(a.level));

    final score = (total / 18 * 100).round();
    final activeDays = daySessions.where((value) => value > 0).length;
    final favoriteShare = topRooms.isEmpty ? 0.0 : topRooms.first.share;
    final (title, titleNote) = _pickTitle(
      ranked: ranked,
      totalSessions: totalSessions,
      courseCount: courses.length,
      earlySessions: earlySessions,
      eveningSessions: eveningSessions,
      weekendSessions: weekendSessions,
      gapCount: gapCount,
      activeDayCount: activeDays,
      emptyWeekdays: emptyWeekdays,
      favoriteShare: favoriteShare,
      buildingCount: buildings.length,
      teacherCount: teachers.length,
      level: total,
    );
    final comment = _commentOf(ranked, grade);

    final hours = totalMinutes / 60;

    return SemesterReport(
      courseCount: courses.length,
      teacherCount: teachers.length,
      totalSessions: totalSessions,
      totalMinutes: totalMinutes,
      weekCount: maxWeek == 0 ? 1 : maxWeek,
      activeDayCount: activeDays,
      emptyWeekdayNames: emptyWeekdays,
      dayLoad: [
        for (var i = 0; i < 7; i += 1)
          DayLoad(
            name: _dayNames[i],
            sessions: daySessions[i],
            isWeekend: i >= 5,
          ),
      ],
      earlySessions: earlySessions,
      earlyDayNames: earlyDays.toList()
        ..sort((a, b) => _dayNames.indexOf(a).compareTo(_dayNames.indexOf(b))),
      eveningSessions: eveningSessions,
      maxChain: maxChain,
      chainTimes: chainTimes,
      crossBuildingCount: crossBuilding,
      weekendSessions: weekendSessions,
      weekendCourseNames: weekendCourses,
      gapCount: gapCount,
      maxGapMinutes: maxGapMinutes,
      busiestDayName: _dayNames[busiestDay],
      busiestDaySessions: daySessions[busiestDay],
      lightestDayName: _dayNames[lightestDay],
      lightestDaySessions: daySessions[lightestDay],
      favoriteRoom: favoriteEntry?.key ?? '暂无',
      favoriteRoomVisits: favoriteEntry?.value ?? 0,
      topRooms: topRooms,
      buildingCount: buildings.length,
      earliestStartText:
          earliestStart == 24 * 60 ? '—' : _hm(earliestStart),
      latestEndText: latestEnd == 0 ? '—' : _hm(latestEnd),
      peakSectionText: peakSection < 0 ? '—' : '第 ${peakSection + 1} 节',
      morningSessions: morningSessions,
      afternoonSessions: afternoonSessions,
      nightSessions: nightSessions,
      weeklyLoad: weeklyLoad,
      busiestWeek: busiestWeek,
      busiestWeekSessions: busiestWeekSessions,
      lightestWeek: lightestWeek,
      lightestWeekSessions: lightestWeekSessions,
      categories: categories,
      metrics: metrics,
      badges: _buildBadges(
        earlySessions: earlySessions,
        maxChain: maxChain,
        crossBuilding: crossBuilding,
        weekendSessions: weekendSessions,
        eveningSessions: eveningSessions,
        gapCount: gapCount,
        favoriteShare: topRooms.isEmpty ? 0 : topRooms.first.share,
        emptyWeekdays: emptyWeekdays,
        activeDayCount: daySessions.where((value) => value > 0).length,
        totalSessions: totalSessions,
        courseCount: courses.length,
        level: total,
      ),
      facts: _buildFacts(
        totalMinutes: totalMinutes,
        totalSessions: totalSessions,
        weekCount: maxWeek == 0 ? 1 : maxWeek,
        crossBuilding: crossBuilding,
        hours: hours,
      ),
      care: _buildCare(
        earlySessions: earlySessions,
        maxChain: maxChain,
        gapCount: gapCount,
        eveningSessions: eveningSessions,
        weekendSessions: weekendSessions,
      ),
      score: score,
      grade: grade,
      gradeAlias: gradeAlias,
      title: title,
      titleNote: titleNote,
      comment: comment,
    );
  }

  factory SemesterReport.empty() {
    return const SemesterReport(
      courseCount: 0,
      teacherCount: 0,
      totalSessions: 0,
      totalMinutes: 0,
      weekCount: 0,
      activeDayCount: 0,
      emptyWeekdayNames: [],
      dayLoad: [],
      earlySessions: 0,
      earlyDayNames: [],
      eveningSessions: 0,
      maxChain: 0,
      chainTimes: 0,
      crossBuildingCount: 0,
      weekendSessions: 0,
      weekendCourseNames: [],
      gapCount: 0,
      maxGapMinutes: 0,
      busiestDayName: '—',
      busiestDaySessions: 0,
      lightestDayName: '—',
      lightestDaySessions: 0,
      favoriteRoom: '暂无',
      favoriteRoomVisits: 0,
      topRooms: [],
      buildingCount: 0,
      earliestStartText: '—',
      latestEndText: '—',
      peakSectionText: '—',
      morningSessions: 0,
      afternoonSessions: 0,
      nightSessions: 0,
      weeklyLoad: [],
      busiestWeek: 0,
      busiestWeekSessions: 0,
      lightestWeek: 0,
      lightestWeekSessions: 0,
      categories: [],
      metrics: [],
      badges: [],
      facts: [],
      care: [
        ReportCare(
          title: '先同步一次课表',
          body: '报告全部由本地课表推算，登录教务同步后才有内容。',
        ),
      ],
      score: 0,
      grade: 'C',
      gradeAlias: '养生局',
      title: '待开学',
      titleNote: '课表还是空的，称号等有课了再发。',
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

  /// 地点前缀当楼栋：`教三-201` → `教三`，`第四教学楼402` → `第四教学楼`。
  static String _buildingOf(String room) {
    final dash = room.indexOf(RegExp(r'[-－—\s]'));
    if (dash > 0) return room.substring(0, dash);
    final match = RegExp(r'^(.+?楼)').firstMatch(room);
    if (match != null) return match.group(1)!;
    return room.length <= 4 ? room : room.substring(0, room.length - 3);
  }

  static String _categoryOf(String title) {
    for (final (name, keywords) in _categoryRules) {
      for (final keyword in keywords) {
        if (title.contains(keyword)) return name;
      }
    }
    return '专业课';
  }

  /// 两门课重叠的周数，用于把「同一天的空档」按实际发生次数累计。
  static int _overlapWeeks(CourseBlockData a, CourseBlockData b) {
    final left = a.activeWeeks.isEmpty ? const <int>[1] : a.activeWeeks;
    final right = b.activeWeeks.isEmpty ? const <int>[1] : b.activeWeeks;
    if (left.length > right.length) return _overlapWeeks(b, a);
    final rightSet = right.toSet();
    final count = left.where(rightSet.contains).length;
    return count == 0 ? 1 : count;
  }

  /// 称号池：按「维度 × 档位」分三档，每档 3–4 个候选。
  ///
  /// 全部是自嘲口径，不指向任何具体的人，也不用「学渣 / 废物 / 社畜」这类
  /// 贬义标签——报告会被截图转发，称号必须经得起被截图。
  static const _severeTitles = <ReportAxis, List<(String, String)>>{
    ReportAxis.early: [
      ('早八困难户', '整学期的闹钟都定在七点前，睡眠是分期付款的。'),
      ('晨光先行者', '别人还在梦里，你已经站在教学楼门口了。'),
      ('六点半的闹钟人', '起床时间和日出绑定，天不亮就得走。'),
      ('被窝叛逃者', '每天都要和被窝做一次诀别，动作已非常熟练。'),
    ],
    ReportAxis.chain: [
      ('连堂不倒翁', '一口气好几节不起身，教室里的椅子都记住你了。'),
      ('站桩大师', '连堂站得稳，下课才发现腿麻了。'),
      ('五节课马拉松', '从上午坐到中午，中途只和饮水机打过招呼。'),
      ('连坐挑战者', '把一整个上午填满，是一种需要练习的技能。'),
    ],
    ReportAxis.cross: [
      ('跨楼越野王', '课间不是在走路，是在赶一场场地越野。'),
      ('校园搬家队长', '每换一次教室都像搬一次家，书包越来越精简。'),
      ('步数榜首预定', '不用刻意运动，课表已经把一天的步数排满。'),
      ('转场艺术家', '十分钟内从这头到那头，路线早已烂熟于心。'),
    ],
    ReportAxis.weekend: [
      ('周末绝缘体', '周末这个词在你的学期里基本不成立。'),
      ('双休失踪人口', '别人的双休在朋友圈，你的在下一学期。'),
      ('周七日制学生', '一到日无缝衔接，日历上没有休息这一栏。'),
    ],
    ReportAxis.evening: [
      ('夜行生物', '天黑之后才是一天的主场，晚饭常常在路上解决。'),
      ('第九节之后的传说', '别人回宿舍的时段，你才刚翻开书。'),
      ('月光自习家', '晚课上完再自习，回宿舍的路灯都认得你。'),
    ],
    ReportAxis.gap: [
      ('空窗游牧民', '一天被切出好几段空档，哪里有空座就待在哪里。'),
      ('自习室游牧派', '两节课之间两小时，找座位成了每日任务。'),
      ('三段式一天', '上午一段、下午一段、晚上一段，中间全是等待。'),
    ],
  };

  static const _mildTitles = <ReportAxis, List<(String, String)>>{
    ReportAxis.early: [
      ('晨间战士', '早起有，但还没到伤身的程度。'),
      ('八点档常客', '八点的教室你熟，八点前的食堂你更熟。'),
    ],
    ReportAxis.chain: [
      ('站桩选手', '连堂偶尔来一次，扛得住。'),
      ('双节拍玩家', '两节连上是常态，节奏还算稳。'),
    ],
    ReportAxis.cross: [
      ('赶场常客', '换楼不算多，但每次都得算时间。'),
      ('十分钟冲刺手', '偶尔需要小跑，多数时候还来得及。'),
    ],
    ReportAxis.weekend: [
      ('周末加班人', '周末偶尔被占，休息要掐着点安排。'),
      ('半个周末人', '周六还能睡个懒觉，周日就不一定了。'),
    ],
    ReportAxis.evening: [
      ('晚课学徒', '有几节晚课，睡觉时间往后挪了一点。'),
      ('天黑才上课', '傍晚出门上课，已经习惯了。'),
    ],
    ReportAxis.gap: [
      ('碎片时间管理员', '空档不少，慢慢学会了怎么填。'),
      ('空档咖啡师', '两小时的空档，正好够喝一杯慢慢走回去。'),
    ],
  };

  static const _lightTitles = <ReportAxis, List<(String, String)>>{
    ReportAxis.early: [('偶尔早起选手', '偶尔一次早八，还能接受。')],
    ReportAxis.chain: [('分段式上课人', '连堂不多，课间还能喘口气。')],
    ReportAxis.cross: [('就近上课派', '大多数课在同一片区域，不用怎么跑。')],
    ReportAxis.weekend: [('周末偶尔打卡', '周末偶尔一节课，忍忍就过去了。')],
    ReportAxis.evening: [('偶尔夜校生', '零星几节晚课，不影响整体作息。')],
    ReportAxis.gap: [('偶有空档人', '空档不长，安排得过来。')],
  };

  /// 从一个池子里稳定地挑一个：种子由课表本身决定，同一份课表永远同一个称号，
  /// 换一份课表才换说法。
  static T _pick<T>(List<T> items, int seed) =>
      items[seed.abs() % items.length];

  /// 称号优先级：特殊条件 > 重度维度 > 中度 > 轻度。
  ///
  /// 权重写成常量而不是「先判断谁」，是为了让条件可以叠加：一份既七天全勤
  /// 又跨楼 30 次的课表，会拿到最具体的那个称号，而不是被随机挑一个。
  static (String, String) _pickTitle({
    required List<ReportMetric> ranked,
    required int totalSessions,
    required int courseCount,
    required int earlySessions,
    required int eveningSessions,
    required int weekendSessions,
    required int gapCount,
    required int activeDayCount,
    required List<String> emptyWeekdays,
    required double favoriteShare,
    required int buildingCount,
    required int teacherCount,
    required int level,
  }) {
    final seed = totalSessions +
        courseCount * 17 +
        earlySessions * 7 +
        weekendSessions * 13 +
        gapCount * 5;
    final candidates = <({int weight, String title, String note})>[];

    for (final metric in ranked) {
      if (metric.level == 0) continue;
      final pool = metric.level >= 3
          ? _severeTitles[metric.axis]
          : metric.level == 2
              ? _mildTitles[metric.axis]
              : _lightTitles[metric.axis];
      if (pool == null || pool.isEmpty) continue;
      final (title, note) = _pick(pool, seed + metric.axis.index);
      candidates.add((
        weight: metric.level * 10,
        title: title,
        note: note,
      ));
    }

    if (level >= 14) {
      candidates.add((
        weight: 34,
        title: '地狱难度通关者',
        note: '六维合计 $level/18，这份课表本身就是个成就。',
      ));
    }
    if (activeDayCount >= 7) {
      candidates.add((
        weight: 33,
        title: '七日无休体验官',
        note: '周一到周日全有课，一周里找不到完整的一天。',
      ));
    }
    if (buildingCount >= 5) {
      candidates.add((
        weight: 32,
        title: '教学楼集邮家',
        note: '$buildingCount 栋楼都有你的课，校园地图快集齐了。',
      ));
    }
    if (favoriteShare >= 0.4) {
      candidates.add((
        weight: 31,
        title: '教室钉子户',
        note: '超过四成的课在同一间教室，那块黑板你比老师还熟。',
      ));
    }
    if (emptyWeekdays.length >= 2) {
      candidates.add((
        weight: 29,
        title: '半周制学生',
        note: '${emptyWeekdays.join('、')}整天没课，一周像被切成两半。',
      ));
    }
    if (earlySessions == 0 && totalSessions >= 40) {
      candidates.add((
        weight: 26,
        title: '早八绝缘体',
        note: '整学期没有一次早八，这是很稀有的排法。',
      ));
    }
    if (weekendSessions == 0 && totalSessions >= 40) {
      candidates.add((
        weight: 25,
        title: '双休守门员',
        note: '周末一节课都没有，完整的两天属于你自己。',
      ));
    }
    if (totalSessions >= 180) {
      candidates.add((
        weight: 24,
        title: '课表收藏家',
        note: '一学期 $totalSessions 节课，格子几乎填满了。',
      ));
    }
    if (teacherCount >= 10) {
      candidates.add((
        weight: 23,
        title: '教师见面会主持',
        note: '$teacherCount 位老师轮流给你上课，认脸就得花一阵。',
      ));
    }
    if (totalSessions <= 40 && totalSessions > 0) {
      candidates.add((
        weight: 22,
        title: '养生局课代表',
        note: '一学期只有 $totalSessions 节课，时间宽裕得让人羡慕。',
      ));
    }
    if (eveningSessions == 0) {
      candidates.add((
        weight: 14,
        title: '日落而息者',
        note: '一节晚课都没有，晚上完整属于你。',
      ));
    }
    if (gapCount == 0 && totalSessions > 0) {
      candidates.add((
        weight: 12,
        title: '无缝衔接选手',
        note: '课与课基本连着，没有大段空转。',
      ));
    }

    if (candidates.isEmpty) {
      return (
        '正常人类样本',
        '六项都在正常区间，作息和体力都还撑得住。',
      );
    }
    candidates.sort((a, b) => b.weight.compareTo(a.weight));
    return (candidates.first.title, candidates.first.note);
  }

  /// 总评：最强项开头，次强项补一刀，结尾按等级收束——组合数足够多，
  /// 又不会因为随机而让同一份课表每次说法不一样。
  static String _commentOf(List<ReportMetric> ranked, String grade) {
    final top = ranked.first;
    if (top.level == 0) {
      return '六个维度全部挂零，课表排得像休假申请表，这学期你有大把时间。';
    }
    final second = ranked[1];
    final buffer = StringBuffer(top.head);
    if (second.level >= 2) {
      buffer.write('，还叠着${second.head}');
    } else if (second.level == 1) {
      buffer.write('，偶尔${second.head}');
    }
    buffer.write(switch (grade) {
      'S' => '。这不是课表，是行军计划。',
      'A' => '。日子能过，但得按表活着。',
      'B' => '。忙是忙，喘气的位置还是有的。',
      _ => '。整体很宽松，属于别人羡慕的排法。',
    });
    return buffer.toString();
  }

  static List<ReportBadge> _buildBadges({
    required int earlySessions,
    required int maxChain,
    required int crossBuilding,
    required int weekendSessions,
    required int eveningSessions,
    required int gapCount,
    required double favoriteShare,
    required List<String> emptyWeekdays,
    required int activeDayCount,
    required int totalSessions,
    required int courseCount,
    required int level,
  }) {
    final badges = <ReportBadge>[
      if (earlySessions >= 10)
        ReportBadge(
          icon: ReportBadgeIcon.alarm,
          name: '早起冠军',
          detail: '整学期 $earlySessions 次早八，闹钟比室友先醒。',
        )
      else if (earlySessions == 0)
        ReportBadge(
          icon: ReportBadgeIcon.cake,
          name: '早八绝缘',
          detail: '一次早八都没有，宿舍的床可以放心了。',
        ),
      if (maxChain >= 9)
        ReportBadge(
          icon: ReportBadgeIcon.bolt,
          name: '连堂不倒',
          detail: '最长 $maxChain 节连着上，中间连上厕所都要掐表。',
        ),
      if (crossBuilding >= 15)
        ReportBadge(
          icon: ReportBadgeIcon.stairs,
          name: '跨楼越野',
          detail: '$crossBuilding 次换楼，课间不是休息，是转场。',
        ),
      if (weekendSessions >= 4)
        ReportBadge(
          icon: ReportBadgeIcon.calendar,
          name: '周末无休',
          detail: '周末还有 $weekendSessions 节课，双休只在日历上。',
        )
      else if (weekendSessions == 0)
        ReportBadge(
          icon: ReportBadgeIcon.cake,
          name: '双休完整',
          detail: '周末一节课没有，这点已经赢过很多专业。',
        ),
      if (eveningSessions >= 6)
        ReportBadge(
          icon: ReportBadgeIcon.moon,
          name: '夜行生物',
          detail: '$eveningSessions 节晚课，晚上才是你的主战场。',
        ),
      if (gapCount >= 6)
        ReportBadge(
          icon: ReportBadgeIcon.coffee,
          name: '空窗游牧',
          detail: '$gapCount 次两小时以上的空档，图书馆座位要认你当熟人。',
        ),
      if (favoriteShare >= 0.35)
        ReportBadge(
          icon: ReportBadgeIcon.seat,
          name: '教室钉子户',
          detail: '超过三成的课在同一间教室，那块黑板你比老师熟。',
        ),
      if (emptyWeekdays.isNotEmpty && activeDayCount <= 5)
        ReportBadge(
          icon: ReportBadgeIcon.cake,
          name: '摸鱼日',
          detail: '${emptyWeekdays.join('、')}整天没课，一周被切出一块整休。',
        ),
      if (activeDayCount >= 7)
        ReportBadge(
          icon: ReportBadgeIcon.calendar,
          name: '七天全勤',
          detail: '周一到周日全都有课，日历上找不到一条缝。',
        ),
      if (level >= 14)
        ReportBadge(
          icon: ReportBadgeIcon.sword,
          name: '地狱难度',
          detail: '六维合计 $level/18，这份课表值得单独存档。',
        ),
    ];

    if (badges.isEmpty) {
      badges.add(
        ReportBadge(
          icon: ReportBadgeIcon.cake,
          name: '平平无奇',
          detail: '$courseCount 门课、$totalSessions 节课，没有一项特别极端。',
        ),
      );
    }
    if (badges.length < 2) {
      badges.add(
        ReportBadge(
          icon: ReportBadgeIcon.seat,
          name: '正常人类',
          detail: '各项指标都在正常区间，身体和作息都还撑得住。',
        ),
      );
    }
    return badges.take(6).toList();
  }

  static List<ReportFact> _buildFacts({
    required int totalMinutes,
    required int totalSessions,
    required int weekCount,
    required int crossBuilding,
    required double hours,
  }) {
    final workdays = hours / 8;
    final movies = totalMinutes / 120;
    final commuteMinutes = crossBuilding * 8;
    // 一周可用格子按 7 天 × 13 节算，占满就是「没有一秒钟空闲」。
    final capacity = weekCount * 7 * 13;
    final occupancy = capacity == 0 ? 0.0 : totalSessions / capacity;

    return [
      ReportFact(
        label: '总学时',
        value: '${hours.toStringAsFixed(hours >= 100 ? 0 : 1)} 小时',
        note: '约等于 ${workdays.toStringAsFixed(1)} 个 8 小时工作日',
      ),
      ReportFact(
        label: '相当于',
        value: '${movies.toStringAsFixed(0)} 部电影',
        note: '按每部两小时算，这些时间够你连刷一整季院线',
      ),
      ReportFact(
        label: '路上',
        value: '${(commuteMinutes / 60).toStringAsFixed(1)} 小时',
        note: '跨楼 $crossBuilding 次，每次按 8 分钟步行估',
      ),
      ReportFact(
        label: '课表占用',
        value: '${(occupancy * 100).toStringAsFixed(0)}%',
        note: '$weekCount 周 × 7 天 × 13 节的格子里，你填了 $totalSessions 格',
      ),
    ];
  }

  /// 结尾的几句话：**不是建议**。
  ///
  /// 排课、占座、什么时候复习，学生自己比任何程序都清楚；报告只负责在
  /// 看完一堆指标之后，说两句人话。因此这里不带「你应该」「务必」，
  /// 也不给操作步骤，只说保重。
  static List<ReportCare> _buildCare({
    required int earlySessions,
    required int maxChain,
    required int gapCount,
    required int eveningSessions,
    required int weekendSessions,
  }) {
    final care = <ReportCare>[
      if (earlySessions >= 5)
        const ReportCare(
          title: '早点睡',
          body: '有早八那天就别熬到两点了，睡够了课才听得进去。',
        ),
      if (maxChain >= 7 || gapCount >= 3)
        const ReportCare(
          title: '记得吃饭',
          body: '中间那段空，先去吃点热的。饿一天不会让你更高效。',
        ),
      if (eveningSessions >= 4)
        const ReportCare(
          title: '给自己收个尾',
          body: '晚课上完，路上放首歌，让一天有个结束的样子。',
        ),
      if (weekendSessions >= 2)
        const ReportCare(
          title: '周末别排太满',
          body: '剩下的那天就睡到自然醒，作业可以晚上再说。',
        ),
    ];
    // 最多留两条贴身的，剩下的位置给收尾那句，避免整页都在说教。
    if (care.length > 2) care.removeRange(2, care.length);
    if (care.isEmpty) {
      care.add(
        const ReportCare(
          title: '不用每节都听懂',
          body: '有些课听不进去太正常了，考前补回来就行，别把兴趣也一起耗掉。',
        ),
      );
    }
    care.add(
      const ReportCare(
        title: '对自己好一点',
        body: '课表再满也只是课表。该睡就睡，该出门就出门，别把休息当成需要解释的事。',
      ),
    );
    return care;
  }

  static String _earlyDetail(int score, int count) {
    return switch (score) {
      3 => '早八 $count 次，你不是在早起，是在修行。',
      2 => '早八 $count 次，作息已经被课程表接管。',
      1 => '偶尔一次早八，还算人类作息。',
      _ => '一次早八都没有，这学期睡得很饱。',
    };
  }

  static String _chainDetail(int score, int chain, int times) {
    return switch (score) {
      3 => '最长连堂 $chain 节，建议直接把宿舍搬到教学楼。',
      2 => '单日最长 $chain 节，三节起步的排法出现了 $times 次。',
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

  static String _eveningDetail(int score, int count) {
    return switch (score) {
      3 => '晚课 $count 节，你的夜生活叫「第十一节」。',
      2 => '晚课 $count 节，晚上九点后才是你的自由时间。',
      1 => '零星几节晚课，影响有限。',
      _ => '没有晚课，晚上完整属于你。',
    };
  }

  static String _gapDetail(int score, int count, int maxGap) {
    final longest = maxGap >= 120 ? '${maxGap ~/ 60} 小时' : '$maxGap 分钟';
    return switch (score) {
      3 => '两小时以上的空档 $count 次，最长 $longest，一天被切得七零八落。',
      2 => '长空档 $count 次，最长 $longest，适合就近自习。',
      1 => '偶尔有长空档，安排得过来。',
      _ => '课与课基本连在一起，没有大段空转。',
    };
  }
}
