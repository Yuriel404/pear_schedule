import 'score_entry.dart';

/// 成绩的勾选规则：**一门课（跨学期）最多只勾一条记录**。
///
/// 一门课可能因为补考 / 重修留下好几条记录，甚至分散在不同的学期下。统计时
/// 只认被勾选的那一条：
///
/// * 默认自动勾选折算分最高的那条（教务给保研算 GPA 也是取最高分）；
/// * 手动改选别的记录时，同课的其它记录自动取消，因此永远只有一个勾；
/// * 取消勾选表示这门课整体不计入统计。
///
/// 勾选只活在内存里（跟以前一样，重启回到「默认最高分」），但记录的身份是
/// 稳定的（见 [ScoreEntry.recordId]），刷新成绩后不会串到别的记录上。
class ScoreSelection {
  /// 课程身份（[ScoreEntry.courseKey]）→ 被勾选的那条记录的 `recordId`。
  final Map<String, String> _selectedByCourse = {};

  /// 已经出现过的课程。只有首次出现才补默认勾选：用户手动取消过的课程不会
  /// 在下一次刷新时被悄悄勾回来。
  final Set<String> _knownCourses = {};

  /// 这门课当前勾选的记录 id；没勾选（或没见过这门课）时返回 null。
  String? selectedIdOf(String courseKey) => _selectedByCourse[courseKey];

  bool isSelected(ScoreEntry entry) {
    if (entry.recordId.isEmpty) {
      return false;
    }
    return _selectedByCourse[entry.courseKey] == entry.recordId;
  }

  /// 勾选一条记录；同一门课的其它记录随之取消。
  void select(ScoreEntry entry) {
    if (entry.recordId.isEmpty) {
      return;
    }
    _selectedByCourse[entry.courseKey] = entry.recordId;
  }

  /// 取消勾选：只取消这一条，这门课因此整体不计入统计。
  void deselect(ScoreEntry entry) {
    if (_selectedByCourse[entry.courseKey] == entry.recordId) {
      _selectedByCourse.remove(entry.courseKey);
    }
  }

  /// 数据变化后同步勾选状态，返回是否有变化。
  ///
  /// * 已经勾选、且那条记录还在 → 保持；
  /// * 勾过但记录消失了（改了分、重修记录被撤）→ 重新按最高分勾；
  /// * 从没勾过 / 用户主动取消过 → 不自动补（除非课程是第一次出现）；
  /// * 第一次出现的课程 → [selectByDefault] 为真时自动勾最高分。
  bool sync(
    Iterable<ScoreEntry> records, {
    required bool Function(ScoreEntry entry) selectByDefault,
  }) {
    final groups = <String, List<ScoreEntry>>{};
    for (final entry in records) {
      groups.putIfAbsent(entry.courseKey, () => <ScoreEntry>[]).add(entry);
    }

    final next = <String, String>{};
    for (final group in groups.entries) {
      final courseKey = group.key;
      final courseRecords = group.value;
      final current = _selectedByCourse[courseKey];
      if (current != null &&
          courseRecords.any((entry) => entry.recordId == current)) {
        next[courseKey] = current;
        continue;
      }
      // 用户主动取消过的课程：保持「不计入」，别自动勾回来。
      if (current == null && _knownCourses.contains(courseKey)) {
        continue;
      }
      final best = highestScoreEntry(courseRecords);
      if (selectByDefault(best)) {
        next[courseKey] = best.recordId;
      }
    }

    final changed = !_sameSelection(_selectedByCourse, next);
    _selectedByCourse
      ..clear()
      ..addAll(next);
    _knownCourses
      ..clear()
      ..addAll(groups.keys);
    return changed;
  }

  static bool _sameSelection(
    Map<String, String> left,
    Map<String, String> right,
  ) {
    if (left.length != right.length) {
      return false;
    }
    for (final entry in left.entries) {
      if (right[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}
