import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/window_size.dart';
import 'package:njust_schedule/widgets/schedule_top_toolbar.dart';

/// 宽屏工具条只是排版：内容由调用方传进来，所以用几个占位控件就能整条验。
void main() {
  Future<void> pumpToolbar(
    WidgetTester tester, {
    required double width,
    String title = '2025-2026 学年 第 1 学期',
    String? studentLine = '张三',
    Widget? studentIdentity,
    Widget todayButton = const SizedBox.shrink(),
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleTopToolbar(
            title: title,
            studentLine: studentLine,
            studentIdentity: studentIdentity,
            weekSelector: const Text('第 8 周'),
            todayButton: todayButton,
            viewSwitch: const Text('课表 日程'),
            moreButton: const Icon(Icons.more_vert),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('高度正好是工具条档位，不是抬头卡片的高度', (tester) async {
    await pumpToolbar(tester, width: 900);
    final rect = tester.getRect(find.byType(ScheduleTopToolbar));
    expect(rect.height, LayoutMetrics.topBarHeight);
    // 抬头卡片约 96 高，换成工具条后课表多出近一节的高度。
    expect(rect.height, lessThan(96));
  });

  testWidgets('标题、次要信息与三个控件都在一行里', (tester) async {
    await pumpToolbar(tester, width: 1200);
    expect(find.text('2025-2026 学年 第 1 学期'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);
    expect(find.text('第 8 周'), findsOneWidget);
    expect(find.text('课表 日程'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);

    // 全部落在同一条水平带里：任意两项的垂直中心都在半行高以内。
    final titleY = tester.getCenter(find.text('张三')).dy;
    for (final finder in <Finder>[
      find.text('第 8 周'),
      find.text('课表 日程'),
      find.byIcon(Icons.more_vert),
    ]) {
      expect((tester.getCenter(finder).dy - titleY).abs(), lessThan(24));
    }
  });

  testWidgets('没有次要信息时只显示标题，不留空位', (tester) async {
    await pumpToolbar(tester, width: 900, studentLine: null);
    expect(find.text('2025-2026 学年 第 1 学期'), findsOneWidget);
    expect(find.text('张三'), findsNothing);
  });

  testWidgets('长标题在窄窗口里省略，不溢出', (tester) async {
    await pumpToolbar(
      tester,
      width: 840,
      title: '2025-2026 学年第一学期 计算机科学与技术（卓越工程师班）课程表',
      studentLine: '欧阳某某某某某某某某某某',
    );
    expect(tester.takeException(), isNull);
    // 标题被压缩到剩余宽度内，控件行不受影响。
    final titleRect = tester.getRect(find.textContaining('计算机科学与技术'));
    final weekRect = tester.getRect(find.text('第 8 周'));
    expect(titleRect.right, lessThanOrEqualTo(weekRect.left));
  });

  testWidgets('840 与 1200 两个档位都不溢出', (tester) async {
    for (final width in <double>[840, 1024, 1200, 1600]) {
      await pumpToolbar(tester, width: width);
      expect(tester.takeException(), isNull, reason: '宽度 $width');
    }
  });

  testWidgets('姓名学号整块在工具条最左，窄窗口不溢出', (tester) async {
    await pumpToolbar(
      tester,
      width: 840,
      title: '2025-2026 学年第一学期 计算机科学与技术（卓越工程师班）课程表',
      studentLine: null,
      studentIdentity: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.visibility_outlined, size: 16),
          SizedBox(width: 4),
          Flexible(child: Text('欧阳某某某某某某某某某某')),
        ],
      ),
    );
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
    final iconRect = tester.getRect(find.byIcon(Icons.visibility_outlined));
    final nameRect = tester.getRect(find.text('欧阳某某某某某某某某某某'));
    expect(iconRect.left, lessThan(nameRect.left));
  });

  testWidgets('840 宽下同时放周次、今天、视图切换与更多也不溢出', (tester) async {
    await pumpToolbar(
      tester,
      width: 840,
      title: '2025-2026 学年第一学期 计算机科学与技术（卓越工程师班）课程表',
      studentLine: '欧阳某某某某某某某某某某',
      todayButton: const Text('今天'),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('今天'), findsOneWidget);
    // 今天按钮位于周次与视图切换之间，属于同一条工具栏。
    final weekRect = tester.getRect(find.text('第 8 周'));
    final todayRect = tester.getRect(find.text('今天'));
    final switchRect = tester.getRect(find.text('课表 日程'));
    expect(todayRect.left, greaterThanOrEqualTo(weekRect.right));
    expect(switchRect.left, greaterThanOrEqualTo(todayRect.right));
  });
}
