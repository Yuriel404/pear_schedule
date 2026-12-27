import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/remote_notice.dart';
import 'package:njust_schedule/widgets/markdown_lite.dart';
import 'package:njust_schedule/widgets/notice_dialog.dart';
import 'package:njust_schedule/widgets/update_dialog.dart';

void main() {
  testWidgets('公告正文按 Markdown 渲染，正文链接可点击', (tester) async {
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showNoticeDialog(
                context,
                const [
                  RemoteNotice(
                    id: 'n1',
                    title: '标题',
                    body: '## 小节\n\n- **一**\n- [二](https://example.com/a)',
                  ),
                ],
                onOpenLink: (url) async {
                  opened = url;
                  return true;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownLite), findsOneWidget);
    expect(find.text('标题'), findsOneWidget);
    expect(find.byType(RichText), findsWidgets);

    final link = tester.widget<Text>(
      find.byWidgetPredicate(
        (w) => w is Text && w.textSpan?.toPlainText().contains('二') == true,
      ),
    );
    final root = link.textSpan! as TextSpan;
    final linkSpan = root.children!
        .cast<TextSpan>()
        .firstWhere((span) => span.text == '二');
    expect(linkSpan.recognizer, isNotNull);
    (linkSpan.recognizer! as dynamic).onTap();
    expect(opened, 'https://example.com/a');
  });

  testWidgets('更新说明按 Markdown 渲染', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showUpdateDialog(
                context,
                update: const RemoteUpdate(
                  version: '1.2.3',
                  notes: '# 更新\n\n- **新增**：内容',
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownLite), findsOneWidget);
    expect(find.text('发现新版本 1.2.3'), findsOneWidget);
  });
}
