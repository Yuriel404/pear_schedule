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

const _pinnedApps = [
  FloatingNavBarItem(
    icon: Icons.query_stats_rounded,
    activeIcon: Icons.query_stats_rounded,
    label: '成绩学分',
  ),
  FloatingNavBarItem(
    icon: Icons.event_note_rounded,
    activeIcon: Icons.event_note_rounded,
    label: '日程',
  ),
];

void main() {
  Future<void> pumpRail(
    WidgetTester tester, {
    bool collapsed = false,
    VoidCallback? onToggle,
    List<Widget> footer = const [],
    List<FloatingNavBarItem> pinnedItems = const [],
    ValueChanged<int>? onPinnedTap,
    VoidCallback? onManagePinnedApps,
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
                pinnedItems: pinnedItems,
                onPinnedTap: onPinnedTap,
                onManagePinnedApps: onManagePinnedApps,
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

  testWidgets('固定应用显示在模块下方，可点击打开，也能点加号管理', (tester) async {
    final tapped = <int>[];
    var managed = 0;
    await pumpRail(
      tester,
      pinnedItems: _pinnedApps,
      onPinnedTap: tapped.add,
      onManagePinnedApps: () => managed += 1,
    );

    expect(find.text('我的应用'), findsOneWidget);
    expect(find.text('成绩学分'), findsOneWidget);
    expect(find.text('日程'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('成绩学分'));
    expect(tapped, [0]);
    await tester.tap(find.text('日程'));
    expect(tapped, [0, 1]);

    await tester.tap(find.byTooltip('选择应用添加到侧边栏'));
    expect(managed, 1);
  });

  testWidgets('没有固定应用时仍保留添加入口', (tester) async {
    var managed = 0;
    await pumpRail(tester, onManagePinnedApps: () => managed += 1);
    expect(find.text('我的应用'), findsOneWidget);
    await tester.tap(find.byTooltip('选择应用添加到侧边栏'));
    expect(managed, 1);
  });
}
