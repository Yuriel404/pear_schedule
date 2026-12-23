import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/list_skeleton.dart';

Widget _host({required Brightness brightness, int itemCount = 5}) {
  return MaterialApp(
    theme: brightness == Brightness.dark ? ThemeData.dark() : ThemeData.light(),
    home: Scaffold(body: ListSkeleton(itemCount: itemCount)),
  );
}

void main() {
  testWidgets('默认铺出 5 张占位卡片，不再用居中转圈', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(brightness: Brightness.light));

    for (var i = 0; i < 5; i += 1) {
      expect(find.byKey(ValueKey('list_skeleton_card_$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('list_skeleton_card_5')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('深浅色都能渲染，读屏只保留「正在加载」一句', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(brightness: Brightness.dark, itemCount: 2));

    expect(find.byKey(const ValueKey('list_skeleton_card_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('list_skeleton_card_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('list_skeleton_card_2')), findsNothing);
    expect(find.bySemanticsLabel('正在加载'), findsOneWidget);
    // 测试结束前必须自己释放，否则 widget_tester 的收尾校验会报错。
    handle.dispose();
  });

  testWidgets('inline 版本可放进外层 ListView，不创建第二层滚动视图', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: const [
              ListSkeleton(itemCount: 3, inline: true, pulse: true),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('list_skeleton_card_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('list_skeleton_card_2')), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('StudyRoomSkeleton', () {
    Widget host({int itemCount = 4}) => MaterialApp(
      home: Scaffold(
        body: ListView(children: [StudyRoomSkeleton(itemCount: itemCount)]),
      ),
    );

    testWidgets('铺出日期条与占位房间卡，不吃固定高度', (tester) async {
      await tester.pumpWidget(host());

      for (var i = 0; i < 4; i += 1) {
        expect(
          find.byKey(ValueKey('study_room_skeleton_card_$i')),
          findsOneWidget,
        );
      }
      expect(
        find.byKey(const ValueKey('study_room_skeleton_card_4')),
        findsNothing,
      );
      // 它是插进页面 ListView 的 Column，不能自带滚动视图
      expect(find.byType(ListView), findsOneWidget);
    });

    testWidgets('读屏同样只报一句「正在加载」', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(itemCount: 2));

      expect(find.bySemanticsLabel('正在加载'), findsOneWidget);
      handle.dispose();
    });
  });
}
