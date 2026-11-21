import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/widgets/exam_editor_dialog.dart';

/// 自建考试编辑框的交互：为空要拦、能返回结果、认不出的时间要提示但不拦。
void main() {
  Future<ExamEntry?> open(WidgetTester tester, {ExamEntry? initial}) async {
    ExamEntry? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await ExamEditorDialog.show(context, initial: initial);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('名称为空时不关闭并给提示', (tester) async {
    await open(tester);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('考试名称不能为空'), findsOneWidget);
    expect(find.text('新增考试'), findsOneWidget, reason: '弹窗应仍然在');
  });

  testWidgets('时间必填', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(0), '高等数学补考');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('请填写考试时间'), findsOneWidget);
  });

  testWidgets('填写完整后返回可保存的条目', (tester) async {
    ExamEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                saved = await ExamEditorDialog.show(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), '高等数学补考');
    await tester.enterText(find.byType(TextField).at(1), '2026-12-28 14:00~16:00');
    await tester.enterText(find.byType(TextField).at(2), 'Ⅳ-C102');
    await tester.enterText(find.byType(TextField).at(3), '12');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.courseName, '高等数学补考');
    expect(saved!.examTime, '2026-12-28 14:00~16:00');
    expect(saved!.examRoom, 'Ⅳ-C102');
    expect(saved!.seatNumber, '12');
    expect(saved!.isCustom, isTrue);
  });

  testWidgets('认不出的时间给出提示但仍可保存', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).at(0), '某竞赛');
    await tester.enterText(find.byType(TextField).at(1), '下周三下午');
    await tester.pumpAndSettle();

    expect(find.textContaining('认不出这个时间格式'), findsOneWidget);
    // 仍可保存：学生自己想记的东西，不该被格式卡住。
    expect(find.text('保存'), findsOneWidget);
  });
}
