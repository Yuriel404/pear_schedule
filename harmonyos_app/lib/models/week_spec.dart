/// 周次表达式，例如 `"1,3-5,7-12"`。
///
/// 用于备注的适用范围：支持单个数字、逗号分隔、连字符范围，
/// 留空表示“全学期”。解析与校验集中在这里，界面只负责收集输入。
class WeekSpec {
  const WeekSpec._();

  /// 解析 [raw]。
  ///
  /// 返回 [WeekSpecParse.weeks]；[WeekSpecParse.error] 非空表示输入不合法，
  /// 此时 [WeekSpecParse.weeks] 为空。留空输入视为“全学期”，返回空集合且无错误。
  static WeekSpecParse parse(
    String raw, {
    required int minWeek,
    required int maxWeek,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const WeekSpecParse(weeks: <int>{}, error: null);
    }

    final weeks = <int>{};
    final rangeHint = '周次需在 $minWeek-$maxWeek 之间';
    // 中英文逗号与空白都当分隔符。
    for (final part in trimmed.split(RegExp(r'[,，\s]+'))) {
      if (part.isEmpty) continue;

      if (part.contains('-')) {
        final bounds = part.split('-');
        if (bounds.length != 2) {
          return WeekSpecParse(weeks: <int>{}, error: '“$part”格式不正确');
        }
        final start = int.tryParse(bounds[0].trim());
        final end = int.tryParse(bounds[1].trim());
        if (start == null || end == null) {
          return WeekSpecParse(weeks: <int>{}, error: '“$part”不是有效范围');
        }
        if (start > end) {
          return WeekSpecParse(weeks: <int>{}, error: '“$part”起始周大于结束周');
        }
        if (start < minWeek || end > maxWeek) {
          return WeekSpecParse(weeks: <int>{}, error: rangeHint);
        }
        for (var week = start; week <= end; week++) {
          weeks.add(week);
        }
        continue;
      }

      final week = int.tryParse(part);
      if (week == null) {
        return WeekSpecParse(weeks: <int>{}, error: '“$part”不是有效周次');
      }
      if (week < minWeek || week > maxWeek) {
        return WeekSpecParse(weeks: <int>{}, error: rangeHint);
      }
      weeks.add(week);
    }

    return WeekSpecParse(weeks: weeks, error: null);
  }

  /// 反向格式化：{3, 4, 5} → `"3-5"`，{1, 3} → `"1,3"`。
  static String format(Set<int> weeks) {
    if (weeks.isEmpty) return '';
    final sorted = weeks.toList()..sort();
    final parts = <String>[];
    var start = sorted.first;
    var previous = sorted.first;
    for (final week in sorted.skip(1)) {
      if (week == previous + 1) {
        previous = week;
        continue;
      }
      parts.add(_rangeText(start, previous));
      start = week;
      previous = week;
    }
    parts.add(_rangeText(start, previous));
    return parts.join(',');
  }

  static String _rangeText(int start, int end) =>
      start == end ? '$start' : '$start-$end';
}

/// [WeekSpec.parse] 的结果。
class WeekSpecParse {
  const WeekSpecParse({required this.weeks, required this.error});

  /// 解析出的周次；为空表示“全学期”（[error] 也为空）或解析失败。
  final Set<int> weeks;

  /// 不合法时的提示；合法或留空时为 null。
  final String? error;

  bool get isValid => error == null;
}
