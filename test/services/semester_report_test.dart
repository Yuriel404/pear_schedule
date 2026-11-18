import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/services/semester_report.dart';

void main() {
  CourseBlockData buildCourse({
    required String title,
    int dayIndex = 0,
    int startSection = 0,
    int sectionCount = 2,
    String location = '教三-201',
    String teacher = '刘老师',
    List<int> weeks = const [1, 2, 3],
  }) {
    return CourseBlockData(
      title: title,
      location: location,
      teacher: teacher,
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      color: const Color(0xFF9A8AE6),
      activeWeeks: weeks,
    );
  }

  test('空课表给出可读的空报告，而不是一堆 0 分项', () {
    final report = SemesterReport.fromCourses(const []);
    expect(report.isEmpty, isTrue);
    expect(report.metrics, isEmpty);
    expect(report.score, 0);
    expect(report.title, '待开学');
    expect(report.badges, isEmpty);
    expect(report.care, isNotEmpty);
  });

  test('课节、学时、早八按周次展开', () {
    final report = SemesterReport.fromCourses([
      // 08:00-09:35，3 周 → 6 节
      buildCourse(title: '高等数学', startSection: 0, sectionCount: 2),
    ]);
    expect(report.totalSessions, 6);
    expect(report.earlySessions, 3);
    // 95 分钟 × 3 周
    expect(report.totalMinutes, 95 * 3);
    expect(report.totalHoursText, '4.8');
    expect(report.earliestStartText, '08:00');
    expect(report.latestEndText, '09:35');
    expect(report.levelTotal, greaterThan(0));
  });

  test('六维里每个维度都能独立触发', () {
    final report = SemesterReport.fromCourses([
      // 早八 + 连堂 4 节 + 周末
      buildCourse(
        title: '结构力学',
        startSection: 0,
        sectionCount: 4,
        weeks: List.generate(12, (index) => index + 1),
      ),
      buildCourse(
        title: '体育',
        startSection: 5,
        sectionCount: 2,
        location: '体育馆',
        weeks: List.generate(12, (index) => index + 1),
      ),
      buildCourse(
        title: '形势与政策',
        dayIndex: 5,
        startSection: 2,
        sectionCount: 2,
        location: '第四教学楼-101',
        weeks: List.generate(12, (index) => index + 1),
      ),
    ]);
    final metrics = {for (final metric in report.metrics) metric.axis: metric};
    expect(metrics[ReportAxis.early]!.level, 3);
    expect(metrics[ReportAxis.chain]!.value, '4');
    expect(metrics[ReportAxis.weekend]!.level, 3);
    expect(metrics[ReportAxis.cross]!.value, '1');
    expect(report.crossBuildingCount, 1);
    expect(report.weekendCourseNames, contains('形势与政策'));
  });

  test('两小时以上的空档只在同一天的相邻课之间累计', () {
    final report = SemesterReport.fromCourses([
      buildCourse(title: '高等数学', startSection: 0, sectionCount: 2),
      // 08:00-09:35 之后是 14:00-15:35，空档 265 分钟
      buildCourse(title: '大学物理', startSection: 5, sectionCount: 2),
    ]);
    expect(report.gapCount, 3);
    expect(report.maxGapMinutes, 265);
    expect(report.peakSectionText, isNotEmpty);
  });

  test('称号稳定：同一份课表两次算出来一致', () {
    final courses = [
      buildCourse(title: '高等数学', startSection: 0, sectionCount: 4),
      buildCourse(title: '线性代数', dayIndex: 2, startSection: 5),
    ];
    final first = SemesterReport.fromCourses(courses);
    final second = SemesterReport.fromCourses(courses);
    expect(first.title, second.title);
    expect(first.titleNote, second.titleNote);
    expect(first.titleNote, isNotEmpty);
  });

  test('称号不冒犯：不使用贬义标签', () {
    final blocked = ['学渣', '废物', '社畜', '垃圾', '蠢', '懒虫', '流浪汉'];
    final samples = <List<CourseBlockData>>[
      [buildCourse(title: '高等数学', startSection: 0, sectionCount: 4)],
      [buildCourse(title: '体育', dayIndex: 6, startSection: 10)],
      [
        for (var day = 0; day < 7; day += 1)
          buildCourse(
            title: '课程$day',
            dayIndex: day,
            startSection: day.isEven ? 0 : 10,
            location: '第${day + 1}教学楼-10$day',
            weeks: const [1],
          ),
      ],
    ];
    for (final courses in samples) {
      final title = SemesterReport.fromCourses(courses).title;
      for (final word in blocked) {
        expect(title.contains(word), isFalse, reason: '称号「$title」含「$word」');
      }
    }
  });

  test('每天课节数恒为 7 项，顺序是周一到周日', () {
    final report = SemesterReport.fromCourses([
      buildCourse(title: '高等数学', dayIndex: 0),
      buildCourse(title: '大学英语', dayIndex: 4),
    ]);
    expect(report.dayLoad.length, 7);
    expect(report.dayLoad.first.name, '周一');
    expect(report.dayLoad.last.name, '周日');
    expect(report.dayLoad[0].isWeekend, isFalse);
    expect(report.dayLoad[6].isWeekend, isTrue);
    expect(report.activeDayCount, 2);
    expect(report.emptyWeekdayNames, ['周二', '周三', '周四']);
  });

  test('地点前缀被当作楼栋，据点按课节数排序', () {
    final report = SemesterReport.fromCourses([
      buildCourse(title: '高等数学', location: '教三-201', weeks: const [1, 2]),
      buildCourse(title: '大学物理', location: '教三-305', weeks: const [1]),
      buildCourse(title: '体育', location: '体育馆', weeks: const [1]),
    ]);
    expect(report.buildingCount, 2);
    expect(report.topRooms.first.room, '教三-201');
    expect(report.topRooms.first.sessions, 4);
  });

  test('课程按课名归类，顺序即优先级', () {
    final report = SemesterReport.fromCourses([
      buildCourse(title: '大学物理实验'),
      buildCourse(title: '高等数学'),
      buildCourse(title: '羽毛球'),
    ]);
    final names = report.categories.map((item) => item.name).toList();
    expect(names, contains('实验'));
    expect(names, contains('数理'));
    expect(names, contains('体育'));
  });
}
