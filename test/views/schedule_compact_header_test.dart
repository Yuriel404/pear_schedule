import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/repositories/feature_guide_store.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/schedule_page.dart';

/// 登录请求停在这里不返回，用来观察登录进行中的课表抬头。
class _BlockingLoginService extends NjustJwcService {
  final Completer<bool> gate = Completer<bool>();

  @override
  Future<bool> login({
    required String username,
    required String password,
    String captcha = '',
    required bool isGraduateAccount,
    bool continueSingleSession = false,
    bool forceFreshAuth = false,
  }) => gate.future;
}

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

Future<AppDependencies> _pumpSchedule(
  WidgetTester tester,
  Size size, {
  Map<String, Object?> seed = const {},
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final storage = _MemoryStorage()..values.addAll(seed);
  final dependencies = AppDependencies(
    storage: storage,
    agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
  );
  addTearDown(dependencies.dispose);
  await dependencies.settingsRepository.restore();
  await dependencies.scheduleRepository.restore();
  await dependencies.agenda.ready;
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
  testWidgets('极简课表抬头默认关闭，开启后换成无卡片抬头', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(360, 800),
      seed: {
        'schedule_minimal_header_enabled': true,
        'semester_name': '2026-2027-1',
        'student_name': '张三（2021123456）',
      },
    );

    expect(find.byKey(const ValueKey('schedule-compact-hero')), findsNothing);
    expect(
      find.byKey(const ValueKey('schedule-minimal-header')),
      findsOneWidget,
    );
    expect(find.text('第 ${dependencies.schedule.selectedWeek} 周'), findsOneWidget);
    expect(find.text('2026-2027-1'), findsOneWidget);
    expect(find.text('张三（2021123456）'), findsOneWidget);
    expect(find.text('今天'), findsNothing);
    expect(find.text('已同步'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('极简课表抬头的宽屏版本保留视图切换但不显示今天', (tester) async {
    await _pumpSchedule(
      tester,
      const Size(1000, 800),
      seed: {'schedule_minimal_header_enabled': true},
    );

    expect(
      find.byKey(const ValueKey('schedule-minimal-wide-header')),
      findsOneWidget,
    );
    expect(find.text('周'), findsOneWidget);
    expect(find.text('单日'), findsOneWidget);
    expect(find.text('整学期'), findsOneWidget);
    expect(find.text('今天'), findsNothing);
    expect(find.text('已同步'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏顶部信息条压到一行，不再占近一屏', (tester) async {
    await _pumpSchedule(tester, const Size(360, 800));

    final hero = find.byKey(const ValueKey('schedule-compact-hero'));
    expect(hero, findsOneWidget);
    expect(tester.getSize(hero).height, lessThanOrEqualTo(64));
  });

  testWidgets('未设置开学日期时，提示条与顶部信息条同宽', (tester) async {
    await _pumpSchedule(tester, const Size(360, 800));

    final hero = find.byKey(const ValueKey('schedule-compact-hero'));
    final button = find.widgetWithText(OutlinedButton, '设置开学日期');
    expect(hero, findsOneWidget);
    expect(button, findsOneWidget);

    final heroRect = tester.getRect(hero);
    final buttonRect = tester.getRect(button);
    expect(buttonRect.left, closeTo(heroRect.left, 0.6));
    expect(buttonRect.right, closeTo(heroRect.right, 0.6));
  });

  testWidgets('自动登录期间抬头显示同步中，不显示本地自定义课表', (tester) async {
    tester.view.physicalSize = const Size(360, 800) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    const studentId = '923106840101';
    final storage = _MemoryStorage()
      ..values['saved_username'] = studentId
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
    final api = _BlockingLoginService();
    final dependencies = AppDependencies(
      storage: storage,
      api: api,
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.scheduleRepository.restore();
    await dependencies.agenda.ready;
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

    final pending = dependencies.account.login(
      username: studentId,
      password: 'pw',
      isGraduateAccount: false,
    );
    for (var i = 0; i < 20 && find.text('同步中…').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('同步中…'), findsOneWidget);
    expect(find.text('本地自定义课表'), findsNothing);

    // 登录未完成时，自定义课程仍然保留在本地，只是抬头不再宣称当前是本地课表。
    expect(find.text('测试课程'), findsWidgets);

    api.gate.complete(false);
    await pending;
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('本地自定义课表'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('学期与姓名左对齐，姓名学号整块可点', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(360, 800),
      seed: {'student_name': '张三（2021123456）'},
    );

    final title = find.text('本地自定义课表');
    final name = find.text('张三（2021123456）');
    final eye = find.byIcon(Icons.visibility_outlined);
    expect(title, findsOneWidget);
    expect(name, findsOneWidget);
    expect(eye, findsOneWidget);
    // 姓名文字与上方学期/标题共用一个左边缘，眼睛在姓名右侧。
    expect(
      tester.getTopLeft(name).dx,
      closeTo(tester.getTopLeft(title).dx, 0.6),
    );
    expect(tester.getCenter(eye).dx, greaterThan(tester.getCenter(name).dx));

    // 点击文字（而非小眼睛）也要整个区域一起响应。
    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(find.text('以后也不显示姓名学号？'), findsOneWidget);
    expect(find.text('仅本次'), findsOneWidget);
    expect(find.text('以后不显示'), findsOneWidget);

    await tester.tap(find.text('仅本次'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    expect(find.textContaining('2021123456'), findsNothing);
    expect(dependencies.settingsRepository.showStudentNameInSchedule, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('确认以后不显示后，姓名学号从课表页消失', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(360, 800),
      seed: {'student_name': '张三（2021123456）'},
    );

    await tester.tap(find.text('张三（2021123456）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('以后不显示'));
    await tester.pumpAndSettle();

    expect(dependencies.settingsRepository.showStudentNameInSchedule, isFalse);
    expect(find.textContaining('张三'), findsNothing);
    expect(find.byIcon(Icons.visibility_outlined), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    expect(tester.takeException(), isNull);

    // 从设置重新打开后，姓名学号应重新出现（会话内的临时打码不残留）。
    await dependencies.settingsRepository.setShowStudentNameInSchedule(true);
    await tester.pumpAndSettle();
    expect(find.text('张三（2021123456）'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    // 设置变化会触发周次变化提醒的防抖刷新，走完定时器再结束。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('设置关闭后在课表页隐藏整块身份信息', (tester) async {
    final dependencies = await _pumpSchedule(
      tester,
      const Size(360, 800),
      seed: {'student_name': '张三（2021123456）'},
    );
    expect(find.text('张三（2021123456）'), findsOneWidget);

    await dependencies.settingsRepository.setShowStudentNameInSchedule(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('张三'), findsNothing);
    expect(find.byIcon(Icons.visibility_outlined), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('宽屏工具条：眼睛在姓名学号右侧，点姓名也能打码', (tester) async {
    await _pumpSchedule(
      tester,
      const Size(1000, 800),
      seed: {'student_name': '张三（2021123456）'},
    );

    final name = find.text('张三（2021123456）');
    final eye = find.byIcon(Icons.visibility_outlined);
    expect(name, findsOneWidget);
    expect(eye, findsOneWidget);
    expect(tester.getCenter(eye).dx, greaterThan(tester.getCenter(name).dx));

    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(find.text('以后也不显示姓名学号？'), findsOneWidget);
    await tester.tap(find.text('仅本次'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2021123456'), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
