import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/release_notes.dart';
import 'package:njust_schedule/models/release_entry.dart';
import 'package:njust_schedule/views/changelog_page.dart';
import 'package:njust_schedule/widgets/markdown_lite.dart';

void main() {
  final entries = ReleaseEntry.parseAll(releaseNotesMarkdown);
  final latest = entries.first;

  Future<void> pumpPage(WidgetTester tester, {String? currentVersion}) async {
    await tester.pumpWidget(
      MaterialApp(home: ChangelogPage(currentVersion: currentVersion)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('默认全部折叠：只露版本号、日期与引言，不渲染正文', (tester) async {
    await pumpPage(tester, currentVersion: 'v1.2.2-10126');

    expect(find.byType(MarkdownLite), findsNothing);
    expect(find.text(latest.version), findsOneWidget);
    // 折叠态下引言仍然可见，展开才有正文。
    if (latest.summary != null) {
      expect(find.text(latest.summary!), findsOneWidget);
    }
    expect(find.text('共 ${entries.length} 个版本 · 默认折叠，点按展开'), findsOneWidget);
  });

  testWidgets('本机版本命中的那一条标出「当前版本」', (tester) async {
    await pumpPage(tester, currentVersion: 'v1.2.2-10126');
    expect(find.text('当前版本'), findsOneWidget);
  });

  testWidgets('不给本机版本时不标任何一条', (tester) async {
    await pumpPage(tester);
    expect(find.text('当前版本'), findsNothing);
  });

  testWidgets('点某一条只展开这一条', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.text(latest.version));
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownLite), findsOneWidget);
    // 只展开一条时不该显示"全部收起"。
    expect(find.text('全部收起'), findsNothing);
    expect(find.text('全部展开'), findsOneWidget);
  });

  testWidgets('全部展开 / 全部收起', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.text('全部展开'));
    await tester.pumpAndSettle();
    expect(find.text('全部收起'), findsOneWidget);
    expect(find.byType(MarkdownLite), findsWidgets);

    await tester.tap(find.text('全部收起'));
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownLite), findsNothing);
    expect(find.text('全部展开'), findsOneWidget);
  });
}
