/// 课表格子定位：周几 + 起始节 + 连续节数。
///
/// 下标约定与学生课表的 `CourseBlockData` 完全一致：`dayIndex` 0 为周一，
/// `startSection` 0 为第 1 节（与 `data/schedule_data.dart` 的行序一致），
/// 这样教师课表的结果能直接与学生本人课表做时间冲突比对。
typedef CourseSlot = ({
  int dayIndex,
  int startSection,
  int sectionCount,
});
