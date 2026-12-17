import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/webview_browser_shell.dart';

void main() {
  Future<ValueNotifier<int>> pumpShell(
    WidgetTester tester, {
    String host = 'calc-cnx.njust.store',
    bool trusted = true,
    bool fullscreen = false,
    VoidCallback? onReload,
    VoidCallback? onOpenInBrowser,
    VoidCallback? onShare,
    VoidCallback? onToggleFullscreen,
    VoidCallback? onBack,
  }) async {
    final progress = ValueNotifier<int>(50);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: WebViewBrowserShell(
          title: '计算器',
          host: host,
          trusted: trusted,
          progress: progress,
          fullscreen: fullscreen,
          onReload: onReload ?? () {},
          onOpenInBrowser: onOpenInBrowser ?? () {},
          onShare: onShare ?? () {},
          onToggleFullscreen: onToggleFullscreen ?? () {},
          onBack: onBack ?? () {},
          child: const Text('网页内容'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return progress;
  }

  testWidgets('可信主机：顶部显示标题与 host 小字，不显示警告条幅', (tester) async {
    await pumpShell(tester);

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('计算器'), findsOneWidget);
    expect(find.text('calc-cnx.njust.store'), findsOneWidget);
    expect(find.textContaining('可信网站'), findsNothing);
    expect(find.byTooltip('更多'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert_rounded), findsOneWidget);
    expect(find.byIcon(Icons.refresh_rounded), findsNothing);
    expect(find.text('网页内容'), findsOneWidget);

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('在浏览器中打开'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('全屏'), findsOneWidget);
  });

  testWidgets('不可信主机：显示警告条幅并写明内容来自哪个 host', (tester) async {
    await pumpShell(tester, host: 'example.com', trusted: false);

    expect(find.text('example.com'), findsOneWidget);
    expect(find.textContaining('内容来自 example.com'), findsOneWidget);
    expect(find.textContaining('不是梨课程或南京理工大学管理的可信网站'), findsOneWidget);
    // 标题与顶部 host 小字仍然保留。
    expect(find.text('计算器'), findsOneWidget);
  });

  testWidgets('更多菜单中的操作与返回按钮触发对应回调', (tester) async {
    var reloaded = 0;
    var opened = 0;
    var shared = 0;
    var fullscreen = 0;
    var backed = 0;
    await pumpShell(
      tester,
      onReload: () => reloaded++,
      onOpenInBrowser: () => opened++,
      onShare: () => shared++,
      onToggleFullscreen: () => fullscreen++,
      onBack: () => backed++,
    );

    Future<void> selectMenu(String label) async {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(find.byTooltip('更多'), findsOneWidget);
    expect(find.byTooltip('返回'), findsOneWidget);
    await selectMenu('刷新');
    await selectMenu('在浏览器中打开');
    await selectMenu('分享');
    await selectMenu('全屏');
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();

    expect(reloaded, 1);
    expect(opened, 1);
    expect(shared, 1);
    expect(fullscreen, 1);
    expect(backed, 1);
  });

  testWidgets('全屏时隐藏标题栏，只保留退出全屏按钮', (tester) async {
    var toggled = 0;
    await pumpShell(
      tester,
      fullscreen: true,
      onToggleFullscreen: () => toggled++,
    );

    expect(find.byType(AppBar), findsNothing);
    expect(find.text('计算器'), findsNothing);
    expect(find.text('网页内容'), findsOneWidget);
    expect(find.byTooltip('退出全屏'), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
    await tester.pump();
    expect(toggled, 1);
  });

  testWidgets('全屏时不可信主机警告仍然显示', (tester) async {
    await pumpShell(
      tester,
      host: 'unknown.example',
      trusted: false,
      fullscreen: true,
    );

    expect(find.textContaining('内容来自 unknown.example'), findsOneWidget);
    expect(find.byTooltip('退出全屏'), findsOneWidget);
  });
}
