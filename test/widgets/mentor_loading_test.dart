import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/mentor_loading.dart';

void main() {
  testWidgets('导师加载态显示进度条与脉冲骨架', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MentorLoading(itemCount: 3))),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    for (var i = 0; i < 3; i += 1) {
      expect(find.byKey(ValueKey('list_skeleton_card_$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('list_skeleton_card_3')), findsNothing);
    expect(find.bySemanticsLabel('正在加载'), findsOneWidget);
    expect(find.byType(ListView), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    handle.dispose();
  });

  testWidgets('刷新已有内容时只显示进度条', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MentorLoading())),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('list_skeleton_card_0')), findsNothing);
  });
}
