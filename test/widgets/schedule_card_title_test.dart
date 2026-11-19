import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/course_text_display.dart';

const _style = TextStyle(
  fontSize: 14,
  height: 1.2,
  fontWeight: FontWeight.w700,
);

Future<void> _pumpTitle(
  WidgetTester tester, {
  required double width,
  required double height,
  required int maxLines,
  required int neededLines,
  String title = '体育(Ⅲ)-篮球(提高)',
  String group = '篮球(提高)',
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            height: height,
            child: ScheduleCardTitle(
              title: title,
              groupName: group,
              maxLines: maxLines,
              neededLines: neededLines,
              style: _style,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('ScheduleCardTitle 分组名', () {
    testWidgets('只剩一行时：分组名完整保留，课程名让位省略', (tester) async {
      await _pumpTitle(
        tester,
        width: 80,
        height: 20,
        maxLines: 1,
        neededLines: 2,
      );
      expect(tester.takeException(), isNull);
      // 分组名整段还在，没有被裁。
      expect(find.text('-篮球(提高)'), findsOneWidget);
      final group = tester.renderObject<RenderParagraph>(
        find.text('-篮球(提高)'),
      );
      expect(group.didExceedMaxLines, isFalse);
      // 课程名让出宽度，被省略号截断。
      final subject = tester.renderObject<RenderParagraph>(
        find.text('体育(Ⅲ)'),
      );
      expect(subject.didExceedMaxLines, isTrue);
      expect(tester.getSize(find.text('体育(Ⅲ)')).width, greaterThan(0));
    });

    testWidgets('分组名比整行还宽时缩放兜底，仍然一个字都不少', (tester) async {
      await _pumpTitle(
        tester,
        width: 40,
        height: 20,
        maxLines: 1,
        neededLines: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('-篮球(提高)'), findsOneWidget);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('-篮球(提高)'))
            .didExceedMaxLines,
        isFalse,
      );
    });

    testWidgets('两行以上：分组名单独一行，长分组名缩放而不是被裁', (tester) async {
      await _pumpTitle(
        tester,
        width: 48,
        height: 40,
        maxLines: 2,
        neededLines: 3,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('体育(Ⅲ)'), findsOneWidget);
      expect(find.text('-篮球(提高)'), findsOneWidget);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('-篮球(提高)'))
            .didExceedMaxLines,
        isFalse,
      );
    });

    testWidgets('放得下时不拆：整串标题仍是一个文本节点', (tester) async {
      await _pumpTitle(
        tester,
        width: 300,
        height: 40,
        maxLines: 2,
        neededLines: 2,
        title: '高等数学(Ⅰ)-B',
        group: 'B',
      );
      expect(tester.takeException(), isNull);
      expect(find.text('高等数学(Ⅰ)-B'), findsOneWidget);
      expect(find.text('-B'), findsNothing);
    });

    testWidgets('没有分组名时退回普通标题', (tester) async {
      await _pumpTitle(
        tester,
        width: 60,
        height: 20,
        maxLines: 1,
        neededLines: 2,
        title: '体育(Ⅲ)',
        group: '',
      );
      expect(tester.takeException(), isNull);
      expect(find.text('体育(Ⅲ)'), findsOneWidget);
    });
  });
}
