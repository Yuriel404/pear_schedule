import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/score_calc_rules.dart';
import 'package:njust_schedule/widgets/score_calc_rules_dialog.dart';

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showScoreCalcRulesDialog(context),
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
  testWidgets('规则弹窗同时展示勾选规则与综测口径', (tester) async {
    await _open(tester);

    expect(find.text(scoreCalcRulesTitle), findsOneWidget);
    expect(find.text(scoreCalcRuleSelection), findsOneWidget);
    expect(find.text(scoreCalcRuleAssessment), findsOneWidget);
    expect(find.text(scoreCalcRuleDefaultSelection), findsOneWidget);

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text(scoreCalcRulesTitle), findsNothing);
  });
}
