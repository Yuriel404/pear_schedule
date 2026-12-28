import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/window_size.dart';
import 'package:njust_schedule/widgets/adaptive_nav_shell.dart';
import 'package:njust_schedule/widgets/desktop/desktop_rail.dart';
import 'package:njust_schedule/widgets/floating_nav_bar.dart';

/// 与 `root_page.dart` 里的 `_rootNavItems` 同一套图标与文案。
const _items = [
  FloatingNavBarItem(
    icon: Icons.apps_outlined,
    activeIcon: Icons.apps_rounded,
    label: '应用',
  ),
  FloatingNavBarItem(
    icon: Icons.calendar_view_week_outlined,
    activeIcon: Icons.calendar_view_week_rounded,
    label: '课表',
  ),
  FloatingNavBarItem(
    icon: Icons.person_outline_rounded,
    activeIcon: Icons.person_rounded,
    label: '个人',
  ),
];

/// 记录被测页面在真实 context 下拿到的两个底部留白。
class _Probe {
  double inset = -1;
  double cover = -1;
  int builds = 0;
}

void main() {
  Future<void> pumpShell(
    WidgetTester tester, {
    required Size size,
    int index = 0,
    ValueChanged<int>? onTap,
    _Probe? probe,
    List<Widget> railFooter = const <Widget>[],
    VoidCallback? onOpenCommandPalette,
    VoidCallback? onPreviousWeek,
    VoidCallback? onNextWeek,
    VoidCallback? onToday,
    Widget? child,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => AdaptiveNavShell(
            currentIndex: index,
            onTap: onTap ?? (i) => setState(() => index = i),
            items: _items,
            railFooter: railFooter,
            onOpenCommandPalette: onOpenCommandPalette,
            onPreviousWeek: onPreviousWeek,
            onNextWeek: onNextWeek,
            onToday: onToday,
            child:
                child ??
                Builder(
                  builder: (inner) {
                    if (probe != null) {
                      probe
                        ..inset = floatingNavBarInset(inner)
                        ..cover = floatingNavBarCoverHeight(inner)
                        ..builds += 1;
                    }
                    return Text('页 $index');
                  },
                ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('宽度决定导航形态', () {
    testWidgets('599 及以下仍是底部胶囊，内容穿过底栏', (tester) async {
      final probe = _Probe();
      await pumpShell(tester, size: const Size(599, 900), probe: probe);

      expect(find.byType(DesktopNavRail), findsNothing);
      expect(find.byType(FloatingNavBar), findsOneWidget);
      // 悬浮 + 允许内容穿过（测试里没有 AppScope，判据退化成「是」）。
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).extendBody, isTrue);
      expect(probe.inset, greaterThan(0));
      expect(probe.cover, greaterThan(0));
    });

    testWidgets('600 起换成侧边导航：底栏消失、不再穿过、两个留白归零', (tester) async {
      final probe = _Probe();
      await pumpShell(tester, size: const Size(600, 900), probe: probe);

      expect(find.byType(DesktopNavRail), findsOneWidget);
      expect(find.byType(FloatingNavBar), findsNothing);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).extendBody,
        isFalse,
      );
      // 侧边导航没有底栏，页面再垫一次底部留白就会多出一段空白。
      expect(probe.inset, 0);
      expect(probe.cover, 0);
    });

    for (final width in <double>[840, 1024, 1200, 1600]) {
      testWidgets('宽度 $width 也是侧边导航', (tester) async {
        await pumpShell(tester, size: Size(width, 900));
        expect(find.byType(DesktopNavRail), findsOneWidget);
        expect(find.byType(FloatingNavBar), findsNothing);
      });
    }
  });

  testWidgets('侧栏宽 80，贴在内容左边，内容从它右侧开始', (tester) async {
    const width = 900.0;
    await pumpShell(tester, size: const Size(width, 900));

    final rail = tester.getRect(find.byType(DesktopNavRail));
    expect(rail.left, 0);
    expect(rail.width, LayoutMetrics.railWidth);
    expect(rail.height, 900);

    // 页面本体填满剩余宽度，不与侧栏重叠。
    final page = tester.getRect(find.text('页 0'));
    expect(page.left, greaterThanOrEqualTo(rail.right));
    expect(tester.getSize(find.byType(AdaptiveNavShell)).width, width);
  });

  testWidgets('侧栏三项都在，点哪项就切到哪一页', (tester) async {
    final tapped = <int>[];
    await pumpShell(tester, size: const Size(900, 900), onTap: tapped.add);

    expect(find.text('应用'), findsOneWidget);
    expect(find.text('课表'), findsOneWidget);
    expect(find.text('个人'), findsOneWidget);

    await tester.tap(find.text('课表'));
    await tester.tap(find.text('个人'));
    expect(tapped, [1, 2]);
  });

  testWidgets('切页后侧栏选中态与页面一起更新', (tester) async {
    await pumpShell(tester, size: const Size(900, 900));

    expect(find.text('页 0'), findsOneWidget);
    expect(find.byIcon(Icons.apps_rounded), findsOneWidget);
    expect(find.byIcon(Icons.apps_outlined), findsNothing);

    await tester.tap(find.text('课表'));
    await tester.pumpAndSettle();

    expect(find.text('页 1'), findsOneWidget);
    expect(find.byIcon(Icons.calendar_view_week_rounded), findsOneWidget);
    expect(find.byIcon(Icons.apps_outlined), findsOneWidget);
  });

  testWidgets('侧栏不参与「连点个人」的计数，点击只走切页回调', (tester) async {
    // 外壳只负责把点击原样转出来：双击课表回当前周、连点个人开日志这些
    // 隐藏交互挂在 RootPage 的回调里，侧栏与底栏必须传出同一串下标。
    final tapped = <int>[];
    await pumpShell(tester, size: const Size(1200, 900), onTap: tapped.add);
    await tester.tap(find.text('个人'));
    await tester.tap(find.text('个人'));
    expect(tapped, [2, 2]);
  });

  group('键盘快捷键', () {
    Future<void> pressCtrl(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    testWidgets('Ctrl+2 / Ctrl+3 切到对应 tab', (tester) async {
      final tapped = <int>[];
      await pumpShell(tester, size: const Size(1200, 900), onTap: tapped.add);

      await pressCtrl(tester, LogicalKeyboardKey.digit2);
      await pressCtrl(tester, LogicalKeyboardKey.digit3);
      expect(tapped, [1, 2]);
    });

    testWidgets('按当前 tab 的编号不重复回调', (tester) async {
      final tapped = <int>[];
      await pumpShell(
        tester,
        size: const Size(1200, 900),
        index: 1,
        onTap: tapped.add,
      );

      await pressCtrl(tester, LogicalKeyboardKey.digit2);
      expect(tapped, isEmpty);
    });

    testWidgets('数字键 2 / 3 直接切页，不再需要 Ctrl', (tester) async {
      final tapped = <int>[];
      await pumpShell(tester, size: const Size(1200, 900), onTap: tapped.add);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      expect(tapped, [1, 2]);
    });

    testWidgets('← / → 与 T 交给课表时间轴回调', (tester) async {
      var previous = 0;
      var next = 0;
      var today = 0;
      await pumpShell(
        tester,
        size: const Size(1200, 900),
        onPreviousWeek: () => previous += 1,
        onNextWeek: () => next += 1,
        onToday: () => today += 1,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      expect((previous, next, today), (1, 1, 1));

      // 没注入回调时（例如不在课表模块）这些键不会触发任何动作。
      await pumpShell(tester, size: const Size(1200, 900));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      expect(tester.takeException(), isNull);
    });

    testWidgets('输入框聚焦时 1-4、T、方向键不触发全局动作', (tester) async {
      final tapped = <int>[];
      var previous = 0;
      var today = 0;
      await pumpShell(
        tester,
        size: const Size(1200, 900),
        onTap: tapped.add,
        onPreviousWeek: () => previous += 1,
        onToday: () => today += 1,
        child: const Padding(
          padding: EdgeInsets.all(120),
          child: TextField(autofocus: true),
        ),
      );
      await tester.enterText(find.byType(TextField), '正在输入');
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();

      expect(tapped, isEmpty);
      expect(previous, 0);
      expect(today, 0);
      // 带修饰键的全局命令仍然可用。
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(tapped, [1]);
    });

    testWidgets('输入框聚焦时数字键不被快捷键消费，事件继续向上传递', (tester) async {
      final tapped = <int>[];
      final bubbled = <LogicalKeyboardKey>[];
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Focus(
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) bubbled.add(event.logicalKey);
              return KeyEventResult.ignored;
            },
            child: AdaptiveNavShell(
              currentIndex: 0,
              onTap: tapped.add,
              items: _items,
              child: const Padding(
                padding: EdgeInsets.all(120),
                child: TextField(autofocus: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);

      expect(tapped, isEmpty);
      expect(bubbled, contains(LogicalKeyboardKey.digit2));
    });
  });

  testWidgets('宽屏导航栏带品牌、底部动作与 Ctrl+K 命令面板入口', (tester) async {
    var commandPanel = 0;
    var quickAction = 0;
    await pumpShell(
      tester,
      size: const Size(1200, 900),
      onOpenCommandPalette: () => commandPanel += 1,
      railFooter: [
        DesktopRailButton(
          icon: Icons.search_rounded,
          label: '命令',
          shortcut: 'Ctrl+K',
          onTap: () => quickAction += 1,
        ),
      ],
    );

    // 汉字品牌标识与底部动作都在侧栏内。
    expect(find.text('梨'), findsOneWidget);
    expect(find.text('命令'), findsOneWidget);
    final brandRect = tester.getRect(find.text('梨'));
    final commandRect = tester.getRect(find.text('命令'));
    expect(brandRect.top, lessThan(commandRect.top));

    await tester.tap(find.text('命令'));
    expect(quickAction, 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(commandPanel, 1);
  });

  testWidgets('窄屏不渲染桌面端底部动作与品牌标识', (tester) async {
    await pumpShell(
      tester,
      size: const Size(420, 900),
      railFooter: [
        DesktopRailButton(
          icon: Icons.search_rounded,
          label: '命令',
          onTap: () {},
        ),
      ],
    );

    expect(find.byType(DesktopNavRail), findsNothing);
    expect(find.text('梨'), findsNothing);
    expect(find.text('命令'), findsNothing);
  });
}
