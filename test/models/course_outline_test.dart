import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_outline.dart';

void main() {
  group('课程大纲 JSON', () {
    test('解析基础信息、大纲、章节、教材与章节学时', () {
      final data = CourseOutlineData.fromJson({
        'code': '10063001',
        'slug': '10063001',
        'name': '数据结构',
        'nameEn': 'Data Structure',
        'credit': 2,
        'dept': '自动化学院',
        'active': true,
        'hasOutline': true,
        'seq': 7470,
        'outline': {
          'teacher': '苏智勇',
          'totalHours': 32,
          'goals': ['目标一', '目标二'],
          'intro': '课程简介',
          'examWeight': '平时 20%；考试 80%',
        },
        'chapters': [
          {
            'no': 1,
            'title': '绪论',
            'hours': {
              'lecture': 2,
              'lab': 0,
              'pc': 0,
              'practice': 0,
              'extra': 0,
              'total': 2,
            },
          },
        ],
        'books': [
          {
            'title': '数据结构（C语言版）',
            'editor': '严蔚敏',
            'isbn': '9787115576668',
            'press': '人民邮电出版社',
            'year': '2021',
          },
        ],
        'labs': [
          {'name': '线性表实验', 'content': '实现顺序表', 'hours': 2},
        ],
      });

      expect(data.code, '10063001');
      expect(data.displayName, '数据结构');
      expect(data.credit, '2');
      expect(data.sequence, 7470);
      expect(data.hasOutline, isTrue);
      expect(data.outline!.teacher, '苏智勇');
      expect(data.outline!.goals, ['目标一', '目标二']);
      expect(data.chapters.single.hours.label, '讲课 2 · 合计 2');
      expect(data.books.single.subtitle, contains('ISBN 9787115576668'));
      expect(data.labs.single.title, '线性表实验');
    });

    test('课程存在但没有大纲时仍保留基础信息', () {
      final data = CourseOutlineData.fromJson({
        'code': 'A001',
        'name': '无纲课程',
        'active': false,
      });

      expect(data.hasOutline, isFalse);
      expect(data.displayName, '无纲课程');
      expect(data.active, isFalse);
    });

    test('缺少编号和名称时拒绝解析', () {
      expect(
        () => CourseOutlineData.fromJson({'slug': 'x'}),
        throwsFormatException,
      );
    });
  });
}
