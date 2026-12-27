import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/widgets/feature_guide_overlay.dart';

void main() {
  testWidgets('引导卡片避开底部遮挡（悬浮导航条）', (tester) async {
    final targetKey = GlobalKey();
    const screenSize = Size(390, 844);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: screenSize),
          child: Scaffold(
            body: Stack(
              children: [
                Positioned(
                  left: 40,
                  top: 420,
                  child: SizedBox(
                    key: targetKey,
                    width: 120,
                    height: 50,
                    child: const ColoredBox(color: Colors.blue),
                  ),
                ),
                Positioned.fill(
                  child: FeatureGuideOverlay(
                    bottomObstruction: 140,
                    steps: [
                      FeatureGuideStep(
                        targetKey: targetKey,
                        title: '测试引导',
                        description: '卡片不应被底部的悬浮导航条盖住',
                      ),
                    ],
                    onFinished: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final titleFinder = find.text('测试引导');
    expect(titleFinder, findsOneWidget);

    final cardRect = tester.getRect(titleFinder);
    // 遮挡 140，卡片应在屏幕高度 - 140 之上。
    expect(cardRect.bottom, lessThanOrEqualTo(screenSize.height - 140));
  });

  testWidgets('没有遮挡时卡片仍贴着目标显示', (tester) async {
    final targetKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 40,
                top: 200,
                child: SizedBox(
                  key: targetKey,
                  width: 120,
                  height: 50,
                  child: const ColoredBox(color: Colors.blue),
                ),
              ),
              Positioned.fill(
                child: FeatureGuideOverlay(
                  steps: [
                    FeatureGuideStep(
                      targetKey: targetKey,
                      title: '目标下方',
                      description: '卡片应在目标下方',
                    ),
                  ],
                  onFinished: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final titleFinder = find.text('目标下方');
    expect(titleFinder, findsOneWidget);
    final titleRect = tester.getRect(titleFinder);
    // 目标的底边在 250，卡片标题应在目标下方。
    expect(titleRect.top, greaterThanOrEqualTo(250));
  });
}
