import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/models/exam_score_carousel_item.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/widgets/exam_score_notice_dialog.dart';

ExamScoreCarouselItem _examItem() => ExamScoreCarouselItem.fromExam(
  const ExamEntry(
    semester: '2025-2026-1',
    courseCode: 'C001',
    courseName: '高等数学',
    examTime: '2026-01-10 09:00~11:00',
    examRoom: 'A101',
    seatNumber: '12',
  ),
);

ExamScoreCarouselItem _scoreItem() => ExamScoreCarouselItem.fromScore(
  const ScoreEntry(
    semester: '2025-2026-1',
    courseCode: 'C002',
    courseName: '线性代数',
    score: '91',
    scoreFlag: '',
    credit: '4',
    totalHours: '64',
    assessmentMethod: '考试',
    courseAttribute: '必修',
    courseNature: '通识教育必修课',
  ),
);

void main() {
  testWidgets('点轮播条目弹出完整详情（时间地点座位教师）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showExamScoreNoticeDetail(
                context,
                _examItem(),
                teacher: '张老师',
                onOpenTarget: () {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('考试通知'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.textContaining('2026-01-10 09:00~11:00'), findsOneWidget);
    expect(find.textContaining('A101'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('张老师'), findsOneWidget);
    expect(find.text('查看考试安排'), findsOneWidget);
  });

  testWidgets('成绩详情展示分数、学分、学时与考核方式', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showExamScoreNoticeDetail(context, _scoreItem()),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('成绩提醒'), findsOneWidget);
    expect(find.text('91'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('64'), findsOneWidget);
    expect(find.text('考试'), findsOneWidget);
    expect(find.text('必修'), findsOneWidget);
  });

  testWidgets('提醒面板列出未读与已读，可刷新与重新显示提醒条', (tester) async {
    var refreshed = 0;
    var shown = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showExamScoreNoticePanel(
                context,
                unread: [_examItem()],
                reviewed: [_scoreItem()],
                carouselDismissed: true,
                onShowCarousel: () => shown++,
                onRefresh: () async => refreshed++,
                onOpenItem: (_) {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('考试与成绩提醒'), findsOneWidget);
    expect(find.text('未读'), findsOneWidget);
    expect(find.text('已读'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('线性代数'), findsOneWidget);

    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(refreshed, 1);

    await tester.tap(find.text('显示提醒条'));
    await tester.pumpAndSettle();
    expect(shown, 1);
  });

  testWidgets('没有提醒时面板显示空态', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showExamScoreNoticePanel(
                context,
                unread: const [],
                reviewed: const [],
                onRefresh: () async {},
                onOpenItem: (_) {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('暂无考试通知或成绩提醒'), findsOneWidget);
  });

  testWidgets('没有关闭过轮播时仍可主动显示提醒条', (tester) async {
    var shown = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showExamScoreNoticePanel(
                context,
                unread: [_examItem()],
                reviewed: const [],
                onShowCarousel: () => shown++,
                onRefresh: () async {},
                onOpenItem: (_) {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('显示提醒条'));
    await tester.pumpAndSettle();
    expect(shown, 1);
  });
}
