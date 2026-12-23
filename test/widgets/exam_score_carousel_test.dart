import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/exam_score_carousel_item.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/widgets/exam_score_carousel.dart';

ExamScoreCarouselItem _examItem(String name) => ExamScoreCarouselItem.fromExam(
      ExamEntry(
        semester: '2025-2026-1',
        courseCode: 'C-$name',
        courseName: name,
        examTime: '2026-01-10 09:00~11:00',
        examRoom: 'A101',
        seatNumber: '12',
      ),
    );

ExamScoreCarouselItem _scoreItem(String name, String score) =>
    ExamScoreCarouselItem.fromScore(
      ScoreEntry(
        semester: '2025-2026-1',
        courseCode: 'C-$name',
        courseName: name,
        score: score,
        scoreFlag: '',
        credit: '4',
        totalHours: '64',
        assessmentMethod: '考试',
        courseAttribute: '必修',
        courseNature: '通识教育必修课',
      ),
    );

Widget _host(List<ExamScoreCarouselItem> items, {ValueChanged<ExamScoreCarouselItem>? onTap}) {
  return MaterialApp(
    home: Scaffold(
      body: ExamScoreCarousel(
        items: items,
        onTapItem: onTap ?? (_) {},
      ),
    ),
  );
}

void main() {
  testWidgets('没有条目时不占位', (tester) async {
    await tester.pumpWidget(_host(const []));
    expect(find.byType(PageView), findsNothing);
  });

  testWidgets('显示新增考试与新增成绩的课程名和明细', (tester) async {
    await tester.pumpWidget(
      _host([_examItem('高等数学'), _scoreItem('线性代数', '91')]),
    );
    expect(find.textContaining('高等数学'), findsWidgets);
    // 第二页要翻页后才进入视口（PageView 懒加载）。
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('线性代数'), findsWidgets);
  });

  testWidgets('点击条目回调对应的条目', (tester) async {
    ExamScoreCarouselItem? tapped;
    await tester.pumpWidget(
      _host([_examItem('高等数学')], onTap: (item) => tapped = item),
    );
    await tester.tap(find.textContaining('高等数学').first);
    await tester.pump();
    expect(tapped?.courseName, '高等数学');
  });
}
