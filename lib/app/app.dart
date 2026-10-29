import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_miuix/miuix.dart';

import 'app_theme.dart';
import 'app_typography.dart';
import '../widgets/app_messages.dart';
import '../views/root_page.dart';
import 'app_scope.dart';
import 'page_view_observer.dart';
// 遥测：原生端 Clarity、Web 端百度统计，都在条件导入后面（见各自的文件）。
import 'telemetry_gate.dart' if (dart.library.io) 'telemetry_gate_io.dart';

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.dependencies});
  final AppDependencies? dependencies;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final AppDependencies dependencies =
      widget.dependencies ?? AppDependencies();

  /// 把路由变化报成网页端 PV（原生端是空实现，挂在哪个平台都没有副作用）。
  final PageViewObserver _pageViewObserver = PageViewObserver();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.dependencies == null) dependencies.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializeApp());
  }

  Future<void> _initializeApp() async {
    await dependencies.syncBackgroundSchedule();
  }

  /// 回到前台时按 TTL 决定是否静默刷新数据（课程/成绩更新）。
  ///
  /// 是否真正刷新由 [SessionActions.refreshIfStale] 判断：未保存账号密码或
  /// 距上次同步未超过 TTL 都会跳过；会话失效由请求层静默重登兜底。
  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // 回到前台时顺带对齐一次后台任务的注册状态：设置可能是在别处改的
    // （例如系统把 App 杀掉又恢复），这里补一次，重复注册是幂等的。
    // 仍要先等本地恢复完成，避免启动早期的 resumed 用空状态覆盖真实配置。
    unawaited(_syncBackgroundAfterStartup());
    // 后台同步可能已经把最新的考试 / 成绩写进本地存档：先读回内存再联网，
    // 这样即便这次联网被 TTL 跳过，用户看到的也不是旧数据。
    unawaited(dependencies.restoreRemoteCachesIfUpdatedByBackground());
    unawaited(dependencies.session.refreshIfStale());
    // 更新与公告也顺带看一眼：拉不到、没有新内容都只是「什么都不做」，
    // 真的有待展示的内容时由 RootPage 负责弹窗。
    unawaited(dependencies.notices.refreshIfStale());
    // 回到前台时额外校验「还有没有可用更新」：这一步不受上面 30 分钟 TTL
    // 影响，用户装完新版本回到应用后，「发现新版本」胶囊会立刻消失。
    unawaited(dependencies.notices.refreshAvailableUpdate());
  }

  Future<void> _syncBackgroundAfterStartup() async {
    await dependencies.syncBackgroundSchedule();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      dependencies: dependencies,
      child: ListenableBuilder(
        // 除了全局状态，还要监听设置：数据收集授权变化时要重建 TelemetryGate，
        // 决定这一刻是否启用遥测（原生端包 Clarity、Web 端注入统计脚本）。
        listenable: dependencies.settings,
        builder: (context, child) {
          final brightness = switch (dependencies.settings.themeMode) {
            'dark' => Brightness.dark,
            'light' => Brightness.light,
            _ => WidgetsBinding.instance.platformDispatcher.platformBrightness,
          };
          final theme = AppTheme.miuix(brightness);
          final fontFamily = defaultTargetPlatform == TargetPlatform.iOS
              ? 'CupertinoSystemText'
              : null;
          return WidgetsApp(
            debugShowCheckedModeBanner: false,
            title: '梨课程',
            color: theme.colors.primary,
            textStyle: AppTypography.callout.copyWith(
              fontFamily: fontFamily,
              color: theme.colors.onSurface,
              decoration: TextDecoration.none,
            ),
            pageRouteBuilder: <T>(settings, builder) =>
                CupertinoPageRoute<T>(settings: settings, builder: builder),
            // 路由变化 → 网页端 PV（见 page_view_observer.dart）。原生端是空实现。
            navigatorObservers: [_pageViewObserver],
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
            builder: (context, child) => MiuixTheme(
              data: theme.copyWith(
                fontWeightAdjustment: MediaQuery.boldTextOf(context) ? 100 : 0,
              ),
              child: CupertinoTheme(
                data: CupertinoThemeData(
                  brightness: brightness,
                  primaryColor: theme.colors.primary,
                  scaffoldBackgroundColor: theme.colors.surface,
                  textTheme: CupertinoTextThemeData(
                    textStyle: AppTypography.body.copyWith(
                      fontFamily: fontFamily,
                      color: theme.colors.onSurface,
                    ),
                  ),
                ),
                child: AppMessages(
                  floating: dependencies.settings.floatingSnackBar,
                  child: TelemetryGate(
                    enabled: dependencies.settings.dataCollectionEnabled,
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            home: const _SystemUiOverlay(child: RootPage()),
          );
        },
      ),
    );
  }
}

/// 状态栏图标亮度跟随 Miuix 主题。
class _SystemUiOverlay extends StatelessWidget {
  const _SystemUiOverlay({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // 浅色主题下用深色图标（时间、电量等），深色主题下用浅色图标。
    final overlayStyle = MiuixTheme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: const Color(0x00000000),
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: const Color(0x00000000),
          );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: child,
    );
  }
}
