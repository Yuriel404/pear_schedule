import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/employment_info.dart';
import 'package:njust_schedule/repositories/employment_repository.dart';
import 'package:njust_schedule/views/employment_info_page.dart';
import 'package:njust_schedule/widgets/app_column_pager.dart';
import 'package:njust_schedule/widgets/app_content_skeleton.dart';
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

class _PendingDetailRepository extends _FakeEmploymentRepository {
  final Completer<EmploymentDetail> _pending = Completer<EmploymentDetail>();

  @override
  Future<EmploymentDetail> loadDetail(EmploymentColumn column, String id) {
    return _pending.future;
  }
}

class _PendingEmploymentRepository extends EmploymentRepository {
  final Completer<EmploymentPage> _pending = Completer<EmploymentPage>();

  @override
  Future<EmploymentPage> loadPage(
    EmploymentColumn column, {
    required int page,
    String keyword = '',
  }) {
    return _pending.future;
  }
}

Offset _textOffsetToPosition(RenderParagraph paragraph, int offset) {
  final localOffset =
      paragraph.getOffsetForCaret(TextPosition(offset: offset), Rect.zero) +
      Offset(0, paragraph.preferredLineHeight);
  return paragraph.localToGlobal(localOffset) + const Offset(0, -2);
}

void main() {
  testWidgets('左右滑动切换栏目并同步统一栏目标签', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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

    expect(find.byType(AppColumnTabs), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('column-tab-jobs')))
          .selected,
      isTrue,
    );
    expect(find.text('后端开发工程师'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('app_column_pager')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('column-tab-fairs')))
          .selected,
      isTrue,
    );
    expect(find.text('秋季校园招聘会'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('app_column_pager')),
      const Offset(600, 0),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('column-tab-jobs')))
          .selected,
      isTrue,
    );
    expect(find.text('后端开发工程师'), findsOneWidget);
  });

  testWidgets('就业信息列表加载使用列表骨架而不是文章骨架', (tester) async {
    final repository = _PendingEmploymentRepository();
    await tester.pumpWidget(
      MaterialApp(home: EmploymentInfoPage(repository: repository)),
    );
    await tester.pump();
    expect(find.byType(AppContentListSkeleton), findsOneWidget);
    expect(find.byType(AppArticleSkeleton), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('就业信息详情加载使用文章骨架而不是列表骨架', (tester) async {
    final repository = _PendingDetailRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: EmploymentDetailPage(
          repository: repository,
          column: EmploymentColumn.jobs,
          id: 'job-1',
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(AppArticleSkeleton), findsOneWidget);
    expect(find.byType(AppContentListSkeleton), findsNothing);
    expect(
      find.byKey(const ValueKey('app_article_skeleton_body')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    '就业信息详情标题与正文共用选区并支持长按选中',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: EmploymentDetailPage(
            repository: _FakeEmploymentRepository(),
            column: EmploymentColumn.jobs,
            id: 'job-1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bodyFinder = find.textContaining('负责服务端开发与维护。', findRichText: true);
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);
      expect(
        find.ancestor(
          of: find.text('后端开发工程师'),
          matching: find.byType(SelectionArea),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: bodyFinder, matching: find.byType(SelectionArea)),
        findsOneWidget,
      );

      final body = tester.renderObject<RenderParagraph>(bodyFinder);
      await tester.longPressAt(_textOffsetToPosition(body, 2));
      await tester.pumpAndSettle();

      expect(body.selections, isNotEmpty);
    },
    variant: const TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.android,
    }),
  );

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
