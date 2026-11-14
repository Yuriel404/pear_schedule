import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/course_color_preference.dart';

CourseBlockData _course({
  String id = '',
  String title = '数据结构',
  String teacher = '张老师',
  String code = '',
  CourseDataSource source = CourseDataSource.remote,
}) {
  return CourseBlockData(
    id: id,
    source: source,
    title: title,
    location: 'I-201',
    teacher: teacher,
    courseCode: code,
    dayIndex: 0,
    startSection: 0,
    sectionCount: 2,
    color: Colors.blue,
    activeWeeks: const [1],
  );
}

void main() {
  test('有课程号时所有上课格子共用同一个颜色键', () {
    final first = _course(code: '10063001');
    final second = CourseBlockData(
      id: 'another-block',
      title: first.title,
      location: 'I-301',
      teacher: first.teacher,
      courseCode: first.courseCode,
      dayIndex: 2,
      startSection: 4,
      sectionCount: 2,
      color: Colors.green,
      activeWeeks: const [2],
    );

    expect(courseColorIdentity(first), 'code:10063001');
    expect(courseColorIdentity(second), courseColorIdentity(first));
  });

  test('无课程号时自定义课程优先使用本地 id，其它课程使用名称与教师', () {
    expect(
      courseColorIdentity(
        _course(id: 'custom-1', source: CourseDataSource.custom),
      ),
      'id:custom-1',
    );
    expect(
      courseColorIdentity(_course(title: '大学英语（一）', teacher: '李老师')),
      courseColorIdentityForName(courseName: '大学英语(一)', teacher: '李老师'),
    );
  });
}
