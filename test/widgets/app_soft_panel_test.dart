import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_colors.dart';
import 'package:njust_schedule/app/app_dimens.dart';
import 'package:njust_schedule/widgets/app_soft_panel.dart';

Future<void> _pump(WidgetTester tester, Widget panel) async {
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: Center(child: panel))),
  );
}

void main() {
  testWidgets('软底面板：cardSoft 底色、圆角 16、细描边、不带阴影', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (inner) {
              context = inner;
              return const AppSoftPanel(child: SizedBox(height: 40));
            },
          ),
        ),
      ),
    );

    final panel = tester.widget<Container>(find.byType(Container).first);
    final decoration = panel.decoration! as BoxDecoration;
    expect(decoration.color, AppColors.cardSoft(context));
    expect(decoration.borderRadius, BorderRadius.circular(AppRadius.card));
    expect(decoration.border, isNotNull);
    expect(decoration.boxShadow, isNull);
  });

  testWidgets('minHeight 是下限，内容比它矮时撑到下限', (tester) async {
    await _pump(
      tester,
      const AppSoftPanel(minHeight: 160, child: SizedBox(height: 20)),
    );

    expect(tester.getSize(find.byType(AppSoftPanel)).height, 160);
  });

  testWidgets('内容比 minHeight 高时按内容高度', (tester) async {
    await _pump(
      tester,
      const AppSoftPanel(minHeight: 160, child: SizedBox(height: 240)),
    );

    // 描边宽度 1 会算进内边距，上下各一像素。
    expect(tester.getSize(find.byType(AppSoftPanel)).height, 240 + 2);
  });

  testWidgets('不给 minHeight 时高度由内容决定', (tester) async {
    await _pump(tester, const AppSoftPanel(child: SizedBox(height: 20)));

    expect(tester.getSize(find.byType(AppSoftPanel)).height, 20 + 2);
  });
}
