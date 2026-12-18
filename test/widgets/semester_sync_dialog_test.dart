import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/semester_sync_plan.dart';
import 'package:njust_schedule/widgets/semester_sync_dialog.dart';

void main() {
  testWidgets('研究生没有本科教务来源：冲突弹窗不出现教务处行和按钮，可选云端/智慧理工', (tester) async {
    final plan = SemesterSyncPlan.sourceConflict(
      semester: '2026-2027-1',
      cloudDate: DateTime(2026, 8, 24),
      ehall2Date: DateTime(2026, 8, 31),
    );
    SemesterSyncChoice? choice;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  choice = await showSemesterSyncDialog(context, plan);
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('教务处系统'), findsNothing);
    expect(find.text('使用教务处日期'), findsNothing);
    expect(find.text('云端校历'), findsOneWidget);
    expect(find.text('智慧理工周历'), findsOneWidget);
    expect(find.text('使用云端校历日期'), findsOneWidget);
    expect(find.text('使用智慧理工日期'), findsOneWidget);
    expect(find.text('稍后自己设置'), findsOneWidget);

    await tester.tap(find.text('使用智慧理工日期'));
    await tester.pumpAndSettle();
    expect(choice, SemesterSyncChoice.useEhall2);
  });

  testWidgets('三个来源都在时：冲突弹窗三行三按钮齐全，可按来源关闭', (tester) async {
    final plan = SemesterSyncPlan.sourceConflict(
      semester: '2026-2027-1',
      jwcDate: DateTime(2026, 8, 24),
      cloudDate: DateTime(2026, 8, 24),
      ehall2Date: DateTime(2026, 8, 31),
      localDate: DateTime(2026, 9, 4),
    );
    SemesterSyncChoice? choice;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  choice = await showSemesterSyncDialog(context, plan);
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('教务处系统'), findsOneWidget);
    expect(find.text('云端校历'), findsOneWidget);
    expect(find.text('智慧理工周历'), findsOneWidget);
    expect(find.text('当前设置'), findsOneWidget);
    expect(find.text('使用教务处日期'), findsOneWidget);
    expect(find.text('使用云端校历日期'), findsOneWidget);
    expect(find.text('使用智慧理工日期'), findsOneWidget);
    expect(find.text('保留本地设置'), findsOneWidget);

    await tester.tap(find.text('保留本地设置'));
    await tester.pumpAndSettle();
    expect(choice, SemesterSyncChoice.keepLocal);
  });
}
