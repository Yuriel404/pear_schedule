import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/schedule_page.dart';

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

String _dateKey(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

Future<AppDependencies> _pumpSchedule(
  WidgetTester tester,
  Size size, {
  required Map<String, Object?> seed,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final storage = _MemoryStorage()
    ..values.addAll(seed)
    ..values['custom_courses'] = jsonEncode([
      {
        'id': 'custom-test-1',
        'source': 'custom',
        'title': '测试课程',
        'location': '教一',
        'teacher': '',
        'dayIndex': 0,
        'startSection': 0,
        'sectionCount': 2,
        'color': 0xFF9A8AE6,
        'activeWeeks': [for (var week = 1; week <= 25; week++) week],
      },
    ]);
  final dependencies = AppDependencies(
    storage: storage,
    agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
  );
  addTearDown(dependencies.dispose);
  await dependencies.settingsRepository.restore();
  await dependencies.scheduleRepository.restore();
  await dependencies.agenda.ready;
  await tester.pumpWidget(
    AppScope(
      dependencies: dependencies,
      child: const MaterialApp(home: Scaffold(body: SchedulePage())),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  return dependencies;
}

void main() {
  // 开学日期设成 7 天前：当前周是第 2 周，默认选中的也是第 2 周。
  final today = DateTime.now();
  final start = DateTime(
    today.year,
    today.month,
    today.day,
  ).subtract(const Duration(days: 7));

  testWidgets('非本周显示「回本周」按钮与「非本周」状态，点按钮回到本周', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(390, 800),
      seed: {
        'user_agreement_accepted': true,
        'semester_start_date': _dateKey(start),
      },
    );
    final schedule = dependencies.schedule;
    expect(schedule.selectedWeek, 2);

    // 当前周不出现多余的「回本周」按钮，也没有「非本周」标注。
    expect(find.text('回本周'), findsNothing);
    expect(find.text('非本周'), findsNothing);

    // 翻到下一周：按钮写动作（回本周），周次控件写状态（非本周）。
    await tester.drag(
      find.byKey(const ValueKey('schedule-week-pager')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 3);
    expect(find.text('回本周'), findsOneWidget);
    expect(find.text('非本周'), findsOneWidget);

    // 点按钮回到当前周。
    await tester.tap(find.text('回本周'));
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 2);
    expect(find.text('回本周'), findsNothing);
    expect(find.text('非本周'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏工具条在非本周同样显示「回本周」', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(1024, 800),
      seed: {
        'user_agreement_accepted': true,
        'semester_start_date': _dateKey(start),
      },
    );
    final schedule = dependencies.schedule;
    expect(schedule.selectedWeek, 2);

    schedule.changeWeek(1);
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 3);
    expect(find.text('回本周'), findsOneWidget);
    expect(find.text('非本周'), findsOneWidget);

    await tester.tap(find.text('回本周'));
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 2);
    expect(find.text('非本周'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('周次条锚定在顶部横条下方，弹出不改变页面布局，滑动后吸附切周', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(390, 800),
      seed: {
        'user_agreement_accepted': true,
        'semester_start_date': _dateKey(start),
      },
    );
    final schedule = dependencies.schedule;
    final hero = find.byKey(const ValueKey('schedule-compact-hero'));
    final pager = find.byKey(const ValueKey('schedule-week-pager'));
    final heroBefore = tester.getRect(hero);
    final pagerBefore = tester.getRect(pager);

    await tester.tap(find.text('第 2 周').hitTestable());
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey('week-picker-panel'));
    expect(panel, findsOneWidget);
    final panelRect = tester.getRect(panel);
    expect(panelRect.top, closeTo(heroBefore.bottom + 6, 1));
    expect(panelRect.left, closeTo(heroBefore.left, 1));
    expect(panelRect.width, closeTo(heroBefore.width, 1));
    // Overlay 层不参与 Column 布局：课表区域与顶部横条原地不动。
    expect(tester.getRect(hero), heroBefore);
    expect(tester.getRect(pager), pagerBefore);

    final pageView = find.descendant(
      of: panel,
      matching: find.byType(PageView),
    );
    final pageWidth = tester.getSize(pageView).width * 0.26;
    await tester.drag(pageView, Offset(-pageWidth * 0.75, 0));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 3);

    // 点弹层外部关闭。
    await tester.tapAt(const Offset(200, 700));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
