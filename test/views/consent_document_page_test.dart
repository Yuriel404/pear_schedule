import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/data/exam_score_disclaimer.dart';
import 'package:njust_schedule/views/consent_document_page.dart';

void main() {
  test('两份声明的核心句都必须使用加粗标记', () {
    const core = '**个人开发者不对';
    expect(examsDisclaimerText, contains(core));
    expect(scoresDisclaimerText, contains(core));
    // 各自的保证范围要落在自己的数据上，不能互相复制。
    expect(examsDisclaimerText, contains('不对考试信息的准确性'));
    expect(scoresDisclaimerText, contains('不对成绩数据的准确性'));
  });

  testWidgets('行内 ** 渲染为加粗，且不残留星号', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showConsentDocumentPage(
                  context,
                  title: '测试声明',
                  content: '普通文字 **重点句子** 结尾。',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 星号只用于标记，不能被用户看到。
    expect(find.textContaining('**'), findsNothing);

    // 递归展开所有 span：加粗可能落在子 span 上，直接看顶层 children 会漏。
    final boldText = tester
        .widgetList<RichText>(find.byType(RichText))
        .expand((widget) => _flatten(widget.text))
        .where((span) => span.style?.fontWeight == FontWeight.w700)
        .map((span) => span.toPlainText())
        .join();
    expect(boldText, contains('重点句子'));
  });
}

Iterable<TextSpan> _flatten(InlineSpan span) sync* {
  if (span is! TextSpan) return;
  yield span;
  for (final child in span.children ?? const <InlineSpan>[]) {
    yield* _flatten(child);
  }
}
