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

  group('时间原文分段', () {
    test('标准格式切成四段', () {
      final task = parse(when: '2026-11-27 16:40-18:15 第14周星期五9-10节 (实验:2026-12-04)');
      expect(task.whenParts, [
        '2026-11-27',
        '16:40-18:15',
        '第14周星期五9-10节',
        '(实验:2026-12-04)',
      ]);
    });

    test('日期与时刻被服务端贴在一起时也能切开', () {
      final task = parse(when: '2026-12-0516:40-18:15 第15周星期六9-10节 (实验:2026-12-12)');
      expect(task.whenParts.first, '2026-12-05');
      expect(task.whenParts[1], '16:40-18:15');
    });

    test('没有报告截止日期时只出三段', () {
      final task = parse(when: '2026-11-15 08:00-09:35 第12周星期天1-2节');
      expect(task.whenParts, hasLength(3));
    });

    test('匹配不上时原样返回整串', () {
      final task = parse(when: '点击查看时间 (实验:2026-11-19)');
      expect(task.whenParts, ['点击查看时间 (实验:2026-11-19)']);
    });

    test('没有时间时返回空列表', () {
      expect(parse(when: '').whenParts, isEmpty);
    });
  });

  group('上课时间分行', () {
    test('日期时刻一行，周次星期节次一行', () {
      final task = parse(when: '2026-12-05 16:40-18:15 第15周星期六9-10节 (实验:2026-12-12)');
      expect(task.scheduleDateLine, '2026-12-05 16:40-18:15');
      expect(task.scheduleWeekLine, '第15周 星期六 9-10节');
    });

    test('左侧时间轴用短日期', () {
      final task = parse(when: '2026-12-05 16:40-18:15 第15周星期六9-10节');
      expect(task.shortDate, '12-05');
    });

    test('缺少时刻时不硬拼，退回原文', () {
      // 解析要求「日期 时刻」成对出现；只有周次时不做二次加工。
      final task = parse(when: '2026-11-15 第12周星期天1-2节');
      expect(task.date, isNull);
      expect(task.scheduleDateLine, '2026-11-15 第12周星期天1-2节');
      expect(task.scheduleWeekLine, '');
      expect(task.shortDate, '');
    });

    test('解析不出日期时退回原文首段', () {
      final task = parse(when: '点击查看时间 (实验:2026-11-19)');
      expect(task.scheduleDateLine, '点击查看时间 (实验:2026-11-19)');
      expect(task.scheduleWeekLine, '');
    });

    test('没有时间时为空串', () {
      expect(parse(when: '').scheduleDateLine, '');
      expect(parse(when: '').shortDate, '');
    });
  });

  group('课程状态与学分学时', () {
    test('未完成前缀与学分学时', () {
      final task = parse();
      expect(task.courseStatus, '未完成');
      expect(task.credits, '2');
      expect(task.courseHours, '8');
    });

    test('已完成前缀', () {
      final task = parse(course: '[已完成][01022201]工程流体力学基础:2学分4学时');
      expect(task.courseStatus, '已完成');
      expect(task.courseName, '工程流体力学基础');
      expect(task.credits, '2');
      expect(task.courseHours, '4');
    });

    test('小数学分', () {
      final task = parse(course: '[未完成][01094301]热工基础:1.5学分4学时');
      expect(task.credits, '1.5');
      expect(task.courseHours, '4');
    });

    test('没有学分学时后缀时留空', () {
      final task = parse(course: '[未完成][36240]开放实验');
      expect(task.courseName, '开放实验');
      expect(task.credits, '');
      expect(task.courseHours, '');
    });
  });

  group('ExperimentSnapshot 按课程聚合', () {
    ExperimentTask task({
      required String code,
      required String name,
      required String status,
      required String index,
      String when = '',
    }) {
      return ExperimentTask.parse(
        semester: '2026-2027-1',
        courseLabel: '[$status][$code]$name:2学分8学时',
        index: index,
        name: '实验$index',
        hours: '2',
        teacher: '',
        when: when,
        place: '',
        action: '',
      );
    }

    test('未完成课程排在已完成前面，组内按课程号排序', () {
      final snapshot = ExperimentSnapshot(
        semesters: const [],
        semester: '2026-2027-1',
        tasks: [
          task(code: '0200', name: '已完成课', status: '已完成', index: '1'),
          task(code: '0100', name: '未完成课B', status: '未完成', index: '1'),
          task(code: '0001', name: '未完成课A', status: '未完成', index: '1'),
        ],
      );
      expect(
        snapshot.courses.map((c) => c.name),
        ['未完成课A', '未完成课B', '已完成课'],
      );
      expect(snapshot.unfinishedCourses, hasLength(2));
      expect(snapshot.finishedCourses, hasLength(1));
    });

    test('同一门课的多个实验归到一张卡', () {
      final snapshot = ExperimentSnapshot(
        semesters: const [],
        semester: '2026-2027-1',
        tasks: [
          task(code: '01020501', name: '单片机原理及应用', status: '未完成', index: '1'),
          task(code: '01020501', name: '单片机原理及应用', status: '未完成', index: '2'),
        ],
      );
      expect(snapshot.courses, hasLength(1));
      expect(snapshot.courses.single.total, 2);
    });

    test('副标题不再出现「已排定」，没有完成的实验也不显示完成数', () {
      final snapshot = ExperimentSnapshot(
        semesters: const [],
        semester: '2026-2027-1',
        tasks: [
          task(
            code: '01020501',
            name: '单片机原理及应用',
            status: '未完成',
            index: '1',
            when: '2026-10-26 20:40-22:10 第10周星期一13-晚上2节',
          ),
          task(code: '01020501', name: '单片机原理及应用', status: '未完成', index: '2'),
        ],
      );
      final course = snapshot.courses.single;
      expect(course.scheduled, 1);
      expect(course.unscheduled, 1);
      expect(course.total, 2);
      expect(course.finishedCount, 0);
      expect(
        course.metaParts,
        ['01020501', '2 学分', '8 学时', '2 个实验'],
      );
    });

    test('有完成的实验时显示完成数', () {
      final snapshot = ExperimentSnapshot(
        semesters: const [],
        semester: '2026-2027-1',
        tasks: [
          ExperimentTask.parse(
            semester: '2026-2027-1',
            courseLabel: '[已完成][01022201]工程流体力学基础:2学分4学时',
            index: '1',
            name: '伯努利实验',
            hours: '2',
            teacher: '',
            when: '2026-10-26 20:40-22:10 第10周星期一13-晚上2节',
            place: '',
            action: '完成',
          ),
          ExperimentTask.parse(
            semester: '2026-2027-1',
            courseLabel: '[已完成][01022201]工程流体力学基础:2学分4学时',
            index: '2',
            name: '雷诺实验',
            hours: '2',
            teacher: '',
            when: '',
            place: '',
            action: '未开课',
          ),
        ],
      );
      final course = snapshot.courses.single;
      expect(course.finishedCount, 1);
      expect(course.metaParts.last, '已完成 1');
    });
  });
}
