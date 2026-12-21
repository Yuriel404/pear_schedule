import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_colors.dart';
import 'app_dimens.dart';
import 'app_typography.dart';
import 'motion_spec.dart';
import '../services/account_center_feature.dart';
import '../services/account_oauth_link_service.dart';
import '../services/course_category_catalog.dart';
import '../services/oauth_callback_params.dart';
import '../services/opened_backup_service.dart';
import '../views/backup_page.dart';
import '../views/root_page.dart';
import '../widgets/student_verification_guide.dart';
import 'app_scope.dart';
import 'route_observer.dart';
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
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final OpenedBackupService _openedBackups = OpenedBackupService();
  StreamSubscription<OpenedBackupFile>? _openedBackupSubscription;

  /// 把路由变化报成网页端 PV（原生端是空实现，挂在哪个平台都没有副作用）。
  final PageViewObserver _pageViewObserver = PageViewObserver();

  /// 原生端账号中心授权回调。Web 端由地址栏捕获，不经过这个通道。
  late final AccountOAuthLinkService _accountOAuth = AccountOAuthLinkService();
  StreamSubscription<Uri>? _accountOAuthSubscription;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    dependencies.accountCenter.removeListener(_onAccountCenterChanged);
    unawaited(_accountOAuthSubscription?.cancel());
    _accountOAuth.dispose();
    unawaited(_openedBackupSubscription?.cancel());
    _openedBackups.dispose();
    if (widget.dependencies == null) dependencies.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_listenForOpenedBackups());
    unawaited(_initializeApp());
    if (kAccountCenterEnabled) {
      // 授权回调可能在界面起来之前就完成（Web 端是整页重载），所以先补一次检查，
      // 之后靠监听接住其余情况。
      dependencies.accountCenter.addListener(_onAccountCenterChanged);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _onAccountCenterChanged(),
      );
      if (!kIsWeb) {
        _accountOAuthSubscription = _accountOAuth.links.listen(
          _completeNativeAccountOAuth,
        );
        unawaited(_listenForAccountOAuth());
      }
    }
  }

  /// 取走原生层在 App 冷启动前暂存的账号中心回调，并开始接收后续通知。
  Future<void> _listenForAccountOAuth() async {
    await _accountOAuth.start();
    await _accountOAuth.consumeInitial();
  }

  Future<void> _completeNativeAccountOAuth(Uri uri) async {
    final callback = parseOAuthCallback(uri.queryParameters);
    if (callback == null) return;
    if (callback.error.isNotEmpty) {
      dependencies.accountCenter.recordAuthorizationError(callback.error);
      return;
    }
    if (callback.code.isEmpty) {
      dependencies.accountCenter.recordAuthorizationError('invalid_callback');
      return;
    }
    await dependencies.accountCenter.completeUserCenterLogin(
      code: callback.code,
      state: callback.state,
    );
  }

  bool _verificationGuideShowing = false;

  /// 授权回来的账号没有学籍时，引导去补一次认证。
  ///
  /// 标记由控制器一次性发出，取走即清，因此这里只可能弹一次，不会在每次
  /// 通知时重复打断用户。
  void _onAccountCenterChanged() {
    if (!kAccountCenterEnabled) return;
    if (_verificationGuideShowing || !mounted) return;
    if (!dependencies.accountCenter.takeStudentVerificationGuide()) return;
    _verificationGuideShowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final context = _navigatorKey.currentContext;
        if (context != null && context.mounted) {
          await StudentVerificationGuide.show(
            context,
            controller: dependencies.accountCenter,
          );
        }
      } finally {
        _verificationGuideShowing = false;
      }
    });
  }

  Future<void> _listenForOpenedBackups() async {
    await _openedBackups.start();
    _openedBackupSubscription = _openedBackups.files.listen(_openBackupFile);
    await _openedBackups.consumeInitial();
  }

  void _openBackupFile(OpenedBackupFile file) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _navigatorKey.currentState;
      if (navigator == null) return;
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                BackupPage(initialBytes: file.bytes, initialName: file.name),
            settings: const RouteSettings(name: '/settings/backup/opened'),
          ),
        ),
      );
    });
  }

  Future<void> _initializeApp() async {
    // 课程类别映射库体积很小，首帧后再读；就绪后体育课地点提示会自动刷新。
    unawaited(CourseCategoryCatalog.load());
    await dependencies.syncBackgroundSchedule();
    await dependencies.todayWidget.sync();
    await dependencies.courseNotification.sync();
    // 周次变化提醒：算一次「下周 vs 基准周」，决定要不要显示卡片 / 发通知。
    await dependencies.weekChangeReminder.refresh();
  }

  /// 回到前台时按 TTL 决定是否静默刷新数据（课程/成绩更新）。
  ///
  /// 是否真正刷新由 [SessionActions.refreshIfStale] 判断：未保存账号密码或
  /// 距上次同步未超过 TTL 都会跳过；会话失效由请求层静默重登兜底。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // 回到前台时顺带对齐一次后台任务的注册状态：设置可能是在别处改的
    // （例如系统把 App 杀掉又恢复），这里补一次，重复注册是幂等的。
    // 仍要先等本地恢复完成，避免启动早期的 resumed 用空状态覆盖真实配置。
    unawaited(_syncBackgroundAfterStartup());
    // 未同意《使用协议与隐私政策》之前不联网：更新、公告与会话续期都属于
    // 联网行为，用户还没做出选择时不该发出去。本地任务的同步不受影响。
    if (dependencies.root.hasAcceptedUserAgreement) {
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
      // 补认证在外部页面完成，回到应用时刷新一次用户中心声明；已绑定账号
      // 不会因为旧令牌仍是未核验状态而一直停留在引导弹窗。
      if (kAccountCenterEnabled) {
        unawaited(
          dependencies.accountCenter.refreshPendingStudentVerification(),
        );
      }
    }
    unawaited(dependencies.courseNotification.sync());
    // 跨过零点后「下一周」会变，回前台必须重算一次。
    unawaited(dependencies.weekChangeReminder.refresh());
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
        listenable: Listenable.merge([
          dependencies.root,
          dependencies.settings,
        ]),
        builder: (context, child) {
          // 主题模式由「设置 → 主题」控制（root 监听 settings，切换后从
          // 这里重建 MaterialApp，全局即时生效）。`system` 交给
          // MaterialApp 的 themeMode 原生处理：系统切换深浅色时全局跟随。
          final materialThemeMode = switch (dependencies.settings.themeMode) {
            'dark' => ThemeMode.dark,
            'system' => ThemeMode.system,
            _ => ThemeMode.light,
          };
          // 提示条弹出形态：floating = Toast，悬浮于内容上方；
          // fixed = SnackBar，贴底并撑满宽度。
          final snackBarTheme = SnackBarThemeData(
            behavior: dependencies.settings.floatingSnackBar
                ? SnackBarBehavior.floating
                : SnackBarBehavior.fixed,
          );
          final seed = dependencies.settings.themeSeedColor;
          final lightColors = ColorScheme.fromSeed(
            seedColor: seed == null ? AppColors.primary : Color(seed),
            brightness: Brightness.light,
          );
          final darkColors = ColorScheme.fromSeed(
            seedColor: seed == null ? AppColors.primary : Color(seed),
            brightness: Brightness.dark,
          );
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            title: '梨课程',
            navigatorKey: _navigatorKey,
            // 路由变化 → 网页端 PV（见 page_view_observer.dart）。原生端是空实现。
            navigatorObservers: [_pageViewObserver, appRouteObserver],
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
            themeMode: materialThemeMode,
            // 主题色/深浅色切换走统一渐变，不再瞬间跳变。
            themeAnimationDuration: MotionSpec.medium,
            themeAnimationCurve: MotionSpec.standard,
            // 全局页面转场配置在 ThemeData 里（MaterialApp 不接受该参数）。
            theme: ThemeData(
              colorScheme: lightColors,
              textTheme: _fieldTextTheme(lightColors),
              pageTransitionsTheme: MotionSpec.pageTransitionsTheme,
              scaffoldBackgroundColor: seed == null
                  // 默认紫沿用 1.1.8 的页面底色；M3 从同一颗种子生成的
                  // surface 偏粉紫，和原来手写的底色不是一回事。
                  ? const Color(0xFFF8F4FF)
                  : lightColors.surface,
              snackBarTheme: snackBarTheme,
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              inputDecorationTheme: _inputDecorationTheme(
                lightColors,
                customSeed: seed != null,
              ),
              appBarTheme: AppBarTheme(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                // 二级页标题统一 22/w700：此前有的页面用 M3 默认 titleLarge
                // （22/w400），有的自己加粗，层级不一致。
                titleTextStyle: AppType.pageTitle.copyWith(
                  color: lightColors.onSurface,
                ),
                systemOverlayStyle: const SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: Brightness.dark,
                  statusBarBrightness: Brightness.light,
                ),
              ),
              useMaterial3: true,
            ),
            darkTheme: ThemeData(
              colorScheme: darkColors,
              textTheme: _fieldTextTheme(darkColors),
              pageTransitionsTheme: MotionSpec.pageTransitionsTheme,
              scaffoldBackgroundColor: seed == null
                  ? const Color(0xFF2A263D)
                  : darkColors.surface,
              snackBarTheme: snackBarTheme,
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              inputDecorationTheme: _inputDecorationTheme(
                darkColors,
                customSeed: seed != null,
              ),
              appBarTheme: AppBarTheme(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                titleTextStyle: AppType.pageTitle.copyWith(
                  color: darkColors.onSurface,
                ),
                systemOverlayStyle: const SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: Brightness.light,
                  statusBarBrightness: Brightness.dark,
                ),
              ),
              useMaterial3: true,
            ),
            // 数据收集授权（默认关闭）：未授权时什么遥测都不启用（原生端不包
            // Clarity、Web 端不注入统计脚本）——连初始化都不会发生，也就没有
            // 采集与上报；用户随时开关都即时生效。放在 builder 里而不是整棵
            // MaterialApp 之外，是为了让会话类统计覆盖所有路由与弹窗，同时
            // 不影响本地化、主题这些 Ability 的初始化顺序。
            builder: (context, child) => TelemetryGate(
              enabled: dependencies.settings.dataCollectionEnabled,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const _SystemUiOverlay(child: RootPage()),
          );
        },
      ),
    );
  }
}

/// 输入框与下拉框共用的正文字号。
///
/// `TextField` / `DropdownButton` 默认取 `bodyLarge`（M3 是 16），而项目统一口径
/// 是 14；在主题里改这一处，页面就不用再给每个输入框手写 `style`。
TextTheme _fieldTextTheme(ColorScheme scheme) {
  final base = Typography.material2021(
    platform: defaultTargetPlatform,
  ).black.apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  return base.copyWith(
    bodyLarge: TextStyle(fontSize: 14, color: scheme.onSurface),
  );
}

/// 输入框的全局默认外观。
///
/// 取值与 `widgets/app_field.dart` 同一套口径：圆角 [AppRadius.field]、填充
/// `cardSoft`、`divider` 常驻边线、聚焦 `accentDeep` 1.2。
///
/// 这里必须显式给出 `enabledBorder`：`InputDecorator` 取边框的顺序是
/// `enabledBorder ?? border`，一旦主题给了 `enabledBorder`，各页面里那些
/// `border: OutlineInputBorder()`（Flutter 默认圆角 4）就会被盖掉，不用逐页去改。
/// 反过来，主题只给 `border` 的话，页面自己写的 `border` 会赢，圆角就永远收不齐。
///
/// 填充色从 `cardSoft` 取而不是沿用 M3 默认的 `surfaceContainerHighest`：默认那档
/// 是灰紫色，和本应用的卡片、页面底色都不是一族，输入框看着像从别的应用截过来的。
InputDecorationTheme _inputDecorationTheme(
  ColorScheme scheme, {
  required bool customSeed,
}) {
  final radius = BorderRadius.circular(AppRadius.field);
  final restBorder = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(
      color: AppColors.dividerFor(scheme, customSeed: customSeed),
    ),
  );
  return InputDecorationTheme(
    filled: true,
    fillColor: AppColors.cardSoftFor(scheme, customSeed: customSeed),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    hintStyle: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
    labelStyle: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
    floatingLabelStyle: TextStyle(
      fontSize: 13.5,
      color: AppColors.accentDeepFor(scheme, customSeed: customSeed),
    ),
    prefixIconColor: scheme.onSurfaceVariant,
    suffixIconColor: scheme.onSurfaceVariant,
    border: restBorder,
    enabledBorder: restBorder,
    focusedBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: AppColors.accentDeepFor(scheme, customSeed: customSeed),
        width: 1.2,
      ),
    ),
    // 校验不过时 `InputDecorator` 走 `errorBorder` 而不是 `enabledBorder`，
    // 不在这里给一份的话，出错的框会退回各页面自己写的 `border`（圆角 4 或 12）。
    errorBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: scheme.error),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: scheme.error, width: 1.2),
    ),
  );
}

/// 状态栏图标亮度跟随当前生效的主题。
///
/// 之前这段写在 MaterialApp 外层，靠设置里的 `isDarkTheme` 算亮度——
/// 主题改为「跟随系统」后，系统切换深浅色时外层不会重建，状态栏会卡在
/// 旧样式。放进 MaterialApp 内部后改用 `Theme.of(context).brightness`：
/// themeMode 变化与系统深浅色切换都会触发重建，状态栏始终同步。
///
/// 单独包一层是因为 AppBar 是透明的，不显式设置时 Flutter 会按背景亮度
/// 推断状态栏图标颜色，浅色主题下会看不清。
class _SystemUiOverlay extends StatelessWidget {
  const _SystemUiOverlay({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // 状态栏与系统导航栏都跟随当前生效的主题：
    // - 状态栏图标：浅色主题用深色图标，深色主题用浅色图标；
    // - 系统导航栏底色：与页面底色一致，否则深色模式下会留一条浅色导航条
    //   （实测深色下是 #CECBD8 + 深色图标，与页面 #2A263D 明显割裂）。
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final overlayStyle =
        (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
              systemNavigationBarColor: theme.scaffoldBackgroundColor,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
            );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: child,
    );
  }
}
