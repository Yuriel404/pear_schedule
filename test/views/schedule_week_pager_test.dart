import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/repositories/feature_guide_store.dart';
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
  // 首次引导另有专门用例；这里先标记已看过，避免遮罩拦住既有交互。
  for (final feature in FeatureGuideStore.features) {
    await dependencies.featureGuides.markSeen(feature.key);
  }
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

  testWidgets('非本周在周次选择器旁显示「回本周」按钮，点击回到本周', (tester) async {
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

    // 本周时没有「回本周」入口，也没有「非本周」标注。
    expect(find.text('回本周'), findsNothing);
    expect(find.text('回到本周'), findsNothing);
    expect(find.text('非本周'), findsNothing);

    // 翻到下一周：标注「非本周」并出现「回本周」按钮。
    await tester.drag(
      find.byKey(const ValueKey('schedule-week-pager')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 3);
    expect(find.text('非本周'), findsOneWidget);
    expect(find.text('回本周'), findsOneWidget);

    await tester.tap(find.text('回本周').hitTestable());
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 2);
    expect(find.text('非本周'), findsNothing);
    expect(find.text('回本周'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏工具条在非本周显示「回本周」按钮', (tester) async {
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
    expect(find.text('非本周'), findsOneWidget);
    expect(find.text('回本周'), findsOneWidget);
    expect(find.text('今天'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('周次条锚定在顶部横条下方，整组滑动后点击选中并自动收起', (tester) async {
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final panel = find.byKey(const ValueKey('week-picker-panel'));
    expect(panel, findsOneWidget);
    final midRect = tester.getRect(panel);
    await tester.pumpAndSettle();

    // 浮层从顶部轻微放大、下移进入；动画结束后落在横条下方。
    final panelRect = tester.getRect(panel);
    expect(midRect.width, lessThan(panelRect.width));
    expect(midRect.top, lessThan(panelRect.top));
    expect(panelRect.top, closeTo(heroBefore.bottom + 6, 1));
    expect(panelRect.left, closeTo(heroBefore.left, 1));
    expect(panelRect.width, closeTo(heroBefore.width, 1));
    // 浮层走独立路由，不参与 Column 布局：课表区域与顶部横条原地不动。
    expect(tester.getRect(hero), heroBefore);
    expect(tester.getRect(pager), pagerBefore);

    final pageView = find.descendant(
      of: panel,
      matching: find.byType(PageView),
    );
    final pageWidth = tester.getSize(pageView).width;
    await tester.drag(pageView, Offset(-pageWidth * 0.75, 0));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();

    // 滑动一次翻过一整组五周，只浏览分组，不改选中周次也不收起。
    expect(schedule.selectedWeek, 2);
    expect(find.text('第 6 周').hitTestable(), findsOneWidget);

    // 点选这一组里的周次后切周并自动收起。
    await tester.tap(
      find.byKey(const ValueKey('week-picker-week-6')).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 6);
    expect(panel, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点按外部、外部滑动、下拉浮层或按 Esc 都能收回', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(390, 800),
      seed: {
        'user_agreement_accepted': true,
        'semester_start_date': _dateKey(start),
      },
    );
    final schedule = dependencies.schedule;
    final panel = find.byKey(const ValueKey('week-picker-panel'));
    Future<void> open() async {
      await tester.tap(find.text('第 2 周').hitTestable());
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
    }

    await open();
    await tester.tapAt(const Offset(200, 700));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(schedule.selectedWeek, 2);

    await open();
    await tester.dragFrom(const Offset(200, 700), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(schedule.selectedWeek, 2);

    await open();
    final panelRect = tester.getRect(panel);
    await tester.dragFrom(panelRect.center, const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(schedule.selectedWeek, 2);

    await open();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('距本周超过两周时点「回本周」也有翻页动画（不瞬跳）', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(390, 800),
      seed: {
        'user_agreement_accepted': true,
        'semester_start_date': _dateKey(start),
      },
    );
    final schedule = dependencies.schedule;
    // 先跳到第 10 周（距本周第 2 周差 8 周）。
    schedule.selectWeek(10);
    await tester.pumpAndSettle();
    expect(schedule.selectedWeek, 10);
    expect(find.text('回本周'), findsOneWidget);

    final pager = tester.widget<PageView>(
      find.byKey(const ValueKey('schedule-week-pager')),
    );
    final controller = pager.controller!;
    final before = controller.page!.round();
    expect(before, 9);

    await tester.tap(find.text('回本周').hitTestable());
    // 动画进行中：页面应是中间值，而不是已经落在目标页。
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    final mid = controller.page!;
    expect(mid, lessThan(before.toDouble()));
    expect(mid, greaterThan(1.0));

    await tester.pumpAndSettle();
    expect(controller.page!.round(), 1);
    expect(schedule.selectedWeek, 2);
    expect(tester.takeException(), isNull);
  });
}
