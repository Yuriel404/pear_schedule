import 'package:njust_schedule/data/agenda_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/widgets/day_agenda_view.dart';

/// 与 `test/widgets/apps_page_layout_test.dart` 同款的内存存档。
class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

// 用一个已经过去的日期：视图看今天时会启动 30 秒的「现在线」计时器，
// 测试里留着它会在结束时报 "A Timer is still pending"。
final _date = DateTime(2026, 11, 20);

AgendaEntry _entry({
  required String id,
  required String title,
  int? start,
  int? end,
  bool allDay = false,
  bool todo = false,
}) {
  return AgendaEntry(
    id: id,
    kind: todo ? AgendaEntryKind.todo : AgendaEntryKind.event,
    title: title,
    date: _date,
    startMinute: start,
    endMinute: todo ? null : end,
    allDay: allDay,
    createdAt: _date,
  );
}

CourseBlockData _course() {
  return CourseBlockData(
    title: '数据结构',
    location: '教二-315',
    teacher: '周老师',
    courseCode: '21420102',
    dayIndex: 4,
    startSection: 0,
    sectionCount: 2,
    color: const Color(0xFF8DB6F7),
    activeWeeks: const [1, 2, 3, 4, 5],
  );
}

void main() {
  Future<AppDependencies> pumpView(
    WidgetTester tester, {
    required List<AgendaEntry> timed,
    required List<AgendaEntry> allDay,
    List<CourseBlockData> courses = const [],
    ValueChanged<AgendaEntry>? onEntryTap,
    ValueChanged<AgendaEntry>? onEntryToggle,
    ValueChanged<CourseBlockData>? onCourseTap,
  }) async {
    tester.view.physicalSize = const Size(360, 800) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      // 日程仓库在移动端走 Drift：测试里给一个内存库，不碰真实文件。
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScope(
            dependencies: dependencies,
            child: SizedBox(
              width: 360,
              height: 640,
              child: DayAgendaView(
                date: _date,
                courses: courses,
                timedEntries: timed,
                allDayEntries: allDay,
                onEntryTap: onEntryTap,
                onEntryToggle: onEntryToggle,
                onCourseTap: onCourseTap,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 依赖里有 2 秒的延迟任务，走完它避免残留计时器。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    return dependencies;
  }

  testWidgets('课程与带时刻的日程都画在时间轴上', (tester) async {
    await pumpView(
      tester,
      courses: [_course()],
      timed: [_entry(id: 'e1', title: '小组讨论', start: 14 * 60, end: 15 * 60)],
      allDay: const [],
    );

    expect(find.text('数据结构'), findsOneWidget);
    expect(find.text('小组讨论'), findsOneWidget);
    // 时间标签与课程地点同时可见。
    expect(find.text('14:00-15:00'), findsOneWidget);
    expect(find.text('教二-315'), findsOneWidget);
  });

  testWidgets('全天条目进顶部固定区，不进时间轴', (tester) async {
    await pumpView(
      tester,
      timed: const [],
      allDay: [
        _entry(id: 'a1', title: '交实验报告', allDay: true),
        _entry(id: 't1', title: '还书', todo: true),
      ],
    );

    expect(find.text('交实验报告'), findsOneWidget);
    expect(find.text('还书'), findsOneWidget);
  });

  testWidgets('点击日程触发回调', (tester) async {
    AgendaEntry? tapped;
    await pumpView(
      tester,
      timed: [_entry(id: 'e1', title: '小组讨论', start: 14 * 60, end: 15 * 60)],
      allDay: const [],
      onEntryTap: (entry) => tapped = entry,
    );

    await tester.tap(find.text('小组讨论'));
    await tester.pumpAndSettle();

    expect(tapped?.id, 'e1');
  });

  testWidgets('点击课程触发课程回调', (tester) async {
    CourseBlockData? tapped;
    await pumpView(
      tester,
      courses: [_course()],
      timed: const [],
      allDay: const [],
      onCourseTap: (course) => tapped = course,
    );

    await tester.tap(find.text('数据结构'));
    await tester.pumpAndSettle();

    expect(tapped?.title, '数据结构');
  });

  testWidgets('勾选待办触发回调', (tester) async {
    AgendaEntry? toggled;
    await pumpView(
      tester,
      timed: [
        _entry(
          id: 't1',
          title: '交作业',
          // 放在首屏可见的时段：时间轴可滚动，屏幕外的块点击不到。
          start: 9 * 60,
          todo: true,
        ),
      ],
      allDay: const [],
      onEntryToggle: (entry) => toggled = entry,
    );

    // 待办卡片左侧的勾选圈没有文字，靠稳定 key 定位。
    await tester.tap(find.byKey(const ValueKey('agenda-todo-check-t1')));
    await tester.pumpAndSettle();

    expect(toggled?.id, 't1');
  });

  testWidgets('点击时间轴空白处按该位置给出开始时刻', (tester) async {
    int? picked;
    tester.view.physicalSize = const Size(360, 800) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      // 日程仓库在移动端走 Drift：测试里给一个内存库，不碰真实文件。
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScope(
            dependencies: dependencies,
            child: SizedBox(
              width: 360,
              height: 640,
              child: DayAgendaView(
                date: _date,
                courses: const [],
                timedEntries: const [],
                allDayEntries: const [],
                onEmptySlotTap: (minute) => picked = minute,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 依赖里有 2 秒的延迟任务，走完它避免残留计时器。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // 时间轴从 08:00 开始，1.15 像素每分钟：300 像素约合 08:00 之后 260 分钟。
    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked, greaterThanOrEqualTo(8 * 60));
    expect(picked, lessThanOrEqualTo(13 * 60));
    // 吸附到 5 分钟。
    expect(picked! % 5, 0);
  });

  testWidgets('同一天没有内容时仍然渲染时间刻度', (tester) async {
    await pumpView(tester, timed: const [], allDay: const []);

    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('22:00'), findsOneWidget);
  });
}
