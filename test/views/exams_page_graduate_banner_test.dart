import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/repositories/exams_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/exams_page.dart';

/// 研究生考试页要给出「特别提示」与官网直达入口；本科生看不到这一块。
void main() {
  ExamEntry upcoming() {
    final now = DateTime.now().add(const Duration(days: 2));
    String two(int n) => n.toString().padLeft(2, '0');
    final time =
        '${now.year}-${two(now.month)}-${two(now.day)} 16:00~18:00';
    return ExamEntry(
      semester: '2026-2027秋学期',
      courseCode: '',
      courseName: '综合英语、进阶英语学术写作',
      examTime: time,
      examRoom: 'I-106',
      seatNumber: '32',
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'exams_disclaimer_accepted_v1': true,
    });
  });

  Future<AppDependencies> pumpPage(WidgetTester tester, String username) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final storage = _MemoryStorage();
    await storage.setString('saved_username', username);
    await storage.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([upcoming().toJson()]),
    );
    final dependencies = AppDependencies(storage: storage);
    await dependencies.account.restore();
    await dependencies.examsRepository.restore();

    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: ExamsPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    return dependencies;
  }

  Future<void> disposePage(
    WidgetTester tester,
    AppDependencies dependencies,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    dependencies.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('研究生账号显示特别提示与查看官网按钮', (tester) async {
    final dependencies = await pumpPage(tester, '126110011292');

    expect(find.text('特别提示'), findsOneWidget);
    expect(find.text('查看官网'), findsOneWidget);
    expect(find.textContaining('研究生院官网通知'), findsOneWidget);

    await disposePage(tester, dependencies);
  });

  testWidgets('本科生账号不显示特别提示', (tester) async {
    final dependencies = await pumpPage(tester, '924101760437');

    expect(find.text('特别提示'), findsNothing);
    expect(find.text('查看官网'), findsNothing);

    await disposePage(tester, dependencies);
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
