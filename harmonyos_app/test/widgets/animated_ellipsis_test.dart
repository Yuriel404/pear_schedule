import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/animated_ellipsis.dart';

void main() {
  const step = Duration(milliseconds: 300);

  Widget buildApp({bool disableAnimations = false}) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: const Scaffold(
          body: Center(
            child: AnimatedEllipsis(key: Key('ellipsis'), text: '同步中'),
          ),
        ),
      ),
    );
  }

  RichText richText(WidgetTester tester) => tester.widget<RichText>(
    find.descendant(
      of: find.byKey(const Key('ellipsis')),
      matching: find.byType(RichText),
    ),
  );

  /// 组件自己拼出来的那段 span。
  ///
  /// `Text.rich` 会把它再包一层（带上与 DefaultTextStyle 合并后的样式），
  /// 所以要看点的个数得往里走一层。
  TextSpan ellipsisSpan(WidgetTester tester) {
    final outer = richText(tester).text as TextSpan;
    return outer.children!.whereType<TextSpan>().first;
  }

  List<TextSpan> dots(WidgetTester tester) => ellipsisSpan(tester).children!
      .whereType<TextSpan>()
      .where((child) => child.text == '.')
      .toList();

  /// 当前点亮了几个点：未点亮的点靠「完全透明」占位，据此区分。
  int litDots(WidgetTester tester) => dots(
    tester,
  ).where((dot) => dot.style == null || (dot.style!.color?.a ?? 1) > 0).length;

  testWidgets('点的位置始终占位：整段文案是「同步中...」', (tester) async {
    await tester.pumpWidget(buildApp());

    expect(ellipsisSpan(tester).toPlainText(), '同步中...');
    // 三个点各占一个字符位，宽度恒定，按钮不会随着动画左右抖。
    expect(dots(tester).length, 3);
  });

  testWidgets('省略号循环点亮：0 → 1 → 2 → 3，点满停一拍再回到起点', (tester) async {
    await tester.pumpWidget(buildApp());
    expect(litDots(tester), 0);

    await tester.pump(step);
    expect(litDots(tester), 1);

    await tester.pump(step);
    expect(litDots(tester), 2);

    await tester.pump(step);
    expect(litDots(tester), 3);

    // 点满之后多留的一拍：仍然是三个点（不会刚满就闪没）。
    await tester.pump(const Duration(milliseconds: 150));
    expect(litDots(tester), 3);

    // 越过一整轮回到起点。
    await tester.pump(const Duration(milliseconds: 200));
    expect(litDots(tester), 0);
  });

  testWidgets('系统开启「减少动画」时不再循环，直接显示完整的三个点', (tester) async {
    await tester.pumpWidget(buildApp(disableAnimations: true));
    expect(litDots(tester), 3);

    await tester.pump(step * 2);
    expect(litDots(tester), 3);
  });

  testWidgets('不自带样式时沿用上层 DefaultTextStyle 的颜色', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DefaultTextStyle(
            style: TextStyle(fontSize: 20, color: Color(0xFF123456)),
            child: AnimatedEllipsis(key: Key('ellipsis'), text: '同步中'),
          ),
        ),
      ),
    );

    // 未点亮的点与文案同色、只是完全透明：这样切换主题/禁用态都不会出现异色。
    final hidden = dots(tester).last.style!.color!;
    expect(hidden.a, 0);
    expect(hidden.r, closeTo(0x12 / 255, 0.01));
    expect(hidden.g, closeTo(0x34 / 255, 0.01));
    expect(hidden.b, closeTo(0x56 / 255, 0.01));
  });
}
