import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/course_overlap_order.dart';

CourseBlockData _course({
  String id = '',
  String title = '课程',
  String location = 'A101',
  String teacher = '张老师',
  int dayIndex = 0,
  int startSection = 0,
  int sectionCount = 2,
  CourseDataSource source = CourseDataSource.remote,
  List<int> activeWeeks = const [1, 2, 3],
}) {
  return CourseBlockData(
    id: id,
    source: source,
    title: title,
    location: location,
    teacher: teacher,
    dayIndex: dayIndex,
    startSection: startSection,
    sectionCount: sectionCount,
    color: const Color(0xFF9A8AE6),
    activeWeeks: activeWeeks,
  );
}

void main() {
  group('courseOrderIdentity', () {
    test('有 id 时就用 id：编辑课程（换教室/老师）不改变身份', () {
      final course = _course(id: 'abc', title: '高等数学');
      expect(courseOrderIdentity(course), 'id:abc');
      // 身份键必须与「展示字段」无关，否则用户编辑过某门课之后，
      // 之前排好的顺序会在下次打开时对不上、悄悄失效。
      expect(
        courseOrderIdentity(course.copyWith(location: 'B202', teacher: '李老师')),
        'id:abc',
      );
    });

    test('没有 id 时退回字段指纹，字段变了身份就变', () {
      final course = _course(title: '高等数学');
      final identity = courseOrderIdentity(course);
      expect(identity, startsWith('k:'));
      expect(
        courseOrderIdentity(course.copyWith(title: '线性代数')),
        isNot(identity),
      );
    });
  });

  group('courseOverlapGroupKey', () {
    test('与组内顺序无关：同一批课程怎么排都是同一个键', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      expect(courseOverlapGroupKey([a, b]), courseOverlapGroupKey([b, a]));
    });

    test('换了一门课（不同周次 / 学期的组合）就是另一个键', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      final c = _course(id: 'c');
      expect(
        courseOverlapGroupKey([a, b]),
        isNot(courseOverlapGroupKey([a, c])),
      );
    });
  });

  group('applyCourseOverlapOrder', () {
    test('存档里的课程按存档顺序排到前面', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      final c = _course(id: 'c');
      final ordered = applyCourseOverlapOrder(
        [a, b, c],
        [courseOrderIdentity(c), courseOrderIdentity(a)],
      );
      expect(ordered.map((course) => course.id), ['c', 'a', 'b']);
    });

    test('存档为空时原样返回（没排过顺序就保持默认排序）', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      expect(applyCourseOverlapOrder([a, b], null), [a, b]);
      expect(applyCourseOverlapOrder([a, b], const []), [a, b]);
    });

    test('只有一门课时原样返回', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      expect(applyCourseOverlapOrder([a], [courseOrderIdentity(b)]), [a]);
    });

    test('组合里新增课程时排在后面，不挤乱已排好的课', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      final added = _course(id: 'added');
      final ordered = applyCourseOverlapOrder(
        [a, added, b],
        [courseOrderIdentity(b), courseOrderIdentity(a)],
      );
      expect(ordered.map((course) => course.id), ['b', 'a', 'added']);
    });

    test('存档里已不在组合中的课程被忽略', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      final ordered = applyCourseOverlapOrder(
        [a, b],
        [courseOrderIdentity(b), 'id:已删除的课', courseOrderIdentity(a)],
      );
      expect(ordered.map((course) => course.id), ['b', 'a']);
    });
  });

  group('courseOverlapOrderOf', () {
    test('按展示顺序生成身份键列表（写回存档用）', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      expect(courseOverlapOrderOf([b, a]), ['id:b', 'id:a']);
    });

    test('生成的顺序套回同一组课程能还原（存档格式闭环）', () {
      final a = _course(id: 'a');
      final b = _course(id: 'b');
      final displayed = [b, a];
      expect(
        applyCourseOverlapOrder([a, b], courseOverlapOrderOf(displayed)),
        displayed,
      );
    });
  });
}
