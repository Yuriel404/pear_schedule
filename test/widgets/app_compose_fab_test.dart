import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_compose_fab.dart';

void main() {
  testWidgets('统一发布入口是右下角圆形加号，带工具提示', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: const SizedBox.expand(),
          floatingActionButton: AppComposeFab(onPressed: () => pressed++),
        ),
      ),
    );

    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(fab.tooltip, '发布');
    expect(
      Theme.of(tester.element(find.byType(FloatingActionButton))).useMaterial3,
      isTrue,
    );

    await tester.tap(find.byType(FloatingActionButton));
    expect(pressed, 1);
  });
}
