import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_section_card.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

BoxDecoration _decorationOf(WidgetTester tester) {
  final container = tester.widget<Container>(find.byType(Container).first);
  return container.decoration! as BoxDecoration;
}

void main() {
  testWidgets('默认形态：圆角 16、留白 18、带阴影', (tester) async {
    await _pump(tester, const AppSectionCard(title: '标题', child: Text('正文')));

    final decoration = _decorationOf(tester);
    expect(decoration.borderRadius, BorderRadius.circular(16));
    expect(decoration.boxShadow, isNotEmpty);

    final container = tester.widget<Container>(find.byType(Container).first);
    expect(container.padding, const EdgeInsets.all(18));
  });

  testWidgets('标题 18 号、说明 13 号，说明紧跟标题', (tester) async {
    await _pump(
      tester,
      const AppSectionCard(title: '标题', description: '说明', child: Text('正文')),
    );

    final title = tester.widget<Text>(find.text('标题'));
    final description = tester.widget<Text>(find.text('说明'));
    expect(title.style!.fontSize, 18);
    // 标题字重从 w700 收到 w600：18px 中文用 700 会糊，层级靠字号与颜色建立。
    expect(title.style!.fontWeight, FontWeight.w600);
    expect(description.style!.fontSize, 13);
    expect(
      tester.getRect(find.text('说明')).top,
      greaterThan(tester.getRect(find.text('标题')).bottom),
    );
  });

  testWidgets('紧凑档位：标题 15 号、正文间距 12', (tester) async {
    await _pump(
      tester,
      const AppSectionCard(
        title: '标题',
        density: AppSectionDensity.compact,
        child: Text('正文'),
      ),
    );

    expect(tester.widget<Text>(find.text('标题')).style!.fontSize, 15);
    expect(
      tester.getRect(find.text('正文')).top -
          tester.getRect(find.text('标题')).bottom,
      12,
    );
  });

  testWidgets('没有正文时不留下多余的空白', (tester) async {
    await _pump(tester, const AppSectionCard(title: '标题', description: '说明'));

    final height = tester.getSize(find.byType(AppSectionCard)).height;
    // 18 上 + 标题 22.5 + 6 + 说明 19.5 + 18 下 = 84
    expect(height, lessThan(90));
  });

  testWidgets('trailing 排在标题右侧', (tester) async {
    await _pump(
      tester,
      const AppSectionCard(
        title: '标题',
        trailing: Text('3 项'),
        child: Text('正文'),
      ),
    );

    final title = tester.getRect(find.text('标题'));
    final trailing = tester.getRect(find.text('3 项'));
    // 标题占满左侧剩余宽度（Expanded 是紧约束，文字框右边缘就贴到 trailing），
    // 所以这里比中线更有意义：trailing 的中线必须在标题中线右侧。
    expect(trailing.center.dx, greaterThan(title.center.dx));
    expect(trailing.left, greaterThanOrEqualTo(title.right - 0.01));
  });

  testWidgets('传 elevated: false 时不画阴影，圆角不变', (tester) async {
    await _pump(
      tester,
      const AppSectionCard(title: '标题', elevated: false, child: Text('正文')),
    );

    final decoration = _decorationOf(tester);
    expect(decoration.boxShadow, isNull);
    expect(decoration.borderRadius, BorderRadius.circular(16));
  });

  testWidgets('传 padding 时覆盖默认留白', (tester) async {
    await _pump(
      tester,
      const AppSectionCard(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Text('正文'),
      ),
    );

    final container = tester.widget<Container>(find.byType(Container).first);
    expect(
      container.padding,
      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    );
  });
}
