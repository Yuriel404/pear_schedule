import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/floating_nav_bar.dart';

void main() {
  const items = [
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

  Future<void> pumpBar(
    WidgetTester tester, {
    required ValueChanged<int> onTap,
    int currentIndex = 0,
    double width = 360,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Builder(
              builder: (context) => SizedBox(
                width: width,
                height: floatingNavBarHeight(context),
                child: FloatingNavBar(
                  currentIndex: currentIndex,
                  onTap: onTap,
                  items: items,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('三项都渲染，点击回调带正确的下标', (tester) async {
    final tapped = <int>[];
    await pumpBar(tester, onTap: tapped.add);

    expect(find.text('应用'), findsOneWidget);
    expect(find.text('课表'), findsOneWidget);
    expect(find.text('个人'), findsOneWidget);

    await tester.tap(find.text('课表'));
    await tester.tap(find.text('个人'));
    expect(tapped, [1, 2]);
  });

  testWidgets('选中项用实心图标，未选中用线框图标', (tester) async {
    await pumpBar(tester, onTap: (_) {}, currentIndex: 1);

    expect(find.byIcon(Icons.calendar_view_week_rounded), findsOneWidget);
    expect(find.byIcon(Icons.calendar_view_week_outlined), findsNothing);
    expect(find.byIcon(Icons.apps_outlined), findsOneWidget);
    expect(find.byIcon(Icons.apps_rounded), findsNothing);
  });

  testWidgets('窄屏 + 放大字体不溢出', (tester) async {
    await pumpBar(tester, onTap: (_) {}, width: 320, textScale: 1.3);
    expect(tester.takeException(), isNull);
    // 放大字体后胶囊应该跟着长高，标签才有地方放。
    expect(floatingNavBarHeight(tester.element(find.text('课表'))), greaterThan(kFloatingNavBarHeight));
  });

  testWidgets('涟漪收在图标胶囊里，不放整块高亮（M3 NavigationBar 做法）', (tester) async {
    await pumpBar(tester, onTap: (_) {}, width: 360);
    // byType 只认精确类型，导航项用的是 InkResponse 的私有子类，这里用谓词找。
    final finder = find.byWidgetPredicate((w) => w is InkResponse).first;
    final response = tester.widget<InkResponse>(finder);
    // 不再用「铺满整条」的不裁剪涟漪：那种做法在松手瞬间会把整条栏压暗一下。
    expect(response.containedInkWell, isTrue);
    expect(response.radius, isNull);
    // M3 导航项：按下只有涟漪，没有覆盖整格的高亮块。
    expect(response.highlightColor, Colors.transparent);
    final pressed = response.overlayColor?.resolve({WidgetState.pressed});
    expect(pressed, isNotNull);
    expect(pressed!.a, closeTo(0.10, 0.001)); // M3 按下状态层 10%

    // 涟漪矩形就是图标 + 文字那颗胶囊，远比一格（1/3）窄。
    final box = tester.renderObject<RenderBox>(finder);
    final rect = response.getRectCallback(box)?.call();
    expect(rect, isNotNull);
    expect(rect!.width, lessThan(360 / 3));
    expect(rect.height, lessThan(60));
  });

  test('底部留白至少盖住胶囊高度与外边距', () {
    // 留白公式不依赖 BuildContext 的部分：胶囊 + 上下外边距至少这么高。
    expect(kFloatingNavBarHeight + kFloatingNavBarMargin * 2, 88);
  });

  testWidgets('挂在 Scaffold 底部插槽上必须贴底，不能撑满整屏', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBody: true,
          body: const SizedBox.expand(),
          bottomNavigationBar: FloatingNavBarSlot(
            currentIndex: 0,
            onTap: (_) {},
            items: items,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byType(FloatingNavBar));
    expect(rect.height, kFloatingNavBarHeight);
    // 贴底：只差一圈外边距（测试环境没有系统导航栏 inset）。
    // 曾经因为壳子上套了 Center（默认填满可用高度），插槽被撑成整屏，
    // 胶囊被摆到屏幕正中——这条断言就是那时候漏掉的。
    expect(rect.bottom, 800 - kFloatingNavBarMargin);
    expect(rect.center.dy, greaterThan(700));
  });

  testWidgets('可给导航项挂引导定位键', (tester) async {
    final keys = List<GlobalKey>.generate(3, (_) => GlobalKey());
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: FloatingNavBar(
              currentIndex: 1,
              onTap: (_) {},
              items: items,
              itemKeys: keys,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final key in keys) {
      expect(key.currentContext, isNotNull);
    }
    expect(keys[1].currentContext, isNotNull);
  });

  testWidgets('键盘升起时让位：淡出且不拦点击', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            viewInsets: EdgeInsets.only(bottom: 300),
          ),
          child: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: FloatingNavBarSlot(
              currentIndex: 0,
              onTap: (_) {},
              items: items,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ignore = tester.widget<IgnorePointer>(
      find
          .ancestor(
            of: find.byType(FloatingNavBar),
            matching: find.byType(IgnorePointer),
          )
          .first,
    );
    expect(ignore.ignoring, isTrue);
    final opacity = tester.widget<AnimatedOpacity>(
      find
          .ancestor(
            of: find.byType(FloatingNavBar),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    );
    expect(opacity.opacity, 0);
  });
}
