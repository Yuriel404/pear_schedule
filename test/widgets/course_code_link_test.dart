import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_outline.dart';
import 'package:njust_schedule/services/course_outline_service.dart';
import 'package:njust_schedule/widgets/course_code_link.dart';

void main() {
  testWidgets('课程编号显示为链接，点击进入课程大纲页', (tester) async {
    final service = _FakeCourseOutlineService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: CourseCodeLink(
              courseCode: '10063001',
              courseName: '数据结构',
              service: service,
            ),
          ),
        ),
      ),
    );

    expect(find.text('课程编号 10063001'), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);

    await tester.tap(find.text('课程编号 10063001'));
    await tester.pumpAndSettle();

    expect(find.text('数据结构'), findsWidgets);
    expect(find.text('含教学大纲'), findsOneWidget);
    expect(find.text('课程简介正文'), findsOneWidget);
    expect(find.textContaining('章节思政内容'), findsOneWidget);
    expect(find.text('课程思政'), findsNothing);
  });

  testWidgets('没有明确编号时不占位', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CourseCodeLink(courseName: '无编号课程')),
      ),
    );

    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('详情行已有标签时只显示编号本身', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CourseCodeLink(
            courseCode: '10063001',
            courseName: '数据结构',
            showLabel: false,
          ),
        ),
      ),
    );

    expect(find.text('10063001'), findsOneWidget);
    expect(find.text('课程编号 10063001'), findsNothing);
    expect(find.byIcon(Icons.menu_book_outlined), findsNothing);

    final button = tester.widget<TextButton>(find.byType(TextButton));
    expect(button.style?.alignment, Alignment.centerLeft);
  });

  testWidgets('可以关掉书本图标，只保留编号链接', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CourseCodeLink(
            courseCode: '10063001',
            courseName: '数据结构',
            compact: true,
            showIcon: false,
          ),
        ),
      ),
    );

    expect(find.text('10063001'), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsNothing);
    expect(find.byType(TextButton), findsOneWidget);
  });
}

class _FakeCourseOutlineService extends CourseOutlineService {
  _FakeCourseOutlineService() : super(baseUrl: 'https://outline.test');

  @override
  Future<CourseOutlineData> fetch(String rawCode) async {
    return CourseOutlineData.fromJson({
      'code': rawCode,
      'name': '数据结构',
      'credit': 2,
      'dept': '自动化学院',
      'outline': {'intro': '课程简介正文', 'teacher': '苏智勇', 'ideology': '整门课思政总述'},
      'chapters': [
        {
          'no': 1,
          'title': '第一章',
          'ideology': '章节思政内容',
          'hours': {'total': 2},
        },
      ],
    });
  }
}
