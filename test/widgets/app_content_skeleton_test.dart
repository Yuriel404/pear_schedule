import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_content_skeleton.dart';

void main() {
  testWidgets('列表骨架铺出同构列表卡，不使用文章骨架形状', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppContentListSkeleton(itemCount: 3)),
      ),
    );
    await tester.pump();

    for (var index = 0; index < 3; index++) {
      expect(
        find.byKey(ValueKey('content_list_skeleton_card_$index')),
        findsOneWidget,
      );
    }
    expect(
      find.byKey(const ValueKey('content_list_skeleton_card_3')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('app_article_skeleton_body')),
      findsNothing,
    );
    expect(find.bySemanticsLabel('正在加载'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    handle.dispose();
  });

  testWidgets('文章骨架由标题、元信息、正文卡和附件行组成', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppArticleSkeleton())),
    );
    await tester.pump();

    expect(find.byType(AppArticleSkeleton), findsOneWidget);
    expect(
      find.byKey(const ValueKey('app_article_skeleton_body')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('app_article_skeleton_attachments')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('content_list_skeleton_card_0')),
      findsNothing,
    );
    expect(find.bySemanticsLabel('正在加载'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    handle.dispose();
  });
}
