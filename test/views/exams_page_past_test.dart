import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/repositories/exams_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/exams_page.dart';

/// 已考完的考试不能从列表里消失：保留、划线、并且排在未来的考试之后。
void main() {
  testWidgets('已考完的考试继续显示并划线，未来的考试排在前面', (tester) async {
    SharedPreferences.setMockInitialValues({
      'exams_disclaimer_accepted_v1': true,
    });
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    String stamp(DateTime date) {
      String two(int n) => n.toString().padLeft(2, '0');
      return '${date.year}-${two(date.month)}-${two(date.day)} 09:00~11:00';
    }

    final now = DateTime.now();
    final past = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'P001',
      courseName: '已考完的课',
      examTime: stamp(now.subtract(const Duration(days: 3))),
      examRoom: 'A101',
      seatNumber: '1',
    );
    final future = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'F002',
      courseName: '未来的课',
      examTime: stamp(now.add(const Duration(days: 3))),
      examRoom: 'B202',
      seatNumber: '2',
    );

    final storage = _MemoryStorage();
    await storage.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([past.toJson(), future.toJson()]),
    );
    final dependencies = AppDependencies(storage: storage);
    await dependencies.examsRepository.restore();

    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: ExamsPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final pastTitle = find.text('已考完的课');
    final futureTitle = find.text('未来的课');
    expect(pastTitle, findsOneWidget);
    expect(futureTitle, findsOneWidget);

    final pastStyle = tester.widget<Text>(pastTitle).style;
    final futureStyle = tester.widget<Text>(futureTitle).style;
    expect(pastStyle?.decoration, TextDecoration.lineThrough);
    expect(futureStyle?.decoration, isNot(TextDecoration.lineThrough));

    // 未来的考试排在前，已考完的排在后面。
    expect(
      tester.getTopLeft(futureTitle).dy,
      lessThan(tester.getTopLeft(pastTitle).dy),
    );

    // 显式释放依赖里的定时器（小组件同步、诊断落盘等），避免测试结束时仍有
    // pending timer；tearDown 晚于框架的定时器检查。
    await tester.pumpWidget(const SizedBox.shrink());
    dependencies.dispose();
    await tester.pump(const Duration(seconds: 1));
  });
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
