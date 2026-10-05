import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/repositories/course_teacher_repository.dart';

CourseBlockData _course({
  required String code,
  required String teacher,
  String title = '形势与政策',
}) {
  return CourseBlockData(
    title: title,
    location: 'A101',
    teacher: teacher,
    courseCode: code,
    dayIndex: 0,
    startSection: 0,
    sectionCount: 1,
    color: const Color(0xFF9A8AE6),
    activeWeeks: const [1],
  );
}

void main() {
  group('课表 → 课程号教师对照', () {
    test('抽出课程号与教师；「未知」与空值都不进表', () {
      final map = LocalCourseTeacherRepository.courseTeacherMapOf([
        _course(code: '36600002', teacher: '张娜'),
        // 教务没给教师时课表里是「未知」：当成教师显示只会更难看。
        _course(code: '36600003', teacher: '未知'),
        _course(code: '', teacher: '李四'),
        _course(code: '36600004', teacher: ''),
      ]);

      expect(map, {'36600002': '张娜'});
    });

    test('同一课程号出现多次时保留第一个教师', () {
      // 成绩页按课程号查，保留第一次的教师，结果才稳定。
      final map = LocalCourseTeacherRepository.courseTeacherMapOf([
        _course(code: '36600002', teacher: '张娜'),
        _course(code: '36600002', teacher: '李四'),
      ]);

      expect(map['36600002'], '张娜');
    });

    test('课程名带分组（体育-篮球）不影响：只认课程号', () {
      final map = LocalCourseTeacherRepository.courseTeacherMapOf([
        _course(code: '36600002', teacher: '张娜', title: '体育-篮球'),
      ]);

      expect(map['36600002'], '张娜');
    });
  });
}
