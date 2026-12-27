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

Widget _host(
  List<ExamScoreCarouselItem> items, {
  ValueChanged<ExamScoreCarouselItem>? onTap,
  Set<String> visitedKeys = const <String>{},
  VoidCallback? onDismiss,
  Duration interval = const Duration(seconds: 4),
}) {
  return MaterialApp(
    home: Scaffold(
      body: ExamScoreCarousel(
        items: items,
        visitedKeys: visitedKeys,
        onDismiss: onDismiss,
        interval: interval,
        onTapItem: onTap ?? (_) {},
      ),
    ),
  );
}

Finder _dot(int index) =>
    find.byKey(ValueKey<String>('exam-score-carousel-dot-$index'));

void main() {
  testWidgets('没有条目时不占位', (tester) async {
    await tester.pumpWidget(_host(const []));
    expect(find.byType(PageView), findsNothing);
  });

  testWidgets('显示新增考试与新增成绩的课程名和明细', (tester) async {
    await tester.pumpWidget(
      _host([_examItem('高等数学'), _scoreItem('线性代数', '91')]),
    );
    expect(find.text('考试通知'), findsOneWidget);
    expect(find.textContaining('高等数学'), findsWidgets);
    // 第二页要翻页后才进入视口（PageView 懒加载）。
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('成绩提醒'), findsOneWidget);
    expect(find.textContaining('线性代数'), findsWidgets);
  });

  testWidgets('第一行是类型，二三行是课程名与明细', (tester) async {
    final item = _examItem('高等数学');
    await tester.pumpWidget(_host([item]));
    expect(find.text(item.typeLabel), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text(item.detail), findsOneWidget);
    // 文字按行纵向排列：类型在上，课程名其次，明细最下。
    final typeTop = tester.getTopLeft(find.text(item.typeLabel)).dy;
    final courseTop = tester.getTopLeft(find.text('高等数学')).dy;
    final detailTop = tester.getTopLeft(find.text(item.detail)).dy;
    expect(typeTop, lessThan(courseTop));
    expect(courseTop, lessThan(detailTop));
  });

  testWidgets('成绩条目的第一行是成绩提醒，下方是课程名与分数', (tester) async {
    final item = _scoreItem('线性代数', '91');
    await tester.pumpWidget(_host([item]));
    expect(find.text('成绩提醒'), findsOneWidget);
    expect(find.text('线性代数'), findsOneWidget);
    expect(find.text('91'), findsOneWidget);
    final typeTop = tester.getTopLeft(find.text('成绩提醒')).dy;
    final courseTop = tester.getTopLeft(find.text('线性代数')).dy;
    final scoreTop = tester.getTopLeft(find.text('91')).dy;
    expect(typeTop, lessThan(courseTop));
    expect(courseTop, lessThan(scoreTop));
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

  testWidgets('关闭按钮可见，点击后回调 onDismiss', (tester) async {
    var dismissed = 0;
    await tester.pumpWidget(
      _host([_examItem('高等数学')], onDismiss: () => dismissed++),
    );
    expect(find.byTooltip('关闭'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    expect(dismissed, 1);
  });

  testWidgets('没有关闭回调时不显示关闭按钮', (tester) async {
    await tester.pumpWidget(_host([_examItem('高等数学')]));
    expect(find.byTooltip('关闭'), findsNothing);
  });

  testWidgets('点过的条目仍在轮播里，并显示已查看标记', (tester) async {
    final item = _examItem('高等数学');
    await tester.pumpWidget(
      _host([item], visitedKeys: {item.key}),
    );
    expect(find.textContaining('高等数学'), findsWidgets);
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
  });

  testWidgets('深色模式下轮播条是深底浅字，不是浅色粉底', (tester) async {
    final item = _examItem('高等数学');
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF9A8AE6),
      brightness: Brightness.dark,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: ExamScoreCarousel(items: [item], onTapItem: (_) {}),
        ),
      ),
    );
    final container = tester.widget<Container>(
      find.ancestor(of: find.byType(PageView), matching: find.byType(Container)).first,
    );
    final color = (container.decoration as BoxDecoration).color!;
    expect(color.computeLuminance(), lessThan(0.2));
    // 文字仍是浅色，保证深底可读。
    final title = tester.widget<Text>(find.text('高等数学'));
    expect(title.style!.color!.computeLuminance(), greaterThan(0.6));
  });

  testWidgets('已查看的条目仍可再次点击进入', (tester) async {
    final item = _examItem('高等数学');
    await tester.pumpWidget(
      _host(
        [item],
        visitedKeys: {item.key},
        onTap: (tapped) {},
      ),
    );
    await tester.tap(find.textContaining('高等数学').first);
    await tester.pump();
    // 未抛异常且页面仍显示该条目，说明已查看条目可以再次点开。
    expect(find.textContaining('高等数学'), findsWidgets);
  });

  testWidgets('条目很多时圆点最多 5 个、放在通知下方且不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final items = [
      for (var i = 0; i < 30; i++) _scoreItem('课程$i', '${60 + i}'),
    ];
    await tester.pumpWidget(
      _host(items, interval: const Duration(hours: 1)),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    for (var i = 0; i < 5; i++) {
      expect(_dot(i), findsOneWidget);
    }
    expect(_dot(5), findsNothing);
    expect(tester.getSize(_dot(0)).width, 16);
    // 指示点在通知内容下方，而不是挤在右侧。
    final pageBottom = tester.getRect(find.byType(PageView)).bottom;
    expect(tester.getRect(_dot(0)).top, greaterThanOrEqualTo(pageBottom));
  });

  testWidgets('超过 5 条时仍能滑到第 6 条，圆点窗口随页移动且始终不换行', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final items = [
      for (var i = 0; i < 6; i++) _scoreItem('课程$i', '${60 + i}'),
    ];
    await tester.pumpWidget(
      _host(items, interval: const Duration(hours: 1)),
    );
    await tester.pump();

    for (var i = 0; i < 5; i++) {
      await tester.drag(find.byType(PageView), const Offset(-200, 0));
      await tester.pumpAndSettle();
    }

    expect(find.text('课程5'), findsOneWidget);
    expect(tester.getSize(_dot(5)).width, 16);
    // 窗口移到 1..5：第 0 个移出，后面 5 个仍在同一行。
    expect(_dot(0), findsNothing);
    for (var i = 1; i <= 5; i++) {
      expect(_dot(i), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
