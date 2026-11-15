import 'package:shared_preferences/shared_preferences.dart';

import '../models/course_block_data.dart';
import '../models/schedule_snapshot.dart';

/// 同学课表快照的本地存取。
///
/// 只存在本机：导入后不会上传，也不会回传给对方。删掉 App 数据即全部消失。
class PeerScheduleService {
  static const String _storageKey = 'peer_schedule_snapshots';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<ScheduleSnapshot>> loadAll() async {
    final prefs = await _prefs;
    final raw = prefs.getStringList(_storageKey) ?? const <String>[];
    final snapshots = <ScheduleSnapshot>[];
    for (final code in raw) {
      final snapshot = ScheduleSnapshot.decode(code);
      if (snapshot != null) snapshots.add(snapshot);
    }
    return snapshots;
  }

  Future<void> _saveAll(List<ScheduleSnapshot> snapshots) async {
    final prefs = await _prefs;
    await prefs.setStringList(_storageKey, [
      for (final snapshot in snapshots) snapshot.encode(),
    ]);
  }

  /// 新增或更新一份；同一个昵称只保留最新课表。
  ///
  /// 文本码本身没有账号身份，昵称是最接近的稳定标识。用户重新分享后，
  /// 不能让旧、新两份同名课表同时参与空闲计算。
  Future<List<ScheduleSnapshot>> add(ScheduleSnapshot snapshot) async {
    final current = await loadAll();
    final owner = snapshot.displayOwner.toLowerCase();
    final merged = [
      for (final item in current)
        if (item.id != snapshot.id && item.displayOwner.toLowerCase() != owner)
          item,
      snapshot,
    ];
    merged.sort((left, right) => right.createdAt.compareTo(left.createdAt));
    await _saveAll(merged);
    return merged;
  }

  Future<List<ScheduleSnapshot>> remove(String id) async {
    final current = await loadAll();
    final next = [
      for (final item in current)
        if (item.id != id) item,
    ];
    await _saveAll(next);
    return next;
  }

  /// 用当前课表生成自己的快照。
  ///
  /// 只带课程名与时间槽：教师、教室、颜色都不进快照，既不必要也会让码变长。
  static ScheduleSnapshot buildFromCourses({
    required List<CourseBlockData> courses,
    required String owner,
  }) {
    return ScheduleSnapshot(
      owner: sanitizeScheduleOwner(owner),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      courses: [
        for (final course in courses)
          SnapshotCourse(
            title: course.title,
            dayIndex: course.dayIndex,
            startSection: course.startSection,
            sectionCount: course.sectionCount,
            weeks: course.activeWeeks.toList()..sort(),
          ),
      ],
    );
  }
}
