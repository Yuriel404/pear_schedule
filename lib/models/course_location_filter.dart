/// 按课程名查询（`kbcx/kbxx_kc_ifr`）时可用的筛选条件。
///
/// 教务的查询表单（`kbxx_kc`）在课程名关键词之外还提供院系、课程属性、
/// 周次、节次四组条件，**全部可选**：
///
/// - 关键词 + 筛选可以同时给（常见用法：「某院系的高数」）；
/// - 没有关键词时至少要有一个筛选，否则服务端会一次性返回全校全部课程
///   ——这是必须挡下来的唯一危险用法，见 [CourseLocationFilters.isEmpty]。
///
/// 条件本身刻意**不持久化**：这是一次查询的临时限定，落到磁盘上容易被
/// 遗忘，下次沿用旧条件反而查不到东西。
class CourseLocationFilters {
  const CourseLocationFilters({
    this.teachingDepartment,
    this.offeringDepartment,
    this.courseProperty,
    this.weekStart,
    this.weekEnd,
    this.sectionStart,
    this.sectionEnd,
  });

  /// 什么都不限定的初始状态。
  static const empty = CourseLocationFilters();

  /// 教务表单里周次的取值区间（`zc1` / `zc2`）。
  static const int minWeek = 1;
  static const int maxWeek = 30;

  /// 教务表单里节次的取值区间（`jc1` / `jc2`）。
  ///
  /// 注意只有 1–12 节：课表格子还有第 13、14 节与「网课」行，它们不在教务的
  /// 节次筛选范围内，筛选时可能整段不出现。
  static const int minSection = 1;
  static const int maxSection = 12;

  /// 上课院系（`skyx`），存下拉选项的 value。
  final String? teachingDepartment;

  /// 开课院系（`kkyx`），存下拉选项的 value。
  final String? offeringDepartment;

  /// 课程属性（`zzdKcSX`），存下拉选项的 value。
  final String? courseProperty;

  /// 周次范围起点（`zc1`）；null 表示不限。
  final int? weekStart;

  /// 周次范围终点（`zc2`）；null 表示不限。
  final int? weekEnd;

  /// 节次范围起点（`jc1`）；null 表示不限。
  final int? sectionStart;

  /// 节次范围终点（`jc2`）；null 表示不限。
  final int? sectionEnd;

  /// 一个条件都没选：此时必须靠关键词限定范围。
  bool get isEmpty =>
      teachingDepartment == null &&
      offeringDepartment == null &&
      courseProperty == null &&
      weekStart == null &&
      weekEnd == null &&
      sectionStart == null &&
      sectionEnd == null;

  /// 已启用的条件条数（一条「范围」算一个），用于按钮上的角标。
  int get activeCount {
    var count = 0;
    if (teachingDepartment != null) count++;
    if (offeringDepartment != null) count++;
    if (courseProperty != null) count++;
    if (weekStart != null || weekEnd != null) count++;
    if (sectionStart != null || sectionEnd != null) count++;
    return count;
  }

  /// 范围类条件是不是「起点不超过终点」；两端都留空也算通过。
  bool get hasValidRanges =>
      _isOrderedPair(weekStart, weekEnd) &&
      _isOrderedPair(sectionStart, sectionEnd);

  /// 周次字段（`zc1` / `zc2`）：不限时是空串对，只给一端时按「从此往后 /
  /// 到此为止」补到区间边界。教务要求 9 个字段一个都不能少，缺字段会直接
  /// 查不到东西，所以这里永远返回两个值。
  List<String> get weekRangeFields =>
      _rangeFields(weekStart, weekEnd, minWeek, maxWeek);

  /// 节次字段（`jc1` / `jc2`），规则同 [weekRangeFields]。
  List<String> get sectionRangeFields =>
      _rangeFields(sectionStart, sectionEnd, minSection, maxSection);

  CourseLocationFilters withTeachingDepartment(String? value) =>
      CourseLocationFilters(
        teachingDepartment: _nullable(value),
        offeringDepartment: offeringDepartment,
        courseProperty: courseProperty,
        weekStart: weekStart,
        weekEnd: weekEnd,
        sectionStart: sectionStart,
        sectionEnd: sectionEnd,
      );

  CourseLocationFilters withOfferingDepartment(String? value) =>
      CourseLocationFilters(
        teachingDepartment: teachingDepartment,
        offeringDepartment: _nullable(value),
        courseProperty: courseProperty,
        weekStart: weekStart,
        weekEnd: weekEnd,
        sectionStart: sectionStart,
        sectionEnd: sectionEnd,
      );

  CourseLocationFilters withCourseProperty(String? value) =>
      CourseLocationFilters(
        teachingDepartment: teachingDepartment,
        offeringDepartment: offeringDepartment,
        courseProperty: _nullable(value),
        weekStart: weekStart,
        weekEnd: weekEnd,
        sectionStart: sectionStart,
        sectionEnd: sectionEnd,
      );

  CourseLocationFilters withWeekRange({int? start, int? end}) =>
      CourseLocationFilters(
        teachingDepartment: teachingDepartment,
        offeringDepartment: offeringDepartment,
        courseProperty: courseProperty,
        weekStart: start,
        weekEnd: end,
        sectionStart: sectionStart,
        sectionEnd: sectionEnd,
      );

  CourseLocationFilters withSectionRange({int? start, int? end}) =>
      CourseLocationFilters(
        teachingDepartment: teachingDepartment,
        offeringDepartment: offeringDepartment,
        courseProperty: courseProperty,
        weekStart: weekStart,
        weekEnd: weekEnd,
        sectionStart: start,
        sectionEnd: end,
      );

  /// 去掉一个条件，其余保持不动（界面上的「逐个删除」标签用）。
  CourseLocationFilters clear(CourseLocationFilterKind kind) {
    return switch (kind) {
      CourseLocationFilterKind.teachingDepartment =>
        withTeachingDepartment(null),
      CourseLocationFilterKind.offeringDepartment =>
        withOfferingDepartment(null),
      CourseLocationFilterKind.courseProperty => withCourseProperty(null),
      CourseLocationFilterKind.weekRange => withWeekRange(),
      CourseLocationFilterKind.sectionRange => withSectionRange(),
    };
  }

  /// 拆成一行行可展示、可单独删除的摘要。
  ///
  /// [options] 用来把 value 翻译成人话；抓不到选项时退化成显示 value 原文，
  /// 保证用户总能看见自己选了什么、也能删掉它。
  List<CourseFilterSummary> summaries(CourseLocationFilterOptions options) {
    final result = <CourseFilterSummary>[];
    final teaching = teachingDepartment;
    if (teaching != null) {
      result.add(
        CourseFilterSummary(
          kind: CourseLocationFilterKind.teachingDepartment,
          label: '上课院系 ${options.labelOf(
            CourseLocationFilterKind.teachingDepartment,
            teaching,
          )}',
        ),
      );
    }
    final offering = offeringDepartment;
    if (offering != null) {
      result.add(
        CourseFilterSummary(
          kind: CourseLocationFilterKind.offeringDepartment,
          label: '开课院系 ${options.labelOf(
            CourseLocationFilterKind.offeringDepartment,
            offering,
          )}',
        ),
      );
    }
    final property = courseProperty;
    if (property != null) {
      result.add(
        CourseFilterSummary(
          kind: CourseLocationFilterKind.courseProperty,
          label: '类型 ${options.labelOf(
            CourseLocationFilterKind.courseProperty,
            property,
          )}',
        ),
      );
    }
    final weekLabel = _rangeLabel(
      weekStart,
      weekEnd,
      suffix: '周',
      fallbackStart: minWeek,
      fallbackEnd: maxWeek,
    );
    if (weekLabel != null) {
      result.add(
        CourseFilterSummary(
          kind: CourseLocationFilterKind.weekRange,
          label: weekLabel,
        ),
      );
    }
    final sectionLabel = _rangeLabel(
      sectionStart,
      sectionEnd,
      suffix: '节',
      fallbackStart: minSection,
      fallbackEnd: maxSection,
    );
    if (sectionLabel != null) {
      result.add(
        CourseFilterSummary(
          kind: CourseLocationFilterKind.sectionRange,
          label: sectionLabel,
        ),
      );
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      other is CourseLocationFilters &&
      other.teachingDepartment == teachingDepartment &&
      other.offeringDepartment == offeringDepartment &&
      other.courseProperty == courseProperty &&
      other.weekStart == weekStart &&
      other.weekEnd == weekEnd &&
      other.sectionStart == sectionStart &&
      other.sectionEnd == sectionEnd;

  @override
  int get hashCode => Object.hash(
    teachingDepartment,
    offeringDepartment,
    courseProperty,
    weekStart,
    weekEnd,
    sectionStart,
    sectionEnd,
  );

  static bool _isOrderedPair(int? start, int? end) {
    if (start == null || end == null) return true;
    return start <= end;
  }

  static List<String> _rangeFields(
    int? start,
    int? end,
    int minValue,
    int maxValue,
  ) {
    if (start == null && end == null) return const ['', ''];
    return ['${start ?? minValue}', '${end ?? maxValue}'];
  }

  static String? _nullable(String? value) =>
      (value == null || value.isEmpty) ? null : value;

  /// 「第 3 周起」/「第 10 周止」/「第 3-10 周」这样的范围文案。
  static String? _rangeLabel(
    int? start,
    int? end, {
    required String suffix,
    required int fallbackStart,
    required int fallbackEnd,
  }) {
    if (start == null && end == null) return null;
    if (start != null && end != null) {
      return start == end
          ? '第 $start $suffix'
          : '第 $start-$end $suffix';
    }
    if (start != null) {
      return start == fallbackStart ? null : '第 $start $suffix起';
    }
    return end == fallbackEnd ? null : '第 $end $suffix止';
  }
}

/// 条件分组；界面用它决定「删掉哪一个」。
enum CourseLocationFilterKind {
  teachingDepartment,
  offeringDepartment,
  courseProperty,
  weekRange,
  sectionRange,
}

/// 一条已启用条件的展示文案 + 归属分组。
class CourseFilterSummary {
  const CourseFilterSummary({required this.kind, required this.label});

  final CourseLocationFilterKind kind;
  final String label;
}

/// 下拉框里的一个选项。
///
/// [value] 必须**原样**提交给教务：`skyx` / `kkyx` 里近一半是随机串
/// （如 `0VfOo4Byom`），既不是数字也不能排序；[label] 只用于显示。
class CourseFilterOption {
  const CourseFilterOption({required this.value, required this.label});

  final String value;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is CourseFilterOption &&
      other.value == value &&
      other.label == label;

  @override
  int get hashCode => Object.hash(value, label);

  @override
  String toString() => 'CourseFilterOption($value, $label)';
}

/// 院系 / 课程属性下拉选项的一份快照。
///
/// 选项**运行时从查询页抓取**，不写死在代码里：院系会增删，硬编码的列表会
/// 悄悄过期，而且抓漏一个院系就等于永远查不到它的课。
class CourseLocationFilterOptions {
  const CourseLocationFilterOptions({
    required this.teachingDepartments,
    required this.offeringDepartments,
    required this.courseProperties,
  });

  /// 页面还没抓到时的空快照（此时界面只显示关键词与周次 / 节次）。
  static const empty = CourseLocationFilterOptions(
    teachingDepartments: [],
    offeringDepartments: [],
    courseProperties: [],
  );

  /// 上课院系（`skyx`）。
  final List<CourseFilterOption> teachingDepartments;

  /// 开课院系（`kkyx`）；集合与上课院系并不相同。
  final List<CourseFilterOption> offeringDepartments;

  /// 课程属性（`zzdKcSX`）。
  final List<CourseFilterOption> courseProperties;

  bool get isEmpty =>
      teachingDepartments.isEmpty &&
      offeringDepartments.isEmpty &&
      courseProperties.isEmpty;

  /// value → 显示名；查不到时返回 value 原文。
  String labelOf(CourseLocationFilterKind kind, String value) {
    final options = switch (kind) {
      CourseLocationFilterKind.teachingDepartment => teachingDepartments,
      CourseLocationFilterKind.offeringDepartment => offeringDepartments,
      CourseLocationFilterKind.courseProperty => courseProperties,
      _ => const <CourseFilterOption>[],
    };
    for (final option in options) {
      if (option.value == value) return option.label;
    }
    return value;
  }
}
