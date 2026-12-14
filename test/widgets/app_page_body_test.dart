import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_page_body.dart';

void main() {
  testWidgets('宽屏下正文限制最大宽度并水平居中', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const key = ValueKey('body');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppPageBody(
            maxWidth: 840,
            child: SizedBox(key: key, height: 20),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byKey(key));
    expect(rect.width, 840);
    expect(rect.left, 180);
  });

  testWidgets('窄屏下正文铺满可用宽度', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const key = ValueKey('body');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppPageBody(
            maxWidth: 840,
            child: SizedBox(key: key, height: 20),
          ),
        ),
      ),
    );

    expect(tester.getRect(find.byKey(key)).width, 400);
  });
}
