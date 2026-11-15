import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/schedule_snapshot.dart';

/// 构造一个只含指定时段的最小快照。
ScheduleSnapshot _snapshot(String owner, List<SnapshotCourse> courses) {
  return ScheduleSnapshot(owner: owner, createdAt: 0, courses: courses);
}

SnapshotCourse _course({
  required int day,
  required int start,
  required int count,
  List<int> weeks = const [1],
}) {
  return SnapshotCourse(
    title: '示例课',
    dayIndex: day,
    startSection: start,
    sectionCount: count,
    weeks: weeks,
  );
}

void main() {
  test('两人的占用取并集，其余算空闲', () {
    final mine = _snapshot('我', [_course(day: 0, start: 0, count: 2)]);
    final peer = _snapshot('同学', [_course(day: 0, start: 1, count: 2)]);

    final slots = computeCommonFreeSlots(snapshots: [mine, peer], week: 1);
    final monday = slots.where((slot) => slot.dayIndex == 0).toList();

    // 我的 0-1 节 + 同学的 1-2 节 → 并集覆盖 0-2，空闲从第 4 节（index 3）起。
    expect(monday.length, 1);
    expect(monday.first.startSection, 3);
    expect(monday.first.sectionCount, 10);
  });

  test('只有一方有课也要算占用', () {
    final peer = _snapshot('同学', [_course(day: 2, start: 0, count: 4)]);
    final slots = computeCommonFreeSlots(snapshots: [peer], week: 1);
    final wednesday = slots.where((slot) => slot.dayIndex == 2).toList();

    expect(wednesday.first.startSection, 4);
    expect(wednesday.first.sectionCount, 9);
  });

  test('周次不匹配的课不占用', () {
    final mine = _snapshot('我', [
      _course(day: 0, start: 0, count: 2, weeks: [5]),
    ]);
    final slots = computeCommonFreeSlots(snapshots: [mine], week: 1);
    final monday = slots.where((slot) => slot.dayIndex == 0).toList();

    expect(monday.first.startSection, 0);
    expect(monday.first.sectionCount, 13);
  });

  test('周次为空按每周都上处理', () {
    final mine = _snapshot('我', [
      SnapshotCourse(
        title: '无周次',
        dayIndex: 0,
        startSection: 0,
        sectionCount: 2,
        weeks: const [],
      ),
    ]);
    final slots = computeCommonFreeSlots(snapshots: [mine], week: 9);
    final monday = slots.where((slot) => slot.dayIndex == 0).toList();

    expect(monday.first.startSection, 2);
  });

  test('week 传 0 时按第 1 周处理，不整周放空', () {
    final mine = _snapshot('我', [
      _course(day: 0, start: 0, count: 2, weeks: [1]),
    ]);
    final slots = computeCommonFreeSlots(snapshots: [mine], week: 0);
    final monday = slots.where((slot) => slot.dayIndex == 0).toList();

    expect(monday.first.startSection, 2);
    expect(monday.first.sectionCount, 11);
  });

  test('超出总节数的课被截断，不越界', () {
    final mine = _snapshot('我', [_course(day: 0, start: 11, count: 4)]);
    final slots = computeCommonFreeSlots(snapshots: [mine], week: 1);
    final monday = slots.where((slot) => slot.dayIndex == 0).toList();

    // 第 12、13 节被占，前面 0-10 空闲。
    expect(monday.first.startSection, 0);
    expect(monday.first.sectionCount, 11);
  });

  test('第 13 节也参与空闲计算', () {
    final mine = _snapshot('我', [_course(day: 0, start: 12, count: 1)]);
    final slots = computeCommonFreeSlots(snapshots: [mine], week: 1);
    final monday = slots.where((slot) => slot.dayIndex == 0).toList();

    expect(monday.single.startSection, 0);
    expect(monday.single.sectionCount, 12);
  });

  test('网课等无固定节次记录不会占用晚间时段', () {
    final mine = _snapshot('我', [_course(day: 0, start: 13, count: 1)]);
    final slots = computeCommonFreeSlots(snapshots: [mine], week: 1);
    final monday = slots.where((slot) => slot.dayIndex == 0).toList();

    expect(monday.single.startSection, 0);
    expect(monday.single.sectionCount, 13);
  });

  test('没有快照时返回空列表', () {
    expect(computeCommonFreeSlots(snapshots: const [], week: 1), isEmpty);
  });

  test('课表协作昵称不会带入学号', () {
    expect(sanitizeScheduleOwner('康翔(922110800724)'), '康翔');
    expect(sanitizeScheduleOwner('康翔（922110800724）'), '康翔');
    expect(sanitizeScheduleOwner('康翔(外聘)'), '康翔(外聘)');
  });

  test('编码解码往返会清洗旧码中的学号', () {
    final snapshot = _snapshot('康翔(922110800724)', [
      _course(day: 2, start: 4, count: 2),
    ]);
    final decoded = ScheduleSnapshot.decode(snapshot.encode());

    expect(decoded, isNotNull);
    expect(decoded!.owner, '康翔');
    expect(decoded.courses.single.dayIndex, 2);
    expect(decoded.courses.single.startSection, 4);
    expect(decoded.courses.single.sectionCount, 2);
    expect(decoded.courses.single.weeks, [1]);
  });

  test('非法文本码返回 null', () {
    expect(ScheduleSnapshot.decode('随便一段文字'), isNull);
    expect(ScheduleSnapshot.decode('NJSC1:不是base64'), isNull);
  });
}
