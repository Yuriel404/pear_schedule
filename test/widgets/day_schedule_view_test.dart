import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/widgets/day_schedule_view.dart';

final _viewDate = DateTime(2026, 10, 22);

CourseBlockData _course({
  String title = '电机学',
  String location = 'IV-A102',
  String note = '',
  CourseDataSource source = CourseDataSource.remote,
  int startSection = 0,
  int sectionCount = 1,
  Color color = const Color(0xFF9A8AE6),
}) {
  return CourseBlockData(
    source: source,
    title: title,
    note: note,
    location: location,
    teacher: '任课教师',
    dayIndex: 3,
    startSection: startSection,
    sectionCount: sectionCount,
    color: color,
    activeWeeks: const [1],
  );
}

Future<void> _pumpView(
  WidgetTester tester, {
  required List<CourseBlockData> courses,
  required DateTime now,
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  ValueChanged<CourseBlockData>? onCourseTap,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9A8AE6),
          brightness: brightness,
        ),
        useMaterial3: true,
      ),
      home: Scaffold(
        body: DayScheduleView(
          courses: courses,
          date: _viewDate,
          dayIndex: 3,
          currentWeek: 1,
          onRefresh: () async {},
          onCourseTap: onCourseTap,
          nowProvider: () => now,
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _disposeView(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
}

void main() {
  testWidgets('显示正在上课、倒计时和下一门课程', (tester) async {
    await _pumpView(
      tester,
      courses: [
        _course(),
        _course(title: '自动控制原理', location: 'II-102', startSection: 3),
      ],
      now: DateTime(2026, 10, 22, 8, 20),
    );

    expect(find.text('正在上课'), findsOneWidget);
    expect(find.textContaining('距下课'), findsOneWidget);
    expect(find.textContaining('下一门：自动控制原理'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _disposeView(tester);
  });

  testWidgets('关闭本节提醒后状态切换不复活，并支持撤销', (tester) async {
    await _pumpView(
      tester,
      courses: [
        _course(),
        _course(title: '自动控制原理', startSection: 3),
      ],
      now: DateTime(2026, 10, 22, 8, 20),
    );

    await tester.tap(find.byTooltip('关闭本节提醒'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在上课'), findsNothing);
    expect(find.text('已关闭本节提醒'), findsOneWidget);

    final action = tester.widget<SnackBarAction>(find.byType(SnackBarAction));
    expect(action.label, '撤销');
    action.onPressed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在上课'), findsOneWidget);

    await _disposeView(tester);
  });

  testWidgets('考试和自定义日程使用各自徽标与考试原始时间', (tester) async {
    await _pumpView(
      tester,
      courses: [
        _course(
          title: '电路原理',
          note: '考试时间 10:00-10:30 · 座位 A-12',
          source: CourseDataSource.exam,
          startSection: 3,
          sectionCount: 2,
          color: const Color(0xFFF6B38A),
        ),
        _course(
          title: '社团活动',
          source: CourseDataSource.custom,
          startSection: 5,
          color: const Color(0xFF8FD3C7),
        ),
      ],
      now: DateTime(2026, 10, 22, 12, 0),
    );

    expect(find.text('考试'), findsOneWidget);
    expect(find.text('日程'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('10:30'), findsOneWidget);
    expect(find.textContaining('下一项日程：社团活动'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _disposeView(tester);
  });

  testWidgets('320px 窄屏深色模式无布局溢出', (tester) async {
    await _pumpView(
      tester,
      courses: [
        _course(
          title: '毛泽东思想和中国特色社会主义理论体系概论（实践环节）',
          location: '第四教学楼 A 区 102 智慧教室',
          note: '请携带教材和实验报告',
        ),
        _course(title: '自动控制原理', location: '第二教学楼 102', startSection: 3),
      ],
      now: DateTime(2026, 10, 22, 8, 20),
      size: const Size(320, 720),
      brightness: Brightness.dark,
    );

    expect(find.text('正在上课'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _disposeView(tester);
  });

  testWidgets('点击日视图课程卡会触发共享详情回调', (tester) async {
    CourseBlockData? tapped;
    await _pumpView(
      tester,
      courses: [_course()],
      now: DateTime(2026, 10, 22, 8, 20),
      onCourseTap: (course) => tapped = course,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(InkWell),
        matching: find.text('电机学'),
      ),
    );
    await tester.pump();

    expect(tapped?.title, '电机学');
    expect(tapped?.location, 'IV-A102');

    await _disposeView(tester);
  });

  testWidgets('15 分钟空档不显示', (tester) async {
    await _pumpView(
      tester,
      courses: [
        _course(
          title: '阶段测验',
          note: '考试时间 09:20-10:25',
          source: CourseDataSource.exam,
          startSection: 2,
        ),
        _course(title: '自动控制原理', startSection: 3),
      ],
      now: DateTime(2026, 10, 22, 7, 0),
    );

    expect(find.textContaining('空闲 15 分钟'), findsNothing);
    expect(tester.takeException(), isNull);

    await _disposeView(tester);
  });

  testWidgets('覆盖午休的空档显示午休且重叠课程不误报空闲', (tester) async {
    await _pumpView(
      tester,
      courses: [
        _course(title: '连续课程', startSection: 0, sectionCount: 5),
        _course(title: '内嵌短课', startSection: 1),
        _course(title: '下午课程', startSection: 5),
      ],
      now: DateTime(2026, 10, 22, 7, 0),
    );

    expect(find.text('午休 · 1 小时 45 分钟'), findsOneWidget);
    expect(find.textContaining('空闲 4 小时 25 分钟'), findsNothing);
    expect(tester.takeException(), isNull);

    await _disposeView(tester);
  });
}
