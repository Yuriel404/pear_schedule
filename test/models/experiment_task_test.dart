import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/experiment_task.dart';

void main() {
  ExperimentTask parse({
    String when = '',
    String course = '[未完成][01020501]单片机原理及应用:2学分8学时',
    String action = '',
  }) {
    return ExperimentTask.parse(
      semester: '2026-2027-1',
      courseLabel: course,
      index: '1',
      name: '伯努利实验',
      hours: '2',
      teacher: '薛海峰',
      when: when,
      place: '401栋209',
      action: action,
    );
  }

  group('ExperimentTask.parse 时间字段', () {
    test('标准格式', () {
      final task = parse(when: '2026-10-26 20:40-22:10 第10周星期一13-晚上2节 (实验:2026-11-30)');
      expect(task.date, DateTime(2026, 10, 26));
      expect(task.startTime, '20:40');
      expect(task.endTime, '22:10');
      expect(task.week, 10);
      expect(task.weekday, 1);
      expect(task.period, '13-晚上2节');
      expect(task.reportDue, '2026-11-30');
      expect(task.scheduled, isTrue);
      expect(task.timeRange, '20:40-22:10');
    });

    test('星期天要能识别，服务端写的是「天」不是「日」', () {
      final task = parse(when: '2026-11-15 08:00-09:35 第12周星期天1-2节');
      expect(task.weekday, 7);
      expect(task.weekdayLabel, '周日');
      expect(task.startTime, '08:00');
    });

    test('星期日照样识别', () {
      expect(parse(when: '2026-11-15 08:00-09:35 第12周星期日1-2节').weekday, 7);
    });

    test('时刻不补零时统一成两位', () {
      final task = parse(when: '2026-11-02 14:0-15:35 第10周星期一6-6节');
      expect(task.startTime, '14:00');
      expect(task.endTime, '15:35');
    });

    test('节次是自然语言时原样保留', () {
      expect(
        parse(when: '2026-12-05 13:05-16:35 第15周星期六中午2节-8节').period,
        '中午2节-8节',
      );
      expect(
        parse(when: '2026-04-11 13:05-13:50 第6周星期六中午2节-中午2节').period,
        '中午2节-中午2节',
      );
    });

    test('未排课时没有日期', () {
      final task = parse(when: '');
      expect(task.date, isNull);
      expect(task.scheduled, isFalse);
      expect(task.reportDue, '');
    });

    test('只有报告截止日期时仍算未排课', () {
      final task = parse(when: '点击查看时间 (实验:2026-11-19)');
      expect(task.scheduled, isFalse);
      expect(task.reportDue, '2026-11-19');
    });
  });

  group('ExperimentTask.parse 课程标签', () {
    test('拆出课程号与课程名', () {
      final task = parse();
      expect(task.courseCode, '01020501');
      expect(task.courseName, '单片机原理及应用');
    });

    test('已完成前缀不影响解析', () {
      final task = parse(course: '[已完成][01224103]机械设计基础（Ⅱ）:3学分6学时');
      expect(task.courseCode, '01224103');
      expect(task.courseName, '机械设计基础（Ⅱ）');
    });

    test('没有课程号时整段当课程名', () {
      final task = parse(course: '开放实验');
      expect(task.courseCode, '');
      expect(task.courseName, '开放实验');
    });
  });

  group('ExperimentSnapshot.upcoming', () {
    test('只保留今天及以后的任务', () {
      final today = DateTime.now();
      final past = ExperimentTask.parse(
        semester: '2026-2027-1',
        courseLabel: '[x][00000001]旧课:1学分1学时',
        index: '1',
        name: '旧实验',
        hours: '2',
        teacher: '',
        when: '${today.year - 1}-01-01 08:00-09:35 第1周星期一1-2节',
        place: '',
        action: '',
      );
      final future = ExperimentTask.parse(
        semester: '2026-2027-1',
        courseLabel: '[x][00000002]新课:1学分1学时',
        index: '2',
        name: '新实验',
        hours: '2',
        teacher: '',
        when:
            '${today.year + 1}-01-01 08:00-09:35 第1周星期一1-2节',
        place: '',
        action: '',
      );
      final snapshot = ExperimentSnapshot(
        semesters: const [],
        tasks: [past, future],
        semester: '2026-2027-1',
      );
      expect(snapshot.upcoming.map((t) => t.name), ['新实验']);
    });
  });
}
