import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/cet_score_entry.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/repositories/scores_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/scores_page.dart';

/// 成绩学分页布局契约：
/// - 学期卡里的「成绩统计」折叠行已移除，展开后直接显示三个统计胶囊；
/// - 「已勾选课程统计」固定在顶部，四六级成绩放在滚动列表最顶部随内容滚动。
void main() {
  testWidgets('学期卡直接显示三个统计胶囊，四六级成绩跟随列表滚动', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final entries = [
      for (var i = 0; i < 14; i++)
        ScoreEntry(
          semester: '2026-2027-1',
          courseCode: '100630${i.toString().padLeft(2, '0')}',
          courseName: '测试课程 $i',
          score: '${80 + i}',
          scoreFlag: '',
          credit: '2',
          totalHours: '32',
          assessmentMethod: '',
          courseAttribute: '',
          courseNature: '',
          teacher: '张老师',
        ),
    ];
    const cet = CetScoreEntry(
      examName: '2026年下半年全国大学英语六级考试',
      examLevel: 'CET-6',
      totalScore: 500,
      examDate: '2026-12-13',
    );

    final storage = _MemoryStorage();
    await storage.setString(
      LocalScoresRepository.storageKey,
      jsonEncode(entries.map((entry) => entry.toJson()).toList()),
    );
    await storage.setString('cet_score_entry', jsonEncode(cet.toJson()));
    await storage.setBool('scores_disclaimer_accepted_v1', true);
    final dependencies = AppDependencies(storage: storage);
    await dependencies.scoresRepository.restore();

    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: ScoresPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // 顶部固定面板只保留已勾选课程统计，四六级成绩不再包含在里面。
    expect(find.text('已勾选课程统计'), findsOneWidget);
    expect(find.text('四六级成绩'), findsOneWidget);

    // 展开学期卡：没有「成绩统计」折叠行，直接是三枚统计胶囊。
    await tester.tap(find.text('2026-2027-1'));
    await tester.pumpAndSettle();

    expect(find.text('成绩统计'), findsNothing);
    expect(find.textContaining('总学分'), findsNWidgets(2));
    expect(find.textContaining('平均分'), findsNWidgets(2));
    expect(find.textContaining('GPA'), findsNWidgets(2));

    final panelTopBefore = tester
        .getTopLeft(find.text('已勾选课程统计'))
        .dy;
    final cetTopBefore = tester.getTopLeft(find.text('四六级成绩')).dy;
    expect(cetTopBefore, greaterThan(panelTopBefore));

    // 向上滚动列表：四六级成绩跟随内容上移，顶部统计面板保持不动。
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();

    final panelTopAfter = tester.getTopLeft(find.text('已勾选课程统计')).dy;
    expect(panelTopAfter, moreOrLessEquals(panelTopBefore));
    final cetFinder = find.text('四六级成绩');
    if (cetFinder.evaluate().isNotEmpty) {
      expect(tester.getTopLeft(cetFinder).dy, lessThan(cetTopBefore));
    } else {
      // 滚出视口同样说明它随内容滚动。
      expect(cetFinder, findsNothing);
    }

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
