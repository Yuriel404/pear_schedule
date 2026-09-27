import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_colors.dart';
import '../views/root_page.dart';
import 'app_scope.dart';

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.dependencies});
  final AppDependencies? dependencies;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final AppDependencies dependencies =
      widget.dependencies ?? AppDependencies();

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
    dependencies.root.initialize();
  }

  /// 回到前台时按 TTL 决定是否静默刷新数据（课程/成绩更新）。
  ///
  /// 是否真正刷新由 [SessionActions.refreshIfStale] 判断：未保存账号密码或
  /// 距上次同步未超过 TTL 都会跳过；会话失效由请求层静默重登兜底。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(dependencies.session.refreshIfStale());
    // 更新与公告也顺带看一眼：拉不到、没有新内容都只是「什么都不做」，
    // 真的有待展示的内容时由 RootPage 负责弹窗。
    unawaited(dependencies.notices.refreshIfStale());
    // 回到前台时额外校验「还有没有可用更新」：这一步不受上面 30 分钟 TTL
    // 影响，用户装完新版本回到应用后，「发现新版本」胶囊会立刻消失。
    unawaited(dependencies.notices.refreshAvailableUpdate());
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      dependencies: dependencies,
      child: ListenableBuilder(
        listenable: dependencies.root,
        builder: (context, child) {
          // 状态栏样式跟随主题：浅色主题下用深色图标（时间、电量等），
          // 深色主题下用浅色图标。此前未显式设置，透明 AppBar 会被
          // Flutter 按背景亮度推断成浅色图标，浅色主题下看不清。
          final darkTheme = dependencies.root.isDarkTheme;
          final overlayStyle = darkTheme
              ? SystemUiOverlayStyle.light.copyWith(
                  statusBarColor: Colors.transparent,
                )
              : SystemUiOverlayStyle.dark.copyWith(
                  statusBarColor: Colors.transparent,
                );
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              title: '梨课程',
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
              themeMode: darkTheme ? ThemeMode.dark : ThemeMode.light,
              theme: ThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: AppColors.primary,
                  brightness: Brightness.light,
                ),
                scaffoldBackgroundColor: const Color(0xFFF8F4FF),
                appBarTheme: const AppBarTheme(
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  systemOverlayStyle: SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness: Brightness.dark,
                    statusBarBrightness: Brightness.light,
                  ),
                ),
                useMaterial3: true,
              ),
              darkTheme: ThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: AppColors.primary,
                  brightness: Brightness.dark,
                ),
                scaffoldBackgroundColor: const Color(0xFF2A263D),
                appBarTheme: const AppBarTheme(
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  systemOverlayStyle: SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness: Brightness.light,
                    statusBarBrightness: Brightness.dark,
                  ),
                ),
                useMaterial3: true,
              ),
              home: const RootPage(),
            ),
          );
        },
      ),
    );
  }
}
