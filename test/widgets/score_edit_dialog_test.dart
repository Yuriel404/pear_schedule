import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/score_edit_dialog.dart';

Future<void> _open(
  WidgetTester tester, {
  required String initial,
  bool hasSimulation = false,
  bool isPending = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showScoreEditDialog(
              context: context,
              courseTitle: '高等数学',
              initialScore: initial,
              hasSimulation: hasSimulation,
              isPending: isPending,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('应用输入的新分数', (tester) async {
    // 用页面上的状态文字读取弹窗返回值，避免 SnackBar 排队带来的不稳定。
    ScoreEditResult? captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () async {
                    captured = await showScoreEditDialog(
                      context: context,
                      courseTitle: '高等数学',
                      initialScore: '70',
                      hasSimulation: false,
                      isPending: false,
                    );
                  },
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('输入假设分数，看看对均分 / GPA 的影响'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '92');
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.action, ScoreEditAction.apply);
    expect(captured!.value, '92');
  });

  testWidgets('有模拟时提供撤销入口', (tester) async {
    await _open(tester, initial: '95', hasSimulation: true, isPending: true);
    expect(find.text('当前为模拟成绩（未保存，重启后失效）'), findsOneWidget);
    expect(find.text('撤销模拟'), findsOneWidget);

    await tester.tap(find.text('撤销模拟'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('取消不会返回结果', (tester) async {
    ScoreEditResult? captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                captured = await showScoreEditDialog(
                  context: context,
                  courseTitle: '线性代数',
                  initialScore: '',
                  hasSimulation: false,
                  isPending: false,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(captured, isNull);
  });
}
