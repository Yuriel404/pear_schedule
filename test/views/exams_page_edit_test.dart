import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/repositories/course_teacher_repository.dart';
import 'package:njust_schedule/repositories/exams_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/exams_page.dart';

/// 考试页的统一编辑入口：自建考试与教务考试（本科/研究生共用）走同一个菜单。
void main() {
  Future<AppDependencies> pumpPage(
    WidgetTester tester,
    _MemoryStorage storage, {
    Size size = const Size(390, 844),
  }) async {
    SharedPreferences.setMockInitialValues({
      'exams_disclaimer_accepted_v1': true,
    });
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(storage: storage);
    await dependencies.examsRepository.restore();
    await dependencies.courseTeachers.restore();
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

  testWidgets('教务考试：菜单统一提供编辑/原文/座位表/恢复，编辑只写覆盖值', (tester) async {
    const remote = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等数学',
      examTime: '2099-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
      overrideExamRoom: 'B202',
      note: '带计算器',
      noticeUrl: 'https://gs.njust.edu.cn/notice/1',
      sourceUrl: 'https://gs.njust.edu.cn/notice/1/checkin.xlsx',
    );
    final storage = _MemoryStorage();
    await storage.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([remote.toJson()]),
    );

    final dependencies = await pumpPage(tester, storage);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('B202'), findsOneWidget);
    expect(find.text('带计算器'), findsOneWidget);
    expect(find.text('已修改，与教务不一致：地点'), findsOneWidget);

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('查看原文'), findsOneWidget);
    expect(find.text('下载座位表'), findsOneWidget);
    expect(find.text('恢复教务值'), findsOneWidget);
    expect(find.text('删除'), findsNothing);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('编辑考试'), findsOneWidget);
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.at(0)).readOnly, isTrue);
    expect(tester.widget<TextField>(fields.at(1)).controller?.text, 'B202');
    expect(tester.widget<TextField>(fields.at(3)).controller?.text, '带计算器');

    await tester.enterText(fields.at(1), 'C303');
    await tester.enterText(fields.at(3), '新备注');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('C303'), findsOneWidget);
    expect(find.text('A101'), findsNothing);
    expect(find.text('新备注'), findsOneWidget);
    final edited = dependencies.examsRepository.exams.single;
    expect(edited.examRoom, 'A101', reason: '教务原值保持不动');
    expect(edited.overrideExamRoom, 'C303');
    expect(edited.note, '新备注');

    // 恢复教务值：覆盖清掉，备注保留。
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复教务值'));
    await tester.pumpAndSettle();
    expect(find.text('恢复教务值？'), findsOneWidget);
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();

    expect(find.text('A101'), findsOneWidget);
    expect(find.text('已修改，与教务不一致：地点'), findsNothing);
    expect(find.text('新备注'), findsOneWidget);
    expect(dependencies.examsRepository.exams.single.overrideExamRoom, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    dependencies.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('自建考试：统一菜单给编辑/删除，不显示教务恢复与原文', (tester) async {
    const custom = ExamEntry(
      semester: '',
      courseCode: '',
      courseName: '补考',
      examTime: '2099-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
      id: 'custom-1',
      isCustom: true,
      ownerKey: '',
    );
    final storage = _MemoryStorage();
    await storage.setString(
      LocalExamsRepository.customStorageKey,
      jsonEncode([custom.toJson()]),
    );

    final dependencies = await pumpPage(tester, storage);
    expect(find.text('补考'), findsOneWidget);

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('恢复教务值'), findsNothing);
    expect(find.text('查看原文'), findsNothing);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('编辑考试'), findsOneWidget);
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.at(0)).readOnly, isFalse);
    await tester.enterText(fields.at(0), '补考（改）');
    await tester.enterText(fields.at(3), '带计算器');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('补考（改）'), findsOneWidget);
    expect(find.text('带计算器'), findsOneWidget);
    final saved = dependencies.examsRepository.exams.single;
    expect(saved.isCustom, isTrue);
    expect(saved.id, 'custom-1');
    expect(saved.courseName, '补考（改）');
    expect(saved.note, '带计算器');

    await tester.pumpWidget(const SizedBox.shrink());
    dependencies.dispose();
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('考试卡显示课表同步来的任课教师', (tester) async {
    const remote = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等数学',
      examTime: '2099-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
    );
    final storage = _MemoryStorage();
    await storage.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([remote.toJson()]),
    );
    await storage.setString(
      CourseTeacherRepository.storageKey,
      jsonEncode({
        '2026-2027-1': {'A001': '张三'},
      }),
    );

    final dependencies = await pumpPage(tester, storage);
    expect(find.text('任课教师'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    dependencies.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('查不到任课教师时不显示教师行', (tester) async {
    const remote = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等数学',
      examTime: '2099-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
    );
    final storage = _MemoryStorage();
    await storage.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([remote.toJson()]),
    );

    final dependencies = await pumpPage(tester, storage);
    expect(find.text('任课教师'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    dependencies.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('考试卡重点展示座位号与教室，时间带星期', (tester) async {
    const remote = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等工程数学',
      examTime: '2099-12-28 14:00~16:00',
      examRoom: 'I-202',
      seatNumber: '23',
    );
    final storage = _MemoryStorage();
    await storage.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([remote.toJson()]),
    );

    final dependencies = await pumpPage(tester, storage);
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final weekday = weekdays[DateTime(2099, 12, 28).weekday - 1];
    expect(
      find.text('2099-12-28 $weekday 14:00~16:00'),
      findsOneWidget,
      reason: '时间行要带星期，和考试日期对得上',
    );

    // 座位号与教室不再挤在小胶囊里，而是作为卡片上的重点指标。
    expect(find.text('座位号'), findsOneWidget);
    expect(find.text('23'), findsOneWidget);
    expect(find.text('教室'), findsOneWidget);
    expect(find.text('I-202'), findsOneWidget);
    expect(find.text('座位 23'), findsNothing);

    final seat = tester.widget<Text>(find.text('23'));
    final room = tester.widget<Text>(find.text('I-202'));
    expect(seat.style?.fontSize, 30);
    expect(seat.style?.fontWeight, FontWeight.w700);
    expect(room.style?.fontSize, 17);

    await tester.pumpWidget(const SizedBox.shrink());
    dependencies.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('窄屏下座位号与长教室名不溢出', (tester) async {
    const remote = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等工程数学',
      examTime: '2099-12-28 14:00~16:00',
      examRoom: '江阴校区格物楼C103教室',
      seatNumber: '23',
    );
    final storage = _MemoryStorage();
    await storage.setString(
      LocalExamsRepository.storageKey,
      jsonEncode([remote.toJson()]),
    );

    final dependencies = await pumpPage(
      tester,
      storage,
      size: const Size(320, 568),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('座位号'), findsOneWidget);
    expect(find.text('23'), findsOneWidget);
    // 窄屏下倒计时也不溢出（外层 FittedBox 收进剩余宽度）。
    expect(find.textContaining('还有 '), findsWidgets);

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
