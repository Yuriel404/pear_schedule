import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/motion_spec.dart';
import 'package:njust_schedule/widgets/press_scale.dart';

void main() {
  group('MotionSpec', () {
    test('时长按作用范围递增', () {
      expect(MotionSpec.micro < MotionSpec.short, isTrue);
      expect(MotionSpec.short < MotionSpec.state, isTrue);
      expect(MotionSpec.state < MotionSpec.medium, isTrue);
      expect(MotionSpec.medium < MotionSpec.long, isTrue);
      expect(MotionSpec.long < MotionSpec.hero, isTrue);
    });

    test('复用曲线常量与 MD3 令牌一致', () {
      expect(MotionSpec.decelerate, Curves.easeOutCubic);
      expect(MotionSpec.accelerate, Curves.easeInCubic);
      expect(MotionSpec.emphasized, Curves.easeInOutCubicEmphasized);
      expect(MotionSpec.emphasizedDecelerate, isA<Cubic>());
      expect(MotionSpec.emphasizedAccelerate, isA<Cubic>());
    });

    testWidgets('系统减少动态效果时时长归零', (tester) async {
      late bool reduced;
      late Duration duration;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) {
              reduced = MotionSpec.reduced(context);
              duration = MotionSpec.durationOf(context, MotionSpec.medium);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(reduced, isTrue);
      expect(duration, Duration.zero);
    });

    test('全局转场覆盖 Android，iOS 保留平台侧滑', () {
      final builders = MotionSpec.pageTransitionsTheme.builders;
      expect(builders[TargetPlatform.android], isA<AppPageTransitionsBuilder>());
      expect(builders[TargetPlatform.iOS], isA<CupertinoPageTransitionsBuilder>());
    });
  });

  group('PressScale', () {
    testWidgets('点击触发回调', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PressScale(
                onTap: () => tapped++,
                child: const Text('tap'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('tap'));
      await tester.pumpAndSettle();
      expect(tapped, 1);
    });

    testWidgets('按下缩小、抬手回弹', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PressScale(
                onTap: () {},
                child: const Text('tap'),
              ),
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(tester.getCenter(find.text('tap')));
      await tester.pump();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1.0);
    });
  });
}
