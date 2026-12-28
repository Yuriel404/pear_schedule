import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/services/course_teacher_lookup.dart';

void main() {
  CourseBlockData course({
    required String title,
    required String teacher,
    String courseCode = '',
  }) {
    return CourseBlockData(
      title: title,
      location: '',
      teacher: teacher,
      courseCode: courseCode,
      dayIndex: 0,
      startSection: 0,
      sectionCount: 1,
      color: Colors.blue,
      activeWeeks: const [1],
    );
  }

  ExamEntry exam({
    String semester = '2026-2027-1',
    String courseCode = 'A001',
    String courseName = '高等数学',
  }) {
    return ExamEntry(
      semester: semester,
      courseCode: courseCode,
      courseName: courseName,
      examTime: '2099-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
    );
  }

  test('按学期和课程号优先命中课表对照表', () {
    final teacher = lookupExamTeacher(
      teacherOfCode: (semester, code) =>
          semester == '2026-2027-1' && code == 'A001' ? '张三' : null,
      currentSemester: '2026-2027-1',
      currentCourses: [course(title: '高等数学', teacher: '李四')],
      exam: exam(),
    );
    expect(teacher, '张三');
  });

  test('课程号查不到时按当前学期归一化课程名回退', () {
    final teacher = lookupExamTeacher(
      teacherOfCode: (semester, code) => null,
      currentSemester: '2026-2027秋学期',
      currentCourses: [course(title: '高等工程数学Ⅰ', teacher: '李四')],
      exam: exam(
        semester: '2026-2027秋学期',
        courseCode: '',
        courseName: '高等工程数学I',
      ),
    );
    expect(teacher, '李四');
  });

  test('同名但课程号不同的课表课程不会用于回退', () {
    final teacher = lookupExamTeacher(
      teacherOfCode: (semester, code) => null,
      currentSemester: '2026-2027-1',
      currentCourses: [
        course(title: '武器装备概论', teacher: '李四', courseCode: 'HX000019'),
      ],
      exam: exam(courseCode: '01095101', courseName: '武器装备概论'),
    );
    expect(teacher, isNull);
  });

  test('非当前学期不按课程名回退', () {
    final teacher = lookupExamTeacher(
      teacherOfCode: (semester, code) => null,
      currentSemester: '2026-2027-2',
      currentCourses: [course(title: '高等数学', teacher: '李四')],
      exam: exam(),
    );
    expect(teacher, isNull);
  });

  test('课表教师是未知占位时不返回', () {
    final teacher = lookupExamTeacher(
      teacherOfCode: (semester, code) => null,
      currentSemester: '2026-2027-1',
      currentCourses: [course(title: '高等数学', teacher: '未知')],
      exam: exam(),
    );
    expect(teacher, isNull);
  });
}
