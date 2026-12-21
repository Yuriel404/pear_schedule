import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/about_page.dart';
import 'package:njust_schedule/views/changelog_page.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _FakeUrlLauncher extends UrlLauncherPlatform {
  String? launchedUrl;
  String? windowName;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launchedUrl = url;
    windowName = options.webOnlyWindowName;
    return true;
  }
}

/// 与 `test/views/agenda_page_test.dart` 同款的内存存档。
class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

void main() {
  Future<AppDependencies> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(storage: _MemoryStorage());
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: AboutPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    return dependencies;
  }

  testWidgets('整页展示应用信息、入口与声明', (tester) async {
    await pumpPage(tester);

    expect(find.widgetWithText(AppBar, '关于'), findsOneWidget);
    expect(find.text('梨课程'), findsOneWidget);
    expect(find.text('非官方 · 南理工课程表工具'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('更新日志'), findsOneWidget);
    expect(find.text('开源许可'), findsOneWidget);
    expect(find.text('反馈群'), findsOneWidget);
    expect(find.text('官方网站'), findsOneWidget);
    expect(find.text('可信资源'), findsOneWidget);
    expect(find.text('诊断日志'), findsOneWidget);
    expect(find.text('网络诊断'), findsOneWidget);
    expect(find.text('凭据管理器'), findsOneWidget);
    expect(find.text('支持开发'), findsOneWidget);
    expect(find.text('感谢名单'), findsOneWidget);
    expect(find.text('感谢所有帮助过梨课程的朋友'), findsOneWidget);

    // 页脚在首屏之下，滚到底部再断言。
    await tester.scrollUntilVisible(find.textContaining('非官方课程表工具'), 200);
    expect(find.textContaining('非官方课程表工具'), findsOneWidget);
  });

  testWidgets('页面本身不再平铺更新日志正文、感谢名单与赞助码', (tester) async {
    await pumpPage(tester);

    // 更新日志、感谢名单、支持开发都已挪到各自独立页：这一页只留入口。
    expect(find.text('软件日志'), findsNothing);
    expect(find.textContaining('## 新增功能'), findsNothing);
    expect(find.text('排名不分先后'), findsNothing);
    expect(find.text('404 Not Found'), findsNothing);
    expect(find.textContaining('扫码请作者'), findsNothing);
  });

  testWidgets('点「反馈群」直接打开反馈页，Web 端用新标签页', (tester) async {
    final previous = UrlLauncherPlatform.instance;
    final launcher = _FakeUrlLauncher();
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = previous);

    await pumpPage(tester);
    await tester.tap(find.text('反馈群'));
    await tester.pump();

    expect(find.byType(AboutPage), findsOneWidget);
    expect(find.text('加入反馈群'), findsNothing);
    expect(launcher.launchedUrl, 'https://m.njust.store/contact');
    expect(launcher.windowName, '_blank');
  });

  testWidgets('点「更新日志」进入第二屏，默认折叠', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();

    expect(find.byType(ChangelogPage), findsOneWidget);
    expect(find.widgetWithText(AppBar, '更新日志'), findsOneWidget);
    // 进入后默认折叠：页面上的"全部展开"还没变成"全部收起"。
    expect(find.text('全部展开'), findsOneWidget);
  });

  testWidgets('点「更新日志」后返回，仍然回到关于页', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.text('更新日志'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AboutPage), findsOneWidget);
    expect(find.text('梨课程'), findsOneWidget);
  });
}
