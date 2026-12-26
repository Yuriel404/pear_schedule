import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/course_override.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/custom_courses_page.dart';

/// 自定义课程页顶部的「已编辑的教务课程」列表：能看到改了什么，也能逐条撤回。
void main() {
  testWidgets('列出修改记录、显示差异并可按段撤回', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final storage = _MemoryStorage();
    final first = _block(teacher: '王老师', weeks: const [1, 2, 3, 4]);
    final second = _block(
      teacher: '李老师',
      weeks: const [9, 10, 11, 12],
      location: 'Ⅳ-C102',
    );
    storage.values['online_courses'] = jsonEncode([
      first.toJson(),
      second.toJson(),
    ]);
    storage.values['course_overrides_v2'] = jsonEncode({
      'code:21420102|d0|b0': [
        CourseOverride(
          courseId: 'code:21420102|d0|b0',
          segmentWeeks: const [1, 2, 3, 4],
          title: '高分子物理',
          location: 'Ⅳ-C101',
          teacher: '王老师（改）',
          dayIndex: 0,
          startSection: 1,
          sectionCount: 2,
          activeWeeks: const [1, 2, 3, 4],
          updatedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
        ).toJson(),
      ],
    });

    final dependencies = AppDependencies(storage: storage);
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.scheduleRepository.restore();

    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: CustomCoursesPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已编辑的教务课程'), findsOneWidget);
    expect(find.text('1 条'), findsOneWidget);
    expect(find.text('高分子物理'), findsOneWidget);
    // 差异逐项列出：只有教师变了；原值与本地值分两行展示，不用箭头串在一行。
    expect(find.text('上课教师'), findsOneWidget);
    expect(find.text('王老师'), findsOneWidget);
    expect(find.text('王老师（改）'), findsOneWidget);
    expect(find.textContaining('→'), findsNothing);
    expect(find.textContaining('这些课程在本地被改过'), findsNothing);
    // 卡片头显示的是本地生效后的周次。
    expect(find.text('第 1-4 周'), findsOneWidget);

    await tester.tap(find.text('撤回'));
    await tester.pumpAndSettle();
    expect(find.text('撤回修改'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('撤回'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已编辑的教务课程'), findsNothing);
    expect(dependencies.scheduleRepository.courseOverrideEntries, isEmpty);
    final restored = dependencies.scheduleRepository.scheduleCourses
        .firstWhere((course) => course.activeWeeks.contains(9));
    expect(restored.teacher, '李老师');

    await tester.pump(const Duration(seconds: 3));
  });
}

CourseBlockData _block({
  required String teacher,
  required List<int> weeks,
  String location = 'Ⅳ-C101',
}) {
  return CourseBlockData(
    source: CourseDataSource.remote,
    title: '高分子物理',
    location: location,
    teacher: teacher,
    courseCode: '21420102',
    credit: '3',
    dayIndex: 0,
    startSection: 1,
    sectionCount: 2,
    color: const Color(0xFF9A8AE6),
    activeWeeks: weeks,
  );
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
