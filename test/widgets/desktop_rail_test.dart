import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/window_size.dart';
import 'package:njust_schedule/widgets/desktop/desktop_rail.dart';
import 'package:njust_schedule/widgets/floating_nav_bar.dart';

const _items = [
  FloatingNavBarItem(
    icon: Icons.calendar_view_week_outlined,
    activeIcon: Icons.calendar_view_week_rounded,
    label: '课表',
  ),
  FloatingNavBarItem(
    icon: Icons.meeting_room_outlined,
    activeIcon: Icons.meeting_room_rounded,
    label: '空教室',
  ),
  FloatingNavBarItem(
    icon: Icons.menu_book_outlined,
    activeIcon: Icons.menu_book_rounded,
    label: '大纲/实验',
  ),
  FloatingNavBarItem(
    icon: Icons.grid_view_outlined,
    activeIcon: Icons.grid_view_rounded,
    label: '工具箱',
  ),
];

void main() {
  Future<void> pumpRail(
    WidgetTester tester, {
    bool collapsed = false,
    VoidCallback? onToggle,
    List<Widget> footer = const [],
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              DesktopNavRail(
                currentIndex: 0,
                onTap: (_) {},
                items: _items,
                collapsed: collapsed,
                onToggleCollapsed: onToggle,
                showWeekAnchor: false,
                footer: footer,
              ),
              const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('展开时显示四个模块与标签，宽度 80', (tester) async {
    await pumpRail(tester);
    expect(
      tester.getSize(find.byType(DesktopNavRail)).width,
      LayoutMetrics.railWidth,
    );
    expect(find.text('课表'), findsOneWidget);
    expect(find.text('空教室'), findsOneWidget);
    expect(find.text('大纲/实验'), findsOneWidget);
    expect(find.text('工具箱'), findsOneWidget);
  });

  testWidgets('折叠后只有图标、宽度 56，底部动作也隐藏文字', (tester) async {
    await pumpRail(
      tester,
      collapsed: true,
      footer: [
        DesktopRailButton(
          icon: Icons.search_rounded,
          label: '命令',
          onTap: () {},
        ),
      ],
    );
    expect(
      tester.getSize(find.byType(DesktopNavRail)).width,
      LayoutMetrics.railCollapsedWidth,
    );
    expect(find.text('课表'), findsNothing);
    expect(find.text('命令'), findsNothing);
    expect(find.byIcon(Icons.calendar_view_week_rounded), findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);
  });

  testWidgets('折叠按钮能触发展开/折叠回调', (tester) async {
    var toggled = 0;
    await pumpRail(tester, collapsed: true, onToggle: () => toggled += 1);
    expect(
      find.byIcon(Icons.keyboard_double_arrow_right_rounded),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.keyboard_double_arrow_right_rounded));
    expect(toggled, 1);
  });
}
