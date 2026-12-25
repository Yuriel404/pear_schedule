import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import 'course_category_catalog.dart';

/// 报告的六个「受苦」维度。
///
/// 每一项都从课表直接可算，不需要联网、不涉及成绩；顺序即界面里的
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

  /// 0–5 星，用于星级与条形的视觉强度。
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

  /// 总分：六维合计（0–18）折算到 60–100。60 分是合格线（最低压力也算合格），
  /// 满分只对应「六项全 3 档」。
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

  /// 评分规则版本（年月）。
  ///
  /// 阈值、称号池、徽章条件一改，同一份课表算出来的分数就会变；报告会被截图
  /// 转发，隔了一学期再翻出来对比时，必须能看出「这是哪一版规则算的」。
  /// **改阈值 / 权重 / 档位时同步改这里**，界面上会跟着显示。
  static const rulesVersion = '2026-11';

  bool get isEmpty => totalSessions == 0;

  /// 总学时（小时，一位小数）。
  String get totalHoursText =>
      (totalMinutes / 60).toStringAsFixed(totalMinutes % 60 == 0 ? 0 : 1);

  /// 六维档位合计（0–18），界面上用来显示「共 x/18」。
  int get levelTotal => metrics.fold(0, (sum, metric) => sum + metric.level);

  static const _dayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  /// 节次起止时刻（距零点分钟）。与 `schedule_data.dart` 的展示时间同源，
  /// 换成解析是为了能算时长；`网课` 那一项不是时刻，单独处理。
  static final List<int> _sectionStarts = scheduleTimes
      .map(_minuteOf)
      .whereType<int>()
      .toList();

  static final List<int> _sectionEnds = scheduleEndTimes
      .map(_minuteOf)
      .whereType<int>()
      .toList();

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

  /// 课程构成分类的兜底关键词表，**顺序即优先级**（先命中先归类）。
  ///
  /// 只在映射库（[CourseCategoryCatalog]）查不到这门课的课程号时才用到这里，
  /// 所以规则要保守：宁可按字面判成「专业课」，也不要靠单个字乱猜。
  /// 与 `tool/build_course_categories.py` 的口径保持一致。
  static const _politicsKeywords = <String>[
    '习近平',
    '马克思主义',
    '毛泽东思想',
    '中国特色社会主义',
    '思想道德与法治',
    '中国近现代史纲要',
    '形势与政策',
    '军事理论',
    '军事思想',
    '军事技能',
    '军事训练',
    '军事体育',
    '军事法',
    '军事高技术',
    '战争简史',
    '人民军队',
    '国家安全教育',
    '党史',
    '共和国史',
  ];
  static const _practiceKeywords = <String>[
    '实验',
    '实习',
    '实训',
    '课程设计',
    '上机',
    '大作业',
    '毕业设计',
    '实践',
  ];
  static const _basicKeywords = <String>[
    '高等数学',
    '高数',
    '线性代数',
    '概率论',
    '数理统计',
    '复变函数',
    '数理方程',
    '大学物理',
    '普通物理',
    '大学化学',
    '无机化学',
    '有机化学',
    '分析化学',
    '物理化学',
    '工程力学',
    '工程制图',
    '大学计算机',
  ];
  static const _languageKeywords = <String>[
    '大学英语',
    '英语',
    '日语',
    '德语',
    '法语',
    '俄语',
    '外语',
    '汉语',
  ];
  static const _sportsKeywords = <String>[
    '体育',
    '健美操',
    '瑜伽',
    '田径',
    '太极',
    '武术',
    '游泳',
    '龙舟',
    '舞龙',
    '舞狮',
    '篮球',
    '足球',
    '排球',
    '羽毛球',
    '网球',
    '乒乓球',
    '棒球',
    '垒球',
    '橄榄球',
    '高尔夫',
  ];

  /// 从课表推算。忽略没有周次的课（教务没给周次时无法展开）。
  ///
  /// [categoryCatalog] 传课程类别映射库时优先按教务课程号归类；不传或查不到
  /// 时退回关键词规则。传 null 是为了让测试与离线场景不依赖 asset。
  factory SemesterReport.fromCourses(
    List<CourseBlockData> courses, {
    CourseCategoryCatalog? categoryCatalog,
  }) {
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

      // 课程构成：优先按课程号查映射库，查不到再按课名关键词兜底。
      final category =
          categoryCatalog?.categoryOfCode(course.courseCode) ??
          _categoryOf(course.title);
      categorySessions[category] = (categorySessions[category] ?? 0) + sessions;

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
      final sorted = [...blocks]
        ..sort((a, b) {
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

    // 阈值按「16 周学期」校准。早八 / 周末课 / 晚课 / 空窗在统计时已经乘过周数
    // （一门每周一次的课整学期就是 16 次），原来的阈值会让「每周一次」直接顶到
    // 3 档，六维失去区分度。跨楼是「相邻两节课换一次楼记 1 次」，不乘周数；
    // 连堂取的是单日极值，也不乘周数——这两项的阈值保持原样。
    final earlyScore = _score(earlySessions, 21, 10, 1);
    final chainScore = _score(maxChain, 9, 7, 5);
    final crossScore = _score(crossBuilding, 15, 8, 3);
    final weekendScore = _score(weekendSessions, 17, 7, 1);
    final eveningScore = _score(eveningSessions, 21, 9, 1);
    final gapScore = _score(gapCount, 21, 9, 1);
    final total =
        earlyScore +
        chainScore +
        crossScore +
        weekendScore +
        eveningScore +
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

    final ranked = [...metrics]..sort((a, b) => b.level.compareTo(a.level));

    // 分数是「按分数论」的口径：0 档合计也算合格，所以底分直接给 60，剩下 40 分
    // 按六维合计线性铺开（60→100）。40/18 ≈ 2.2，合计每差 1 分分数都会动，
    // 不会挤成一团；满分仍然只有六项全 3 档才拿得到。
    final score = 60 + (total * 40 / 18).round();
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
    final comment = _commentOf(
      ranked,
      grade,
      earlySessions: earlySessions,
      eveningSessions: eveningSessions,
    );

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
      earliestStartText: earliestStart == 24 * 60 ? '—' : _hm(earliestStart),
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
      care: [ReportCare(title: '先同步一次课表', body: '报告全部由本地课表推算，登录教务同步后才有内容。')],
      score: 0,
      grade: 'C',
      gradeAlias: '养生局',
      title: '待开学',
      titleNote: '课表还是空的，等有课了再来领称号。',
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

  /// 关键词兜底：映射库没有这门课时按课名归类。
  static String _categoryOf(String title) {
    bool hit(List<String> keywords) =>
        keywords.any((keyword) => title.contains(keyword));
    if (hit(_politicsKeywords)) return '思政';
    if (hit(_practiceKeywords)) return '实验实践';
    if (hit(_basicKeywords)) return '数理基础';
    if (hit(_languageKeywords)) return '外语';
    if (hit(_sportsKeywords)) return '体育';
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
      ('早八常驻', '七点前响起的闹钟，成了这学期的固定背景音。'),
      ('晨光首批观众', '别人还在赖床，你已经在教学楼门口吹风了。'),
      ('六点半闹钟人', '起床时间跟日出同步，天刚亮就得出发。'),
      ('被窝告别大师', '每天早上都要和被窝告别一次，流程已经很熟。'),
    ],
    ReportAxis.chain: [
      ('教室常驻嘉宾', '一口气连上好几节，教室里的椅子都快认识你了。'),
      ('稳坐钓鱼台', '连堂坐得稳，下课站起来才发现腿有点麻。'),
      ('半日马拉松', '从早坐到午饭点，中途只和饮水机打过照面。'),
      ('连坐耐力王', '把一整个上午填满，全靠一口气撑着。'),
    ],
    ReportAxis.cross: [
      ('校园竞走选手', '课间不是在休息，是在不同教学楼之间赶场。'),
      ('移动自习包', '每次换教室都像搬家，书包越背越精简。'),
      ('步数榜常客', '不用刻意凑步数，课表已经帮你把指标排满了。'),
      ('十分钟转场人', '十分钟内从这头走到那头，哪条近路最好走心里门儿清。'),
    ],
    ReportAxis.weekend: [
      ('周末失踪人口', '别人的双休在朋友圈，你的双休在教学楼。'),
      ('七日连续剧', '周一到周日排得满满当当，日历上找不出完整周末。'),
      ('周末加班生', '别人周末睡懒觉，你还在按闹钟出门上课。'),
    ],
    ReportAxis.evening: [
      ('夜间常驻', '天黑之后还得继续上课，晚饭经常在路上解决。'),
      ('九点后散场', '别人回宿舍休息的时段，你才刚把书合上。'),
      ('路灯老熟人', '晚课上完再坐一会儿，回宿舍那条路的路灯都认得你。'),
    ],
    ReportAxis.gap: [
      ('自习室游牧民', '一天被切出好几段空档，哪里有空座就去哪里落脚。'),
      ('找座专业户', '两节课之间空出两小时，找个能坐的地方成了日常。'),
      ('三段式作息', '上午一段、下午一段、晚上一段，中间全靠自习填满。'),
    ],
  };

  static const _mildTitles = <ReportAxis, List<(String, String)>>{
    ReportAxis.early: [
      ('早起适应中', '早八不算少，但还没到天天崩溃的程度。'),
      ('八点档常客', '八点的教室很熟，八点前的早饭窗口更熟。'),
    ],
    ReportAxis.chain: [
      ('连堂抗压手', '偶尔连上几节，咬咬牙也能扛过去。'),
      ('双节拍选手', '两节连上是常态，节奏还算稳得住。'),
    ],
    ReportAxis.cross: [
      ('跨楼常客', '换楼次数不算多，但每次都得留出走路时间。'),
      ('十分钟小跑手', '偶尔需要加快脚步，多数时候还来得及。'),
    ],
    ReportAxis.weekend: [
      ('周末半日生', '周末偶尔被占去一截，休息得掐着点安排。'),
      ('单休体验官', '周六还能喘口气，周日就不一定了。'),
    ],
    ReportAxis.evening: [
      ('晚课常客', '有几节晚课，晚上回宿舍的时间往后挪了挪。'),
      ('傍晚出门人', '天快黑的时候背起书包去上课，已经习惯了。'),
    ],
    ReportAxis.gap: [
      ('碎片时间打理人', '长空档不少，慢慢学会了怎么把零碎时间用起来。'),
      ('空档慢行者', '两小时的空档，够不紧不慢地喝杯东西、走回教室。'),
    ],
  };

  static const _lightTitles = <ReportAxis, List<(String, String)>>{
    ReportAxis.early: [('偶尔早起', '偶尔一两次早八，还能接受。')],
    ReportAxis.chain: [('分段上课人', '连堂不多，课间还能喘口气。')],
    ReportAxis.cross: [('就近上课派', '大多数课都在同一片区域，不用怎么来回跑。')],
    ReportAxis.weekend: [('周末偶遇课', '周末偶尔有一节课，上完也就过去了。')],
    ReportAxis.evening: [('偶尔夜行', '零星几节晚课，不怎么打乱作息。')],
    ReportAxis.gap: [('偶有空档', '空档不算多，时间挺好安排。')],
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
    final seed =
        totalSessions +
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
      candidates.add((weight: metric.level * 10, title: title, note: note));
    }

    if (level >= 14) {
      candidates.add((
        weight: 34,
        title: '硬核通关人',
        note: '六维合计 $level/18，这份课表本身就是个小成就。',
      ));
    }
    if (activeDayCount >= 7) {
      candidates.add((
        weight: 33,
        title: '七日全勤生',
        note: '周一到周日天天有课，一周里找不出完整的一天空白。',
      ));
    }
    if (buildingCount >= 5) {
      candidates.add((
        weight: 32,
        title: '多楼打卡王',
        note: '$buildingCount 栋教学楼都有你的课，校园里跑得挺开。',
      ));
    }
    if (favoriteShare >= 0.4) {
      candidates.add((
        weight: 31,
        title: '教室钉子户',
        note: '超过四成的课都在同一间教室，那块黑板你比老师还熟。',
      ));
    }
    if (emptyWeekdays.length >= 2) {
      candidates.add((
        weight: 29,
        title: '半周休选手',
        note: '${emptyWeekdays.join('、')}整天没课，一周平白多出几块整段空闲。',
      ));
    }
    if (earlySessions == 0 && totalSessions >= 40) {
      candidates.add((weight: 26, title: '早八绝缘体', note: '整学期没有一次早八，属于很难得的排法。'));
    }
    if (weekendSessions == 0 && totalSessions >= 40) {
      candidates.add((weight: 25, title: '双休守门员', note: '周末一节课都没有，完整的两天归你自己。'));
    }
    if (totalSessions >= 180) {
      candidates.add((
        weight: 24,
        title: '满格课表人',
        note: '一学期 $totalSessions 节课，课表格子几乎被填满了。',
      ));
    }
    if (teacherCount >= 10) {
      candidates.add((
        weight: 23,
        title: '认脸挑战者',
        note: '$teacherCount 位老师轮流给你上课，光记名字和长相就得花一阵工夫。',
      ));
    }
    if (totalSessions <= 40 && totalSessions > 0) {
      candidates.add((
        weight: 22,
        title: '宽松课代表',
        note: '一学期只有 $totalSessions 节课，自由时间多得让人羡慕。',
      ));
    }
    if (eveningSessions == 0) {
      candidates.add((
        weight: 14,
        title: '日落收工派',
        note: '一节晚课都没有，天黑之后的时间全归自己。',
      ));
    }
    if (gapCount == 0 && totalSessions > 0) {
      candidates.add((
        weight: 12,
        title: '无缝衔接人',
        note: '课与课基本连在一起，没有大段干等的时间。',
      ));
    }

    if (candidates.isEmpty) {
      return ('节奏平稳人', '六项都在正常区间，作息和精力都还撑得住。');
    }
    candidates.sort((a, b) => b.weight.compareTo(a.weight));
    return (candidates.first.title, candidates.first.note);
  }

  /// 总评：最强项开头，次强项补一刀，结尾按等级收束——组合数足够多，
  /// 又不会因为随机而让同一份课表每次说法不一样。
  static String _commentOf(
    List<ReportMetric> ranked,
    String grade, {
    required int earlySessions,
    required int eveningSessions,
  }) {
    final top = ranked.first;
    if (top.level == 0) {
      return '六个维度全部挂零，课表排得像休假申请表，这学期自由时间很充裕。';
    }
    final second = ranked[1];
    final buffer = StringBuffer();
    if ((top.axis == ReportAxis.early || second.axis == ReportAxis.early) &&
        earlySessions > 0 &&
        eveningSessions > 0) {
      buffer.write('每天早上和被窝告别，晚上踏着夜色回宿舍。');
      buffer.write('早八 $earlySessions 次，晚课 $eveningSessions 节，');
    } else {
      buffer.write(_genericSummary(top, second));
    }
    buffer.write(switch (grade) {
      'S' => '这一学期，早出晚归是常态。再忙，也要记得对自己好一些。',
      'A' => '这一学期，早出晚归是常态。记得对自己好一些。',
      'B' => '这一学期，有忙也有闲。记得对自己好一些。',
      _ => '这一学期，节奏很轻松。记得对自己好一些。',
    });
    return buffer.toString();
  }

  static String _genericSummary(ReportMetric top, ReportMetric second) {
    final buffer = StringBuffer(top.head);
    if (second.level >= 2) {
      buffer.write('，还叠着${second.head}');
    } else if (second.level == 1) {
      buffer.write('，偶尔${second.head}');
    }
    buffer.write('。');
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
      if (earlySessions > 20)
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
          detail: '最长 $maxChain 节连着上，中间去趟洗手间都要掐表。',
        ),
      if (crossBuilding >= 15)
        ReportBadge(
          icon: ReportBadgeIcon.stairs,
          name: '跨楼竞走',
          detail: '$crossBuilding 次换楼，课间不是休息，是赶场。',
        ),
      if (weekendSessions > 16)
        ReportBadge(
          icon: ReportBadgeIcon.calendar,
          name: '周末无休',
          detail: '周末还有 $weekendSessions 节课，双休基本只存在于日历上。',
        )
      else if (weekendSessions == 0)
        ReportBadge(
          icon: ReportBadgeIcon.cake,
          name: '双休完整',
          detail: '周末一节课没有，这点已经赢过不少专业。',
        ),
      if (eveningSessions > 20)
        ReportBadge(
          icon: ReportBadgeIcon.moon,
          name: '夜间常驻',
          detail: '$eveningSessions 节晚课，天黑之后还在教学楼里待着。',
        ),
      if (gapCount > 20)
        ReportBadge(
          icon: ReportBadgeIcon.coffee,
          name: '自习室游牧',
          detail: '$gapCount 次两小时以上的空档，图书馆座位快认你当熟人了。',
        ),
      if (favoriteShare >= 0.35)
        ReportBadge(
          icon: ReportBadgeIcon.seat,
          name: '教室钉子户',
          detail: '超过三成的课都在同一间教室，那块黑板你比老师熟。',
        ),
      if (emptyWeekdays.isNotEmpty && activeDayCount <= 5)
        ReportBadge(
          icon: ReportBadgeIcon.cake,
          name: '摸鱼日',
          detail: '${emptyWeekdays.join('、')}整天没课，一周留出了一整段空闲。',
        ),
      if (activeDayCount >= 7)
        ReportBadge(
          icon: ReportBadgeIcon.calendar,
          name: '七天全勤',
          detail: '周一到周日全都有课，日历上找不出一条缝。',
        ),
      if (level >= 14)
        ReportBadge(
          icon: ReportBadgeIcon.sword,
          name: '硬核课表',
          detail: '六维合计 $level/18，这份课表值得单独存个档。',
        ),
    ];

    if (badges.isEmpty) {
      badges.add(
        ReportBadge(
          icon: ReportBadgeIcon.cake,
          name: '平平无奇',
          detail: '$courseCount 门课、$totalSessions 节课，没有哪一项特别极端。',
        ),
      );
    }
    if (badges.length < 2) {
      badges.add(
        ReportBadge(
          icon: ReportBadgeIcon.seat,
          name: '节奏平稳',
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
    final movies = totalMinutes / 150;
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
        note: '按每部 2.5 小时折算',
      ),
      ReportFact(
        label: '路上',
        value: '${(commuteMinutes / 60).toStringAsFixed(1)} 小时',
        note: '跨楼 $crossBuilding 次，按每次步行 8 分钟估算',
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
      if (earlySessions >= 10)
        const ReportCare(title: '早点睡', body: '有早八那天就别熬太晚了，睡够了课才听得进去。'),
      if (maxChain >= 7 || gapCount >= 9)
        const ReportCare(title: '记得吃饭', body: '两节课之间的空档，记得先去吃口热饭，饿着肚子很难集中精神。'),
      if (eveningSessions >= 9)
        const ReportCare(title: '给自己收个尾', body: '晚课上完，回去路上放首歌，让一天有个收尾的样子。'),
      if (weekendSessions >= 7)
        const ReportCare(title: '周末别排太满', body: '剩下的那天就睡到自然醒，作业可以晚点再说。'),
    ];
    // 最多留两条贴身的，剩下的位置给收尾那句，避免整页都在说教。
    if (care.length > 2) care.removeRange(2, care.length);
    if (care.isEmpty) {
      care.add(
        const ReportCare(
          title: '不用每节都听懂',
          body: '有些课一时没听进去很正常，考前慢慢补回来就行，别把耐心也一起耗光了。',
        ),
      );
    }
    care.add(
      const ReportCare(
        title: '对自己好一点',
        body: '课表再满也只是一份日程。该睡就睡，该出门就出门，别把休息当成需要解释的事。',
      ),
    );
    return care;
  }

  static String _earlyDetail(int score, int count) {
    return switch (score) {
      3 => '早八 $count 次，半个学期都在和七点的闹钟较劲。',
      2 => '早八 $count 次，作息基本被早课接管了。',
      1 => '偶尔几节早八，作息还算正常。',
      _ => '一次早八都没有，这学期睡得很踏实。',
    };
  }

  static String _chainDetail(int score, int chain, int times) {
    return switch (score) {
      3 => '最长连堂 $chain 节，半天基本都在教室里坐着。',
      2 => '单日最长 $chain 节，三节起步的排法出现了 $times 次。',
      1 => '连上的课不多，节奏还算舒缓。',
      _ => '没有长连堂，课间足够慢慢走去买杯水。',
    };
  }

  static String _crossDetail(int score, int count) {
    return switch (score) {
      3 => '换楼 $count 次，课间基本都在赶路。',
      2 => '换楼 $count 次，楼与楼之间的路得算进时间里。',
      1 => '偶尔换楼，走两步就到了。',
      _ => '几乎不用换楼，省下不少赶路时间。',
    };
  }

  static String _weekendDetail(int score, int count) {
    return switch (score) {
      3 => '周末还有 $count 节课，双休成了稀有词。',
      2 => '周末 $count 节课，休息日得按课表分段过。',
      1 => '偶尔一节周末课，上完也就过去了。',
      _ => '周末完全没课，两天完整归自己。',
    };
  }

  static String _eveningDetail(int score, int count) {
    return switch (score) {
      3 => '晚课 $count 节，天黑之后才是下半场的开始。',
      2 => '晚课 $count 节，晚上九点后才算真正散场。',
      1 => '零星几节晚课，不太影响作息。',
      _ => '没有晚课，晚上时间完整属于自己。',
    };
  }

  static String _gapDetail(int score, int count, int maxGap) {
    final longest = maxGap >= 120 ? '${maxGap ~/ 60} 小时' : '$maxGap 分钟';
    return switch (score) {
      3 => '两小时以上的空档 $count 次，最长 $longest，一天被切得比较碎。',
      2 => '长空档 $count 次，最长 $longest，刚好够在附近自习室坐一会儿。',
      1 => '偶尔有长空档，时间还好安排。',
      _ => '课与课衔接得挺紧凑，没有大段干等的时间。',
    };
  }
}
