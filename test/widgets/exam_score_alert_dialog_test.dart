import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/widgets/exam_score_alert_dialog.dart';

ScoreEntry _entry(String score) {
  return ScoreEntry(
    semester: '2026-2027-1',
    courseCode: '06039901',
    courseName: 'Python程序设计',
    score: score,
    scoreFlag: '',
    credit: '2',
    totalHours: '32',
    assessmentMethod: '',
    courseAttribute: '',
    courseNature: '',
  );
}

void main() {
  testWidgets('考试提醒弹窗显示课表里的任课教师', (tester) async {
    const exam = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等数学',
      examTime: '2099-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await showExamAlertDialog(
                  context,
                  const [exam],
                  teacherOf: (entry) =>
                      entry.courseCode == 'A001' ? '张三' : null,
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('任课教师 张三'), findsOneWidget);
    expect(find.text('时间 2099-12-28 14:00~16:00（周一）'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
  });

  testWidgets('成绩请评教弹窗提供“去评教”并返回打开评教页的结果', (tester) async {
    bool? shouldOpen;
    final changes = [
      ScoreChange(
        semester: '2026-2027-1',
        courseCode: '06039901',
        courseName: 'Python程序设计',
        added: [_entry('成绩请评教')],
        removed: [_entry('93')],
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                shouldOpen = await showScoreAlertDialog(context, changes);
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('成绩请评教'), findsOneWidget);
    expect(find.text('成绩 成绩请评教'), findsNothing);
    expect(find.text('去评教'), findsOneWidget);
    expect(find.text('知道了'), findsNothing);

    await tester.tap(find.text('去评教'));
    await tester.pumpAndSettle();
    expect(shouldOpen, isTrue);
  });

  testWidgets('普通成绩变动不显示评教入口', (tester) async {
    bool? shouldOpen;
    final changes = [
      ScoreChange(
        semester: '2026-2027-1',
        courseCode: '06039901',
        courseName: 'Python程序设计',
        added: [_entry('93')],
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                shouldOpen = await showScoreAlertDialog(context, changes);
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('去评教'), findsNothing);
    expect(find.text('知道了'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(shouldOpen, isFalse);
  });
}
