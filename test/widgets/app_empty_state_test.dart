import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_empty_state.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

/// 卡片外壳是 `AppEmptyState` 自己的 `Container`，取它的 decoration 检查外观。
BoxDecoration _decorationOf(WidgetTester tester) {
  final container = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(AppEmptyState),
          matching: find.byType(Container),
        )
        .first,
  );
  return container.decoration! as BoxDecoration;
}

void main() {
  // 考试安排、成绩学分、选课汇总三处都把空态直接放在 Scaffold 的 body 里，
  // 高度约束是有界的。卡片必须只有内容那么高，不能把整段可用高度铺满。
  testWidgets('作为页面正文时卡片不拉伸到整屏', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: AppEmptyState(
              icon: Icons.fact_check_outlined,
              title: '尚未登录',
              message: '先在个人页连接教务系统，再进入考试安排。',
            ),
          ),
        ),
      ),
    );

    final card = tester.getSize(find.byType(Container).first);
    expect(card.height, lessThan(220));
    // 宽度仍然铺满可用宽度
    expect(card.width, closeTo(800 - 32, 0.5));
  });

  testWidgets('卡片形态自带外壳、圆角与阴影', (tester) async {
    await _pump(
      tester,
      const AppEmptyState(
        icon: Icons.inbox_outlined,
        title: '没有找到相关记录',
        message: '换个关键词试试。',
      ),
    );

    final decoration = _decorationOf(tester);
    expect(decoration.borderRadius, BorderRadius.circular(28));
    expect(decoration.boxShadow, isNotEmpty);
  });

  testWidgets('无外壳形态只排内容，不加装饰', (tester) async {
    await _pump(
      tester,
      const AppEmptyState(
        icon: Icons.inbox_outlined,
        title: '没有找到相关记录',
        variant: AppEmptyStateVariant.plain,
      ),
    );

    // plain 时不建外层 Container，因此 AppEmptyState 下面不存在带
    // decoration 的 Container（图标底板那个是圆角方块，没有阴影）。
    final decorated = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(AppEmptyState),
            matching: find.byType(Container),
          ),
        )
        .where((c) => c.decoration is BoxDecoration)
        .map((c) => c.decoration! as BoxDecoration)
        .where((d) => d.boxShadow != null && d.boxShadow!.isNotEmpty);
    expect(decorated, isEmpty);
  });

  testWidgets('标题 18 号粗体，说明 14 号，两者都居中', (tester) async {
    await _pump(
      tester,
      const AppEmptyState(
        icon: Icons.inbox_outlined,
        title: '没有找到相关记录',
        message: '换个关键词试试。',
        variant: AppEmptyStateVariant.plain,
      ),
    );

    final title = tester.widget<Text>(find.text('没有找到相关记录'));
    final message = tester.widget<Text>(find.text('换个关键词试试。'));
    expect(title.style!.fontSize, 18);
    expect(title.style!.fontWeight, FontWeight.w700);
    expect(message.style!.fontSize, 14);
    expect(title.textAlign, TextAlign.center);
    expect(message.textAlign, TextAlign.center);
  });

  testWidgets('只给说明也能排出来', (tester) async {
    await _pump(
      tester,
      const AppEmptyState(
        icon: Icons.cloud_off_rounded,
        message: '网络不可用。',
        variant: AppEmptyStateVariant.plain,
      ),
    );

    expect(find.text('网络不可用。'), findsOneWidget);
  });

  testWidgets('动作竖排，两个及以上时中间留出间距', (tester) async {
    await _pump(
      tester,
      AppEmptyState(
        icon: Icons.error_outline_rounded,
        title: '打不开',
        variant: AppEmptyStateVariant.plain,
        actions: <Widget>[
          FilledButton(onPressed: () {}, child: const Text('重试')),
          TextButton(onPressed: () {}, child: const Text('换个方式')),
        ],
      ),
    );

    final retry = tester.getRect(find.widgetWithText(FilledButton, '重试'));
    final other = tester.getRect(find.widgetWithText(TextButton, '换个方式'));
    expect(other.top, greaterThan(retry.bottom));
    expect(other.top - retry.bottom, 8);
    // 纵向排，起点对齐在水平中线上
    expect(other.center.dx, closeTo(retry.center.dx, 0.5));
  });

  testWidgets('没有动作时不挤占高度', (tester) async {
    await _pump(
      tester,
      const AppEmptyState(
        title: '暂无内容',
        variant: AppEmptyStateVariant.plain,
      ),
    );

    expect(find.text('暂无内容'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });

  // 查询页（教室课表、课程地点）的「还没输入」态要给出可点的示例词：
  // 点一下即填入并直接查询。此前这组能力在 QueryEmptyState 里另写一份。
  testWidgets('示例词是胶囊，点了回调被点的那个词', (tester) async {
    String? tapped;
    await _pump(
      tester,
      AppEmptyState(
        icon: Icons.place_outlined,
        title: '查询某课程的上课地点',
        variant: AppEmptyStateVariant.plain,
        suggestions: const ['高等数学', '大学物理'],
        onSuggestionTap: (value) => tapped = value,
      ),
    );

    final pill = tester.widget<Text>(find.text('高等数学'));
    expect(pill.style!.fontSize, 12.5);
    expect(pill.style!.fontWeight, FontWeight.w600);

    final container = tester.widget<Material>(
      find
          .ancestor(of: find.text('高等数学'), matching: find.byType(Material))
          .first,
    );
    expect(container.borderRadius, BorderRadius.circular(999));

    await tester.tap(find.text('大学物理'));
    expect(tapped, '大学物理');
  });

  testWidgets('没有点击回调时不排示例词', (tester) async {
    await _pump(
      tester,
      const AppEmptyState(
        title: '查询某课程的上课地点',
        variant: AppEmptyStateVariant.plain,
        suggestions: ['高等数学'],
      ),
    );

    expect(find.text('高等数学'), findsNothing);
  });

  testWidgets('示例词排在说明之后、动作之前', (tester) async {
    await _pump(
      tester,
      AppEmptyState(
        icon: Icons.place_outlined,
        title: '查询某课程的上课地点',
        message: '输入课程名关键词',
        variant: AppEmptyStateVariant.plain,
        suggestions: const ['高等数学'],
        onSuggestionTap: (_) {},
        actions: <Widget>[
          TextButton(onPressed: () {}, child: const Text('清除筛选')),
        ],
      ),
    );

    final title = tester.getRect(find.text('查询某课程的上课地点'));
    final message = tester.getRect(find.text('输入课程名关键词'));
    final pill = tester.getRect(find.text('高等数学'));
    final action = tester.getRect(find.widgetWithText(TextButton, '清除筛选'));
    expect(message.top, greaterThan(title.bottom));
    expect(pill.top, greaterThan(message.bottom));
    expect(action.top, greaterThan(pill.bottom));
    // 整列居中：胶囊的中心落在内容的中线上
    expect(pill.center.dx, closeTo(message.center.dx, 0.5));
  });
}
