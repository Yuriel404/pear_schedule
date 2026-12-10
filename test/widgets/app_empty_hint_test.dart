import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_colors.dart';
import 'package:njust_schedule/widgets/app_empty_hint.dart';

void main() {
  testWidgets('一句居中灰字：14 号、字重 600、居中', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (inner) {
              context = inner;
              return const AppEmptyHint(message: '输入教师姓名开始搜索');
            },
          ),
        ),
      ),
    );

    final text = tester.widget<Text>(find.text('输入教师姓名开始搜索'));
    expect(text.style!.fontSize, 14);
    expect(text.style!.fontWeight, FontWeight.w600);
    expect(text.style!.color, AppColors.textSecondary(context));
    expect(text.textAlign, TextAlign.center);
  });

  // 「正在查询」那种要自己画文字（AnimatedEllipsis）的场合通过 textStyle
  // 复用同一套排版。两处必须是同一组数字，否则同一块区域会出现两种字号。
  testWidgets('textStyle 与实际排版的文字一致', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (inner) {
              context = inner;
              return const AppEmptyHint(message: '没有匹配的教师，换个关键词试试');
            },
          ),
        ),
      ),
    );

    final rendered = tester.widget<Text>(find.text('没有匹配的教师，换个关键词试试'));
    final shared = AppEmptyHint.textStyle(context);
    expect(shared.fontSize, rendered.style!.fontSize);
    expect(shared.fontWeight, rendered.style!.fontWeight);
    expect(shared.height, rendered.style!.height);
    expect(shared.color, rendered.style!.color);
  });
}
