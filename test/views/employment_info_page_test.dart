import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/employment_info.dart';
import 'package:njust_schedule/repositories/employment_repository.dart';
import 'package:njust_schedule/views/employment_info_page.dart';
import 'package:njust_schedule/widgets/app_refresh_view.dart';

class _FakeEmploymentRepository extends EmploymentRepository {
  EmploymentColumn? lastColumn;
  int loadPageCalls = 0;

  @override
  Future<EmploymentPage> loadPage(
    EmploymentColumn column, {
    required int page,
    String keyword = '',
  }) async {
    loadPageCalls++;
    lastColumn = column;
    final record = switch (column) {
      EmploymentColumn.fairs => const EmploymentItem(
        column: EmploymentColumn.fairs,
        id: 'fair-1',
        title: '秋季校园招聘会',
        subtitle: '南京某公司',
        dateLabel: '2026-12-20 09:00',
        location: '体育馆',
      ),
      EmploymentColumn.lectures => const EmploymentItem(
        column: EmploymentColumn.lectures,
        id: 'lecture-1',
        title: '技术分享宣讲会',
        dateLabel: '2026-12-21 14:00',
        location: '报告厅',
      ),
      _ => const EmploymentItem(
        column: EmploymentColumn.jobs,
        id: 'job-1',
        title: '后端开发工程师',
        subtitle: '南京某科技公司',
        dateLabel: '2026-12-20',
        location: '南京校区',
      ),
    };
    return EmploymentPage(records: [record], page: 1, totalPages: 1, total: 1);
  }

  @override
  Future<EmploymentDetail> loadDetail(
    EmploymentColumn column,
    String id,
  ) async {
    return EmploymentDetail(
      title: switch (column) {
        EmploymentColumn.fairs => '秋季校园招聘会',
        EmploymentColumn.lectures => '技术分享宣讲会',
        _ => '后端开发工程师',
      },
      dateLabel: '2026-12-20 09:00',
      organization: '南京某公司',
      venue: '体育馆',
      contact: '张老师',
      sections: const [EmploymentSection(title: '岗位职责', body: '负责服务端开发与维护。')],
    );
  }

  @override
  void clearCache() {}
}

void main() {
  testWidgets('就业信息列表与栏目切换使用统一的卡片和筛选样式', (tester) async {
    final repository = _FakeEmploymentRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple),
        ),
        home: EmploymentInfoPage(repository: repository),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('就业信息'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('后端开发工程师'), findsOneWidget);
    expect(find.text('南京某科技公司'), findsOneWidget);
    expect(find.text('共 1 条'), findsOneWidget);
    // 没有配图时不再放栏目图标占位。
    expect(find.byIcon(Icons.work_outline_rounded), findsNothing);

    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '后端');
    await tester.tap(find.widgetWithText(FilledButton, '搜索'));
    await tester.pumpAndSettle();
    // 提交后搜索框自动收起，给列表让出高度。
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, '招聘会'));
    await tester.pumpAndSettle();
    expect(repository.lastColumn, EmploymentColumn.fairs);
    expect(find.text('秋季校园招聘会'), findsOneWidget);
    expect(find.text('体育馆'), findsOneWidget);
    expect(find.byIcon(Icons.groups_rounded), findsNothing);

    await tester.tap(find.text('秋季校园招聘会'));
    await tester.pumpAndSettle();
    expect(find.text('岗位职责'), findsOneWidget);
    expect(find.text('负责服务端开发与维护。'), findsOneWidget);
    expect(find.text('附件'), findsNothing);
    // 查看原文移到标题栏的图标，不再占右下角整枚 FAB。
    expect(find.byTooltip('查看原文'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('移动端隐藏重复刷新按钮，下拉复用列表刷新', (tester) async {
    final previous = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final repository = _FakeEmploymentRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple),
          ),
          home: EmploymentInfoPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('刷新'), findsNothing);
      final refresh = tester.widget<AppRefreshView>(
        find.byType(AppRefreshView),
      );
      final before = repository.loadPageCalls;
      await refresh.onRefresh();
      await tester.pumpAndSettle();
      expect(repository.loadPageCalls, before + 1);
      expect(find.text('后端开发工程师'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = previous;
    }
  });

  testWidgets('窄屏 320 + 200% 字号下就业信息列表不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple),
        ),
        home: EmploymentInfoPage(repository: _FakeEmploymentRepository()),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('后端开发工程师'), findsOneWidget);
  });
}
