import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_colors.dart';
import 'package:njust_schedule/app/app_dimens.dart';
import 'package:njust_schedule/widgets/app_field.dart';

/// 统一输入框的三件事：圆角 14、提示 13.5、图标 20。
///
/// 这三个数此前分别是 11/12/14/18、12.5/13/13.5/14、20/24，同一个应用里点开两个
/// 页面看到的框不一样。测试锁住取值，以后改口径必须同时改这里。
void main() {
  Future<BuildContext> pumpField(
    WidgetTester tester, {
    required Widget child,
  }) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return Center(child: child);
            },
          ),
        ),
      ),
    );
    return captured;
  }

  testWidgets('输入框与下拉框同排时高度一致', (tester) async {
    await pumpField(
      tester,
      child: SizedBox(
        width: 320,
        child: AppFieldRow(
          children: [
            Expanded(
              child: AppTextField(
                controller: TextEditingController(),
                labelText: '联系人',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppDropdownField<String>(
                value: 'LXFS_SJ',
                label: '类型',
                items: const [
                  DropdownMenuItem(value: 'LXFS_SJ', child: Text('手机')),
                ],
                onChanged: (_) {},
              ),
            ),
          ],
        ),
      ),
    );

    final textHeight = tester.getSize(find.byType(TextField)).height;
    final dropdownHeight = tester
        .getSize(find.byType(AppDropdownField<String>))
        .height;
    expect(dropdownHeight, closeTo(textHeight, 1));
  });

  testWidgets('点击输入框外部会释放焦点，搜索框不会一直停在输入态', (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await pumpField(
      tester,
      child: AppTextField(
        controller: TextEditingController(),
        focusNode: focusNode,
        hintText: '搜索功能',
        prefixIcon: Icons.search_rounded,
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);

    // 点在输入框之外的页面空白处。
    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    expect(focusNode.hasFocus, isFalse);
  });

  testWidgets('装饰：圆角 14、填充 cardSoft、常驻 divider 描边、聚焦 accentDeep 1.2', (
    tester,
  ) async {
    final context = await pumpField(
      tester,
      child: AppTextField(
        controller: TextEditingController(),
        hintText: '搜索物品名称或描述',
        prefixIcon: Icons.search_rounded,
      ),
    );

    final decoration = appFieldDecoration(
      context,
      hintText: '搜索物品名称或描述',
      prefixIcon: Icons.search_rounded,
    );

    expect(AppRadius.field, 14);
    expect(decoration.filled, isTrue);
    expect(decoration.fillColor, AppColors.cardSoft(context));

    final enabled = decoration.enabledBorder! as OutlineInputBorder;
    expect(enabled.borderRadius, BorderRadius.circular(AppRadius.field));
    expect(enabled.borderSide.color, AppColors.divider(context));

    final focused = decoration.focusedBorder! as OutlineInputBorder;
    expect(focused.borderRadius, BorderRadius.circular(AppRadius.field));
    expect(focused.borderSide.color, AppColors.accentDeep(context));
    expect(focused.borderSide.width, 1.2);
  });

  // 「页面底色上可以不描边」这一支在本应用里没有可用场合：页面底色 #F8F4FF 与
  // 填充色 #F7F4FF 只差 1/255。这条测试就是防止有人再把它做成「可配置」。
  testWidgets('未聚焦时也描边，不靠聚焦才出现边线', (tester) async {
    final context = await pumpField(
      tester,
      child: AppTextField(
        controller: TextEditingController(),
        hintText: '书名 / 作者 / ISBN…',
        prefixIcon: Icons.search_rounded,
      ),
    );

    final decoration = appFieldDecoration(context, hintText: '书名 / 作者 / ISBN…');
    final enabled = decoration.enabledBorder! as OutlineInputBorder;
    expect(enabled.borderSide, isNot(BorderSide.none));
    expect(enabled.borderSide.width, greaterThan(0));
  });

  testWidgets('提示 13.5、输入内容 14、前缀图标 20', (tester) async {
    await pumpField(
      tester,
      child: AppTextField(
        controller: TextEditingController(),
        hintText: '搜索物品名称或描述',
        prefixIcon: Icons.search_rounded,
      ),
    );

    expect(AppFieldMetrics.hintSize, 13.5);
    expect(AppFieldMetrics.textSize, 14);
    expect(AppFieldMetrics.iconSize, 20);

    final hint = tester.widget<Text>(find.text('搜索物品名称或描述'));
    expect(hint.style!.fontSize, AppFieldMetrics.hintSize);

    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.size, AppFieldMetrics.iconSize);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style!.fontSize, AppFieldMetrics.textSize);
  });

  testWidgets('提示字号必须小于输入内容字号，否则提示会盖过内容', (tester) async {
    expect(AppFieldMetrics.hintSize, lessThan(AppFieldMetrics.textSize));
  });

  testWidgets('前缀与后缀图标分别落在装饰的两侧', (tester) async {
    final context = await pumpField(
      tester,
      child: AppTextField(
        controller: TextEditingController(),
        hintText: '搜索',
        prefixIcon: Icons.search_rounded,
        suffixIcon: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () {},
        ),
      ),
    );

    final decoration = appFieldDecoration(
      context,
      hintText: '搜索',
      prefixIcon: Icons.search_rounded,
      suffixIcon: IconButton(
        icon: const Icon(Icons.arrow_forward_rounded),
        onPressed: () {},
      ),
    );
    expect(decoration.prefixIcon, isA<Icon>());
    expect(decoration.suffixIcon, isA<IconButton>());
  });

  // 自定义课程的三个表单字段用 label 而不是提示文字。带 label 时未聚焦状态下
  // 只显示 label，hint 要等聚焦才出来——这条顺带说明为什么那里的字段没有 hint。
  testWidgets('labelText 走同一套圆角与描边', (tester) async {
    final context = await pumpField(
      tester,
      child: AppTextField(
        controller: TextEditingController(),
        labelText: '课程名称',
      ),
    );

    expect(find.text('课程名称'), findsOneWidget);

    final decoration = appFieldDecoration(context, labelText: '课程名称');
    expect(
      (decoration.enabledBorder! as OutlineInputBorder).borderRadius,
      BorderRadius.circular(AppRadius.field),
    );
  });

  testWidgets('输入内容字号与 AppFieldMetrics.textStyle 一致', (tester) async {
    final context = await pumpField(
      tester,
      child: AppTextField(controller: TextEditingController(), hintText: '搜索'),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    final shared = AppFieldMetrics.textStyle(context);
    expect(field.style!.fontSize, shared.fontSize);
    expect(field.style!.color, shared.color);
  });
}
