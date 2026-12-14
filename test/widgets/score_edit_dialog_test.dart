import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_dialog.dart';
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
    expect(find.byType(AppDialog), findsNothing);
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

  // ---------------------------------------------------------------------
  // 输入方式必须跟着成绩类型走：百分制管范围、等级制只能选
  // ---------------------------------------------------------------------

  testWidgets('等级制课程不提供自由输入，只给等级下拉', (tester) async {
    final holder = await _openWithResult(tester, initial: '优');

    expect(find.byKey(const Key('score_edit_percent')), findsNothing);
    expect(find.byKey(const Key('score_edit_grade')), findsOneWidget);

    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(holder.value?.value, '优');
  });

  testWidgets('等级制可以改成别的等级', (tester) async {
    final holder = await _openWithResult(tester, initial: '优');

    await tester.tap(find.byKey(const Key('score_edit_grade')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('良').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(holder.value?.value, '良');
  });

  testWidgets('百分制超过 100 不能提交', (tester) async {
    final holder = await _openWithResult(tester, initial: '70');

    await tester.enterText(find.byKey(const Key('score_edit_percent')), '150');
    await tester.pumpAndSettle();

    expect(find.text('分数应在 0–100 之间'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '应用'),
    );
    expect(button.onPressed, isNull);

    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(holder.value, isNull);
  });

  testWidgets('百分制 0 与 100 都合法', (tester) async {
    final holder = await _openWithResult(tester, initial: '70');

    await tester.enterText(find.byKey(const Key('score_edit_percent')), '0');
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(holder.value?.value, '0');

    final second = await _openWithResult(tester, initial: '70');
    await tester.enterText(find.byKey(const Key('score_edit_percent')), '100');
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(second.value?.value, '100');
  });

  testWidgets('未出分默认百分制', (tester) async {
    await _openWithResult(tester, initial: '');

    expect(find.byKey(const Key('score_edit_percent')), findsOneWidget);
    expect(find.byKey(const Key('score_edit_grade')), findsNothing);
  });

  testWidgets('等级制可以切到百分制并填数字', (tester) async {
    final holder = await _openWithResult(tester, initial: '优');
    expect(find.byKey(const Key('score_edit_percent')), findsNothing);

    await tester.tap(find.text('百分制'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('score_edit_percent')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('score_edit_percent')), '85');
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(holder.value?.value, '85');
  });

  testWidgets('百分制可以切到等级制并选等级', (tester) async {
    final holder = await _openWithResult(tester, initial: '92');
    expect(find.byKey(const Key('score_edit_grade')), findsNothing);

    await tester.tap(find.text('等级制'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('score_edit_grade')), findsOneWidget);

    await tester.tap(find.byKey(const Key('score_edit_grade')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('及格').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(holder.value?.value, '及格');
  });
}

class _ResultHolder {
  ScoreEditResult? value;
}

/// 打开弹窗并返回一个持有结果的容器（弹窗关闭后才有值）。
Future<_ResultHolder> _openWithResult(
  WidgetTester tester, {
  required String initial,
}) async {
  final holder = _ResultHolder();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              holder.value = await showScoreEditDialog(
                context: context,
                courseTitle: '高等数学',
                initialScore: initial,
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
  return holder;
}
