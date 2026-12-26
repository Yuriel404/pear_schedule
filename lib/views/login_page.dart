import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/course_color_shading.dart';
import '../app/motion_spec.dart';
import '../app/deferred_navigation.dart';
import '../app/feature_entries.dart';
import '../app/feature_launcher.dart';
import '../app/window_size.dart';
import '../models/ehall2_personal_data.dart';
import '../models/ecard_card_balance.dart';
import '../models/dorm_energy_memo.dart';
import '../models/remote_notice.dart';
import '../models/saved_account.dart';
import '../repositories/settings_repository.dart';
import '../services/account_center_feature.dart';
import '../services/device_model_service.dart';
import '../services/ids_login_failure_hint.dart';
import '../services/image_save_service.dart';
import '../services/ids_single_session.dart';
import '../services/ids_single_session_hint.dart';
import '../services/oauth_navigation.dart';
import '../services/web_proxy_failure_hint.dart';
import '../viewmodels/login_view_model.dart';
import '../viewmodels/notice_view_model.dart';
import '../widgets/account_login_status.dart';
import '../widgets/account_switcher_sheet.dart';
import '../widgets/animated_ellipsis.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_field.dart';
import '../widgets/app_toast.dart';
import '../widgets/desktop/desktop_panel.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/semester_selector.dart';
import '../widgets/semester_start_date_sync.dart';
import '../widgets/update_prompt.dart';
import 'about_page.dart';
// 这三个页面只有点进去才用得到（成绩、馆藏检索、诊断日志），改成 deferred 导入
// 让 Web 端把它们切出主 chunk；跳转统一走 pushDeferredPage。
//
// 「关于」不再延迟加载：它是账号页右上角的常规入口，本身很小，而它再往下拉起的
// 更新日志 / 网络诊断 / 反馈群各自仍是 deferred，发布说明全文因此照样不进首屏。
import 'diagnostic_page.dart' deferred as diagnostic_page;
import 'ilibrary_page.dart' deferred as ilibrary_page;
import 'scores_page.dart' deferred as scores_page;

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final LoginViewModel viewModel = AppScope.of(context).login;
  late final NoticeViewModel _notices = AppScope.of(context).notices;

  @override
  void initState() {
    super.initState();
    // 每次进入个人页都校验一次「发现新版本」胶囊：它只要可能被看到，
    // 这次显示就得确认它仍然成立（用户装上新版本后立刻消失）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_notices.refreshAvailableUpdate(force: true));
    });
  }

  /// 点击「发现新版本」胶囊：直接打开更新弹窗。
  ///
  /// 锁、「这一版已提示过」标记都在 [showAppUpdatePrompt] 里，这里只告诉它入口
  /// 是个人页胶囊而不是「关于」页。
  Future<void> _openUpdateDialog(RemoteUpdate update) =>
      showAppUpdatePrompt(context, update, trigger: '右上角胶囊');

  /// 打开整页的「关于」。原来是弹窗，内容挤在一列滚动里；现在拆成整页，
  /// 更新日志另有一页（见 about_page.ChangelogPage）。
  void _openAbout() {
    AppScope.of(context).diagnostics.addAction('打开关于');
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const AboutPage(),
          settings: const RouteSettings(name: '/about'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final headerColor = Theme.of(context).colorScheme.onSurface;
        final windowWidth = WindowWidth.of(MediaQuery.sizeOf(context).width);
        final wide =
            windowWidth == WindowWidth.expanded ||
            windowWidth == WindowWidth.large;
        // 账号页的桌面形态：登录态下放宽到 1120 并排两栏；未登录时表单仍
        // 保持在 560 的阅读宽度内，不把输入框横向拉成一条长带。带侧栏的
        // 平板窗口给一个中间档，避免内容贴边。
        final contentMaxWidth = wide
            ? (viewModel.isLoggedIn ? 1120.0 : 560.0)
            : (windowWidth.usesSideNavigation ? 820.0 : double.infinity);
        final gutter = wide ? 28.0 : 20.0;
        // 内容高度随账号状态动态变化：已登录时除基本信息外还有一卡通/校园网/
        // 图书馆/邮箱条目（异步加载完成后才出现），未登录时还有验证码与排查
        // 提示。不可滚动的话，矮屏或小字体设置下底部按钮会被挤出可视区，
        // 表现为「按钮被遮挡、点不到」，因此这里必须用滚动容器。
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          // 底部额外留出悬浮导航条压住的高度：退出登录按钮、一卡通等信息
          // 都在页面最末，被胶囊盖住就点不到了。
          padding: EdgeInsets.fromLTRB(
            gutter,
            wide ? 24 : 20,
            gutter,
            24 + floatingNavBarInset(context),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: contentMaxWidth),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (ModalRoute.of(context)?.canPop ?? false)
                          IconButton(
                            tooltip: '返回',
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: Icon(
                              Icons.arrow_back_rounded,
                              color: headerColor,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            // 本机已有保存账号时，这一页是“账号”页而不是
                            // 从零开始的登录页；切换期间标题也保持不变。
                            viewModel.isLoggedIn ||
                                    viewModel.switchingAccount ||
                                    viewModel.savedAccounts.isNotEmpty
                                ? '账号'
                                : '登录',
                            style: AppType.display.copyWith(
                              fontSize: wide ? 24 : null,
                              letterSpacing: wide ? -0.2 : null,
                              color: headerColor,
                            ),
                          ),
                        ),
                        // 有可用更新时，右上角多出一枚「发现新版本」胶囊：
                        // 点击直接打开更新弹窗；装上新版本前一直显示。
                        ListenableBuilder(
                          listenable: _notices,
                          builder: (context, _) {
                            final update = _notices.availableUpdate;
                            if (update == null) return SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: _UpdateCapsule(
                                onTap: () => _openUpdateDialog(update),
                              ),
                            );
                          },
                        ),
                        // 日志收集开启后，右上角常驻一个入口：连点「个人」开启过一次，
                        // 之后从图标进；没开启时不占位，普通用户看不到这个按钮。
                        ListenableBuilder(
                          listenable: AppScope.of(context).diagnostics,
                          builder: (context, _) {
                            if (!AppScope.of(context).diagnostics.isEnabled) {
                              return const SizedBox.shrink();
                            }
                            return IconButton(
                              tooltip: '日志收集',
                              onPressed: () {
                                AppScope.of(context).diagnostics.addAction(
                                  '打开诊断日志',
                                  detail: '个人右上角',
                                );
                                unawaited(
                                  pushDeferredPage(
                                    context,
                                    load: diagnostic_page.loadLibrary,
                                    path: '/diagnostic',
                                    builder: () =>
                                        diagnostic_page.DiagnosticPage(),
                                  ),
                                );
                              },
                              icon: Icon(
                                Icons.bug_report_outlined,
                                color: headerColor,
                              ),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: '关于',
                          onPressed: _openAbout,
                          icon: Icon(
                            Icons.info_outline_rounded,
                            color: headerColor,
                          ),
                        ),
                        IconButton(
                          tooltip: viewModel.themeMode == 'dark'
                              ? '切换到浅色主题'
                              : '切换到暗色主题',
                          onPressed: viewModel.toggleTheme,
                          icon: Icon(
                            viewModel.themeMode == 'dark'
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                            color: headerColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const LoginCard(),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 「发现新版本」胶囊：有可用更新时出现在个人页右上角。
///
/// 柔和的浅紫底 + 主色字，只做视觉提示不制造紧迫感；点击直接打开更新弹窗，
/// 用户装上新版本前会一直显示（下次启动检查时本机版本追上远端即消失）。
class _UpdateCapsule extends StatelessWidget {
  const _UpdateCapsule({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.accentDeep(context).withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.system_update_alt_rounded,
                size: 15,
                color: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 5),
              Text(
                '发现新版本',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentDeep(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LoginCard extends StatefulWidget {
  const LoginCard({super.key});

  @override
  State<LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<LoginCard> {
  late final LoginViewModel viewModel = AppScope.of(context).login;

  final _usernameController = TextEditingController();
  final _usernameFocusNode = FocusNode();
  final _passwordController = TextEditingController();
  final _captchaController = TextEditingController();
  final GlobalKey<_PersonalDataSectionState> _personalDataKey = GlobalKey();

  Future<void> _refreshAll() async {
    try {
      await viewModel.resync();
    } finally {
      if (mounted) {
        await _personalDataKey.currentState?.refresh(forceRefresh: true);
      }
    }
  }

  /// 打开账号面板，按用户的选择执行切换 / 添加 / 移除。
  ///
  /// 面板本身只汇报选择（底部弹层与对话框是两条不同的路由，在面板内部做
  /// 异步操作会让关闭时机难以预测），具体动作都落在页面上。
  Future<void> _openAccountSwitcher() async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('打开账号面板');
    final choice = await showAccountSwitcher(
      context,
      accounts: viewModel.savedAccounts,
      activeStudentId: viewModel.activeStudentId,
      busy: viewModel.isLoading,
    );
    if (choice == null || !mounted) return;
    final account = choice.account;
    switch (choice.kind) {
      case AccountSwitcherActionKind.switchTo:
        if (account != null) await _signInAs(account);
      case AccountSwitcherActionKind.add:
        await _startAddAccount();
      case AccountSwitcherActionKind.remove:
        if (account != null) await _removeSavedAccount(account);
    }
  }

  /// 用保存的凭据登录某个账号。
  ///
  /// 没有保存密码的账号（扫码登录留下的记录）不能一键切回：这种情况下把
  /// 学号填进表单、让用户补密码。已登录时切到别的账号，由
  /// [SessionActions.switchAccount] 先退出再用保存的凭据重新登录。
  Future<void> _signInAs(SavedAccount account) async {
    if (!account.hasPassword) {
      _isRestoringInputs = true;
      _usernameController.text = account.studentId;
      _passwordController.clear();
      _captchaController.clear();
      _isRestoringInputs = false;
      setState(() {
        _loginMode = _LoginMode.account;
        _showLoginForm = true;
      });
      if (mounted) {
        AppToast.show(context, '这个账号没有保存密码，请输入密码后登录');
      }
      return;
    }
    final wasLoggedIn = viewModel.isLoggedIn;
    // 切换账号与从账号列表直接登录都会走同一条「退出当前会话再登录」链路：
    // 前者整页提示正在切换，后者是第一次登录，提示文案要跟着身份状态走。
    _switchingAccountTitle = wasLoggedIn ? '正在切换账号' : '正在登录';
    _switchingAccountTarget = account;
    final ok = await viewModel.switchAccount(account.studentId);
    if (!mounted) return;
    AppToast.show(
      context,
      ok
          ? (wasLoggedIn
                ? '已切换到 ${account.displayName}'
                : '已登录 ${account.displayName}')
          : (viewModel.lastError ?? '切换失败'),
      error: !ok,
    );
  }

  /// 添加账号：退出当前登录，回到空表单。
  ///
  /// 只有「当前账号没有保存密码」时才需要确认——那种账号退出后没法自动
  /// 登录，得让用户知道代价。有密码的账号退出后仍在列表里，点了就能回来。
  Future<void> _startAddAccount() async {
    final currentId = viewModel.activeStudentId;
    final current = currentId == null
        ? null
        : viewModel.savedAccounts
              .where((item) => item.studentId == currentId)
              .firstOrNull;
    if (current != null && !current.hasPassword) {
      final proceed = await showAppConfirmDialog(
        context,
        title: '退出当前账号？',
        message: '当前账号没有保存密码，退出后需要重新扫码或输入密码才能回到这个账号。',
        confirmLabel: '退出并添加',
      );
      if (!proceed || !mounted) return;
    }
    if (viewModel.isLoggedIn) await viewModel.logout();
    if (!mounted) return;
    setState(() {
      _loginMode = _LoginMode.account;
      _showLoginForm = true;
    });
    _isRestoringInputs = true;
    _usernameController.clear();
    _passwordController.clear();
    _captchaController.clear();
    _isRestoringInputs = false;
    _usernameFocusNode.requestFocus();
  }

  Future<void> _removeSavedAccount(SavedAccount account) async {
    await viewModel.removeSavedAccount(account.studentId);
    if (!mounted) return;
    AppToast.show(context, '已从本机移除 ${account.displayName}');
  }

  /// 登录卡片当前展示哪一种方式：账密表单，或免密登录面板。
  _LoginMode _loginMode = _LoginMode.account;

  /// 本机已有保存账号时，默认展示账号列表；只有用户主动选择「登录其他
  /// 账号」或点中无密码账号时才展开完整表单。
  bool _showLoginForm = false;
  bool _wasLoggedIn = false;

  /// 切换账号 / 从账号列表登录时整页进度提示的文案与目标账号。
  String _switchingAccountTitle = '正在登录';
  SavedAccount? _switchingAccountTarget;

  bool _didRestoreInputs = false;
  String? _restoredIdentity;
  bool _isRestoringInputs = false;
  bool _restoreInputsScheduled = false;
  bool _singleSessionDialogScheduled = false;
  bool _singleSessionDialogVisible = false;
  bool get _isGraduateInput =>
      viewModel.isGraduateStudent(_usernameController.text);

  /// 统一身份认证入口，说明文字里可点击直接打开。
  static const _idsPortalUrl = 'https://ids.njust.edu.cn';

  String get _usernameLabel => '学号';

  @override
  void initState() {
    super.initState();
    _wasLoggedIn = viewModel.isLoggedIn;
    _usernameController.addListener(_handleUsernameChanged);
    _usernameFocusNode.addListener(_handleUsernameFocusChanged);
    viewModel.addListener(_handleLoginStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _handleLoginStateChanged();
    });
  }

  @override
  void dispose() {
    viewModel.removeListener(_handleLoginStateChanged);
    viewModel.cancelInputChecks();
    _usernameController.removeListener(_handleUsernameChanged);
    _usernameFocusNode.removeListener(_handleUsernameFocusChanged);
    _usernameController.dispose();
    _usernameFocusNode.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  /// 登录状态变化时，若出现「单处登录提示」，只弹一次 Material 标准弹窗。
  ///
  /// 不能直接在 build 里 showDialog：ViewModel 通知可能发生在构建期间；
  /// 这里用 post-frame + 两个布尔量做去重，避免重复点击/重复通知叠出多层弹窗。
  void _handleLoginStateChanged() {
    if (_wasLoggedIn != viewModel.isLoggedIn) {
      _wasLoggedIn = viewModel.isLoggedIn;
      _showLoginForm = false;
    }
    if (!viewModel.needsSingleSessionDecision) return;
    if (_singleSessionDialogScheduled || _singleSessionDialogVisible) return;
    _singleSessionDialogScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _singleSessionDialogScheduled = false;
      if (!mounted || _singleSessionDialogVisible) return;
      if (!viewModel.needsSingleSessionDecision) return;
      unawaited(_showSingleSessionDialog());
    });
  }

  Future<void> _showSingleSessionDialog() async {
    if (_singleSessionDialogVisible) return;
    _singleSessionDialogVisible = true;
    final result = await showDialog<_SingleSessionResult>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _SingleSessionDialog(
        canContinue: viewModel.canContinueSingleSession,
        form: viewModel.singleSessionForm,
        ipLocationOf: viewModel.ipLocationOf,
      ),
    );
    _singleSessionDialogVisible = false;
    if (!mounted) return;

    final action = result?.action;
    // 「记住选择」只在用户真的点了「踢出以上会话并继续登录」时生效：
    // 它等同于登录页的「强制登录」开关，保存后下次不再弹窗询问。
    if (action == _SingleSessionAction.continueLogin &&
        (result?.remember ?? false)) {
      await viewModel.setForceSingleSessionLogin(true);
      if (!mounted) return;
    }

    switch (action) {
      case _SingleSessionAction.continueLogin:
        await _continueSingleSession();
        break;
      case _SingleSessionAction.openPreferences:
        // 用户选择去关闭设置：清掉本次已消费的 execution，回到应用后可以
        // 直接用主登录按钮重新登录，不必继续使用旧页面。
        viewModel.cancelSingleSessionDecision();
        await _openExternalUrl(
          IdsSingleSessionHint.preferencesUrl,
          '打开统一身份认证偏好设置页',
        );
        break;
      case _SingleSessionAction.cancel:
      case null:
        viewModel.cancelSingleSessionDecision();
        break;
    }

    // 继续登录失败后如果又出现新的单处登录提示，重新弹一次。
    if (mounted && viewModel.needsSingleSessionDecision) {
      _handleLoginStateChanged();
    }
  }

  /// 学号框失焦时兜底查一次：有些键盘收起不触发输入事件，
  /// 这里保证“满 12 位但还没查过”的学号不会漏掉验证码判断。
  void _handleUsernameFocusChanged() {
    if (!_usernameFocusNode.hasFocus) {
      viewModel.checkLoginCaptchaIfComplete(_usernameController.text);
    }
  }

  /// 「强制登录」勾选框的完整说明：为什么会出现那条提示、勾选后会发生什么。
  Future<void> _showForceSingleSessionExplain() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final bodyStyle = Theme.of(
          dialogContext,
        ).textTheme.bodyMedium?.copyWith(height: 1.5);
        return AlertDialog(
          backgroundColor: AppColors.card(dialogContext),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          title: const Text('强制登录'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '勾选后，账号已在其他设备登录时自动踢出该会话并继续登录。',
                  style: bodyStyle,
                ),
                const SizedBox(height: 8),
                Text('不勾选时，会弹窗询问是否踢出会话。', style: bodyStyle),
                const SizedBox(height: 8),
                Text('踢出后其他设备的统一身份认证登录会失效。', style: bodyStyle),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: bodyStyle,
                    children: [
                      const TextSpan(text: '如您对账号安全没有特殊需求，推荐您 '),
                      _closeSingleSessionSpan(dialogContext, () {
                        Navigator.of(dialogContext).pop();
                        unawaited(
                          _openExternalUrl(
                            // 与「单处登录提示」弹窗同一个设置页地址。
                            IdsSingleSessionHint.preferencesUrl,
                            '打开统一身份认证偏好设置页',
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentButtonSurface(context),
                foregroundColor: Colors.white,
              ),
              child: const Text('知道了'),
            ),
          ],
        );
      },
    );
  }

  void _handleUsernameChanged() {
    if (_isRestoringInputs) return;
    _captchaController.clear();
    viewModel.loginInputChanged(_usernameController.text);
  }

  Future<void> _openIdsPortal() => _openExternalUrl(_idsPortalUrl, '打开统一身份认证');

  /// 打开用户中心授权页。
  ///
  /// Web 端在本标签页整页跳转，回调参数由应用启动阶段捕获并换票，这里不等待
  /// 任何返回值；原生端交给系统浏览器，回来后由各自的回调通道处理。
  Future<void> _openUserCenterLogin() async {
    final controller = AppScope.of(context).accountCenter;
    final uri = await controller.beginUserCenterLogin();
    final opened = await openAuthorizationPage(uri);
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('无法打开账号中心')));
  }

  /// 打开外部链接（统一身份认证主页 / 偏好设置页等），失败时给出提示。
  Future<void> _openExternalUrl(String url, String actionLabel) async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction(actionLabel, detail: url);
    final ok = await dependencies.links.open(url);
    if (!mounted || ok) return;
    dependencies.diagnostics.addAction(
      '$actionLabel  失败',
      detail: url,
      isError: true,
    );
    AppToast.show(context, '链接打开失败，请检查是否可用浏览器', error: true);
  }

  void _scheduleRestoreInputsFromStore() {
    final savedUsername = viewModel.savedUsername ?? '';
    final savedPassword = viewModel.savedPassword ?? '';
    final identity =
        '$savedUsername|$savedPassword|${viewModel.savedIsGraduateAccount}';
    final needsRestore = viewModel.hasSavedCredentials
        ? !_didRestoreInputs || _restoredIdentity != identity
        : _didRestoreInputs && !viewModel.isLoggedIn;
    if (_restoreInputsScheduled || !needsRestore) {
      return;
    }
    _restoreInputsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreInputsScheduled = false;
      if (!mounted) {
        return;
      }
      _restoreInputsFromStore();
    });
  }

  void _restoreInputsFromStore() {
    if (!viewModel.hasSavedCredentials) {
      if (_didRestoreInputs && !viewModel.isLoggedIn) {
        _isRestoringInputs = true;
        _usernameController.clear();
        _passwordController.clear();
        _captchaController.clear();
        _isRestoringInputs = false;
        _didRestoreInputs = false;
        _restoredIdentity = null;
        setState(() {});
      }
      return;
    }
    final savedUsername = viewModel.savedUsername ?? '';
    final savedPassword = viewModel.savedPassword ?? '';
    final identity =
        '$savedUsername|$savedPassword|${viewModel.savedIsGraduateAccount}';
    if (_didRestoreInputs && _restoredIdentity == identity) {
      return;
    }
    _isRestoringInputs = true;
    _usernameController.text = savedUsername;
    _passwordController.text = savedPassword;
    _isRestoringInputs = false;
    _didRestoreInputs = true;
    _restoredIdentity = identity;
    setState(() {});
  }

  Future<void> _submit() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    final ok = await viewModel.loginAndSync(
      username: username,
      password: password,
      captcha: _captchaController.text.trim(),
    );
    if (!mounted) {
      return;
    }

    _captchaController.clear();

    // 单处登录不是失败：页面下方会展示「关闭设置 / 继续登录」卡片，
    // 不再用 SnackBar 说「登录失败」。
    if (!ok && viewModel.needsSingleSessionDecision) return;

    // 失败时页面下方已有常驻错误说明，不再用 SnackBar 重复一遍；成功才提示。
    if (ok) {
      AppToast.show(
        context,
        viewModel.isDemoSession
            ? '已进入本地演示模式'
            : (_isGraduateInput ? '登录成功，已同步课表' : '登录成功，已同步课表与成绩'),
      );
    }
  }

  /// 用户确认「继续登录（踢出其他设备）」：用保留的 continue 表单完成登录。
  Future<void> _continueSingleSession() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    final ok = await viewModel.continueSingleSessionLogin(
      username: username,
      password: password,
      captcha: _captchaController.text.trim(),
    );
    if (!mounted) return;
    _captchaController.clear();
    if (ok) {
      AppToast.show(context, _isGraduateInput ? '登录成功，已同步课表' : '登录成功，已同步课表与成绩');
      return;
    }
    // 失败时卡片会收起、lastError 给出具体原因；没有文案就不重复打扰。
    final message = viewModel.lastError;
    if (message == null || message.isEmpty) return;
    AppToast.show(context, message, error: true);
  }

  /// 切换学期：开学日期清零，然后以「用户主动」级别与云端对一遍。
  ///
  /// 学期开始日期是全局单值、只属于当前学期，因此切换学期即清零，
  /// 避免旧学期的日期被带进新学期算错周次。清零后的状态是确定的：
  /// 云端/教务处有该学期的日期 → 直接弹窗让学生确认采用；
  /// 都没有 → 友好提示可以稍后手动设置。
  /// 只有真正换了学期才清零：同一学期重复选择、或切换失败时不动本地。
  ///
  /// 注意：等待拉取新课表期间，登录面板可能被 RootPage 整体销毁（拿到
  /// 课表后自动跳到课表页）。因此依赖注入对象在 await 前先取好，后续
  /// 清零、同步与提示都不再依赖本页面存活；提示由全局 ScaffoldMessenger
  /// 承载（见 syncSemesterStartDate）。
  Future<void> _selectSemester(String value) async {
    final dependencies = AppScope.of(context);
    final previous = viewModel.semesterName;
    await viewModel.selectSemester(value);
    // 以教务返回的实际学期为准：切换失败时不要拿学生点的那个值去问。
    final current = dependencies.schedule.semesterName ?? value;
    if (previous != null && previous != current) {
      await dependencies.settings.clearSemesterStartDate();
      await dependencies.semesterSync.forgetDecisions(current);
    }
    // manual: true = 用户主动操作（L1）：强制重拉 + 强制重审，必有反馈。
    // 这里有意跨 async 传 context：等待期间本页面可能被 RootPage 销毁
    // （自动跳到课表页），syncSemesterStartDate 只把它当「可选的弹窗
    // 挂载点」，提示走预取的全局 ScaffoldMessenger，页面销毁不影响。
    await syncSemesterStartDate(
      // ignore: use_build_context_synchronously
      context,
      semester: current,
      manual: true,
      dependencies: dependencies,
    );
  }

  Future<void> _openScoresPage() async {
    AppScope.of(context).diagnostics.addAction('打开成绩页');
    await pushDeferredPage(
      context,
      load: scores_page.loadLibrary,
      path: '/scores',
      builder: () => scores_page.ScoresPage(),
    );
  }

  /// 正在自动登录的账号记录：列表里找不到（例如只剩会话没有保存记录）时为空。
  SavedAccount? _signingInAccount() {
    final studentId = viewModel.signingInStudentId;
    if (studentId == null) return null;
    for (final account in viewModel.savedAccounts) {
      if (account.studentId == studentId) return account;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        _scheduleRestoreInputsFromStore();

        // 内容直接铺在页面背景上，不再套一层大卡片。
        // 顶部标题行与这里共用页面左右留白（父级 SingleChildScrollView 已有
        // 20px padding），故这里不再加水平 padding，避免内容比标题缩进一截。
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (viewModel.switchingAccount)
              _SwitchingAccountNotice(
                title: _switchingAccountTitle,
                account: _switchingAccountTarget,
              )
            else if (viewModel.isLoggedIn)
              _LoggedInPanel(
                username: viewModel.savedUsername ?? '',
                studentName: viewModel.studentName,
                semesterName: viewModel.semesterName,
                semesterNames: viewModel.semesterNames,
                scoreCount: viewModel.scores.length,
                isGraduateAccount: viewModel.isGraduateAccount,
                isDemoSession: viewModel.isDemoSession,
                isLoading: viewModel.isLoading,
                errorText: viewModel.lastError,
                onRefresh: _refreshAll,
                personalDataKey: _personalDataKey,
                onSelectSemester: _selectSemester,
                onOpenScores: _openScoresPage,
                onLogout: viewModel.logout,
                // 演示态与同步中不开放切换：前者没有真实账号可切，后者
                // 正在跑登录链，此时再切会让两条登录链抢同一份会话。
                onOpenAccounts: viewModel.isDemoSession || viewModel.isLoading
                    ? null
                    : _openAccountSwitcher,
              )
            else
              // 本机已有保存账号时，先把账号列表作为主内容；完整登录表单
              // 收在「登录其他账号」后面。没有保存账号时直接显示表单。
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (viewModel.savedAccounts.isNotEmpty &&
                      !_showLoginForm) ...[
                    // 自动登录（冷启动续期、静默重登）期间列表仍在，但必须在
                    // 最上方给出可见的登录进度，否则界面看起来像停在选账号。
                    if (viewModel.isLoading) ...[
                      AccountLoginStatus(account: _signingInAccount()),
                      const SizedBox(height: 12),
                    ],
                    _SavedAccountsInline(
                      accounts: viewModel.savedAccounts,
                      busy: viewModel.isLoading,
                      onSelect: _signInAs,
                      onRemove: _removeSavedAccount,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: viewModel.isLoading
                          ? null
                          : () => setState(() => _showLoginForm = true),
                      icon: const Icon(Icons.person_add_alt_rounded, size: 20),
                      label: const Text('登录其他账号'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  ] else ...[
                    if (viewModel.savedAccounts.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: viewModel.isLoading
                              ? null
                              : () => setState(() => _showLoginForm = false),
                          icon: const Icon(Icons.arrow_back_rounded, size: 18),
                          label: const Text('返回账号列表'),
                        ),
                      ),
                    // 两种方式共用同一张卡片：AnimatedSize 让高度平滑变化，
                    // AnimatedSwitcher 负责内容淡入淡出，切换时不会跳一下。
                    AnimatedSize(
                      duration: MotionSpec.durationOf(
                        context,
                        MotionSpec.medium,
                      ),
                      curve: MotionSpec.balanced,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: MotionSpec.durationOf(
                          context,
                          MotionSpec.state,
                        ),
                        switchInCurve: MotionSpec.decelerate,
                        switchOutCurve: MotionSpec.accelerate,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topCenter,
                          children: [...previous, ?current],
                        ),
                        child: _loginMode == _LoginMode.qr
                            ? _QrLoginPanel(
                                key: const ValueKey('qr'),
                                viewModel: viewModel,
                                onSwitchToPassword: () => setState(
                                  () => _loginMode = _LoginMode.account,
                                ),
                              )
                            : SizedBox(
                                key: const ValueKey('account'),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 360,
                                  ),
                                  child: SingleChildScrollView(
                                    // 顶部留 10px：OutlineInputBorder 的浮动标签是**压在上
                                    // 边框上**的，标签上半截会超出输入框的排版盒。第一个
                                    // 输入框紧贴视口顶部时，那半截就被 ScrollView 的默认
                                    // 裁剪切掉了，看起来像「字被遮住一半」。
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _InputField(
                                          label: _usernameLabel,
                                          controller: _usernameController,
                                          focusNode: _usernameFocusNode,
                                        ),
                                        if (viewModel
                                            .isStudentIdIncomplete) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            '学号可能不完整',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: AppColors.textSecondary(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 16),
                                        _InputField(
                                          label: '统一身份认证密码',
                                          obscure: true,
                                          controller: _passwordController,
                                        ),
                                        if (viewModel.needsLoginCaptcha) ...[
                                          const SizedBox(height: 16),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: _InputField(
                                                  label: '验证码',
                                                  controller:
                                                      _captchaController,
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Material(
                                                color: Colors.transparent,
                                                child: InkWell(
                                                  onTap: viewModel.isLoading
                                                      ? null
                                                      : () {
                                                          _captchaController
                                                              .clear();
                                                          viewModel
                                                              .refreshLoginCaptcha(
                                                                _usernameController
                                                                    .text,
                                                              );
                                                        },
                                                  child: SizedBox(
                                                    width: 132,
                                                    height: 56,
                                                    child: Image.memory(
                                                      viewModel
                                                          .loginCaptchaImageBytes!,
                                                      fit: BoxFit.contain,
                                                      alignment:
                                                          Alignment.centerRight,
                                                      filterQuality:
                                                          FilterQuality.medium,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                        _ForceSingleSessionOption(
                                          value:
                                              viewModel.forceSingleSessionLogin,
                                          onChanged: (value) => unawaited(
                                            viewModel
                                                .setForceSingleSessionLogin(
                                                  value,
                                                ),
                                          ),
                                          onShowHelp: () => unawaited(
                                            _showForceSingleSessionExplain(),
                                          ),
                                          onOpenRetrievePassword: () =>
                                              unawaited(
                                                _openExternalUrl(
                                                  IdsLoginFailureHint
                                                      .retrievePasswordUrl,
                                                  '打开统一身份认证找回密码页',
                                                ),
                                              ),
                                        ),
                                        const SizedBox(height: 14),
                                        SizedBox(
                                          width: double.infinity,
                                          child: FilledButton(
                                            // 账密已经验证通过，只是卡在「单处登录」决定；此时再点
                                            // 登录会重放已经消费的 execution，必须等用户先选卡片里的
                                            // 「去关闭 / 继续登录 / 取消」。
                                            onPressed:
                                                viewModel.isLoading ||
                                                    viewModel
                                                        .needsSingleSessionDecision
                                                ? null
                                                : _submit,
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  AppColors.accentButtonSurface(
                                                    context,
                                                  ),
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 16,
                                                  ),
                                            ),
                                            child: viewModel.isLoading
                                                ? AnimatedEllipsis(
                                                    text:
                                                        viewModel
                                                            .hasSavedCredentials
                                                        ? '恢复中'
                                                        : '同步中',
                                                  )
                                                : Text(
                                                    viewModel
                                                            .needsSingleSessionDecision
                                                        ? '请先处理单处登录'
                                                        : '登录',
                                                  ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        _IdsPortalHint(
                                          url: _idsPortalUrl,
                                          onOpen: _openIdsPortal,
                                        ),
                                        // 免密登录是「另一种登录方式」，不该和主操作平级抢权重：
                                        // 用带「或」的分隔线隔开，符合 Material 的替代操作写法。
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Divider(
                                                height: 1,
                                                thickness: 1,
                                                color: AppColors.divider(
                                                  context,
                                                ),
                                              ),
                                            ),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                  ),
                                              child: Text(
                                                '或',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      AppColors.textSecondary(
                                                        context,
                                                      ),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: Divider(
                                                height: 1,
                                                thickness: 1,
                                                color: AppColors.divider(
                                                  context,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        Center(
                                          child: TextButton.icon(
                                            onPressed: viewModel.isLoading
                                                ? null
                                                : () => setState(
                                                    () => _loginMode =
                                                        _LoginMode.qr,
                                                  ),
                                            // 不用钥匙：Material 里钥匙（vpn_key）代表「密码 / 密钥」，
                                            // 放在免密入口上正好说反了。这里是「手机上确认」，用手机图标。
                                            icon: const Icon(
                                              Icons.phone_iphone_rounded,
                                              size: 18,
                                            ),
                                            label: const Text('使用免密登录'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            if (viewModel.lastError?.isNotEmpty ?? false) ...[
              const SizedBox(height: 12),
              SelectableText(
                viewModel.lastError!,
                style: AppType.caption.copyWith(
                  height: 1.4,
                  color: AppColors.danger(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
              // 疑似网页代理失败（出口被学校屏蔽 / 代理不可达 / 页面结构变了）：
              // 说清「不是你的账号问题」并给出反馈入口——这类故障重试也不会好。
              if (viewModel.webProxyFailureKind !=
                  WebProxyFailureKind.none) ...[
                const SizedBox(height: 10),
                _WebProxyFailureReminders(
                  kind: viewModel.webProxyFailureKind,
                  onOpenGroup: () => _openExternalUrl(
                    WebProxyFailureHint.feedbackUrl,
                    '打开反馈群',
                  ),
                ),
              ],
              // 疑似「账号密码错误 / 账户未激活」时，引导用户检查 IDS 账户
              // 状态与「单浏览器登录」偏好；纯静态提醒，应用不代为操作。
              if (viewModel.showIdsLoginFailureHint) ...[
                const SizedBox(height: 10),
                _IdsFailureReminders(
                  onOpenHome: () => _openExternalUrl(
                    IdsLoginFailureHint.idsHomeUrl,
                    '打开统一身份认证（排查账户状态）',
                  ),
                  onOpenPreferences: () => _openExternalUrl(
                    IdsLoginFailureHint.preferencesUrl,
                    '打开统一身份认证偏好设置页',
                  ),
                ),
              ],
              // 账号中心登录：不输统一身份认证密码，用微信 / QQ 或站内独立密码
              // 进。新设备与公用电脑上更省事，因此作为次要入口常驻底部。
              if (kAccountCenterEnabled && !viewModel.isLoggedIn)
                Center(
                  child: TextButton(
                    onPressed: viewModel.isLoading
                        ? null
                        : _openUserCenterLogin,
                    child: const Text('使用梨课程账号中心登录（微信 / QQ / 独立密码）'),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// 正在从本机保存的一个账号切换到另一个账号。
///
/// 切换本质上是「退出当前会话 → 用保存的凭据重新登录」，期间登录态会短暂
/// 变成未登录；这里用进度提示占住页面，避免闪回登录表单。
class _SwitchingAccountNotice extends StatelessWidget {
  const _SwitchingAccountNotice({required this.title, required this.account});

  final String title;
  final SavedAccount? account;

  @override
  Widget build(BuildContext context) {
    final identity = AccountLoginStatus.identityOf(account);
    final textPrimary = AppColors.textPrimary(context);
    return Semantics(
      liveRegion: true,
      container: true,
      label: identity.isEmpty ? title : '$title $identity',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 56),
        child: Column(
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 16),
            AnimatedEllipsis(
              text: title,
              style: AppType.body.copyWith(
                fontWeight: FontWeight.w600,
                color: textPrimary,
              ),
            ),
            if (identity.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                identity,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.secondary.copyWith(
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 未登录时列在本机保存过的账号，点一条即可用保存的凭据直接登录。
///
/// 只列账号，不承担「添加」「切换中」这类状态：添加就是下面的表单本身，
/// 切换结果由调用方用提示条报。行本身复用 [SavedAccountRow]，与账号面板
/// 保持同一套头像与副标题口径。
class _SavedAccountsInline extends StatelessWidget {
  const _SavedAccountsInline({
    required this.accounts,
    required this.busy,
    required this.onSelect,
    required this.onRemove,
  });

  final List<SavedAccount> accounts;
  final bool busy;
  final ValueChanged<SavedAccount> onSelect;
  final ValueChanged<SavedAccount> onRemove;

  static const String title = '已保存账号';
  static const String signInAction = '登录';

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
        for (final account in accounts)
          SavedAccountRow(
            account: account,
            // 未登录时没有任何账号是「当前」，故不标角标。
            isActive: false,
            busy: busy,
            // 这一页没有「当前账号」可比，点它就是登录，不是切换。
            switchLabel: signInAction,
            onTap: () => onSelect(account),
            onRemove: () => onRemove(account),
          ),
      ],
    );
  }
}

class _LoggedInPanel extends StatelessWidget {
  const _LoggedInPanel({
    required this.username,
    required this.studentName,
    required this.semesterName,
    required this.semesterNames,
    required this.scoreCount,
    required this.isGraduateAccount,
    required this.isDemoSession,
    required this.isLoading,
    required this.errorText,
    required this.onRefresh,
    required this.personalDataKey,
    required this.onSelectSemester,
    required this.onOpenScores,
    required this.onLogout,
    required this.onOpenAccounts,
  });

  final String username;
  final String? studentName;
  final String? semesterName;
  final List<String> semesterNames;
  final int scoreCount;
  final bool isGraduateAccount;
  final bool isDemoSession;
  final bool isLoading;
  final String? errorText;
  final Future<void> Function() onRefresh;
  final GlobalKey<_PersonalDataSectionState> personalDataKey;
  final Future<void> Function(String semesterName) onSelectSemester;
  final Future<void> Function() onOpenScores;
  final Future<void> Function() onLogout;

  /// 打开账号面板。演示态与同步中不开放。
  final VoidCallback? onOpenAccounts;

  /// 面板入口对读屏软件的说明。
  static const String switchAccountLabel = '切换账号';

  bool _isWide(BuildContext context) {
    final width = WindowWidth.of(MediaQuery.sizeOf(context).width);
    return width == WindowWidth.expanded || width == WindowWidth.large;
  }

  @override
  Widget build(BuildContext context) {
    final wide = _isWide(context);
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildIdentity(context),
          ?_buildDemoNotice(context),
          const SizedBox(height: 18),
          _buildInfoTiles(),
          _buildErrorBlock(context),
          _PersonalDataSection(key: personalDataKey),
          const SizedBox(height: 16),
          _buildSyncAction(context),
          const SizedBox(height: 12),
          _buildSecondaryActions(context),
        ],
      );
    }

    // 桌面两栏：左侧是账号身份与同步信息，右侧是校园数据与动作。
    // 两栏各自是独立面板，高度不强行拉齐；窗口变矮时整页仍然滚动。
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: DesktopPanel(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _AccountSectionLabel(
                  icon: Icons.badge_outlined,
                  label: '账号信息',
                ),
                const SizedBox(height: 16),
                _buildIdentity(context),
                ?_buildDemoNotice(context),
                const SizedBox(height: 12),
                _buildInfoTiles(),
                _buildErrorBlock(context),
              ],
            ),
          ),
        ),
        const SizedBox(width: 20),
        Expanded(
          flex: 6,
          child: DesktopPanel(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _AccountSectionLabel(
                  icon: Icons.apartment_rounded,
                  label: '校园数据与同步',
                ),
                const SizedBox(height: 14),
                _PersonalDataSection(key: personalDataKey),
                const SizedBox(height: 16),
                _buildSyncAction(context),
                const SizedBox(height: 12),
                _buildSecondaryActions(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIdentity(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final row = Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: AppColors.appIconBackground(context),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(
            Icons.verified_user_rounded,
            color: AppColors.appIconForeground(context),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isDemoSession ? '本地演示账号' : '已登录',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                // 教务给的 studentName 已经包含姓名与学号（「张三（学号）」）；
                // 只在拿不到姓名时才回退到学号，避免学号重复出现。
                studentName?.trim().isNotEmpty == true
                    ? studentName!.trim()
                    : username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: textSecondary),
              ),
            ],
          ),
        ),
        if (onOpenAccounts != null)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  switchAccountLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentDeep(context),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.unfold_more_rounded,
                  size: 20,
                  color: AppColors.accentDeep(context),
                ),
              ],
            ),
          ),
      ],
    );
    if (onOpenAccounts == null) return row;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onOpenAccounts,
        borderRadius: BorderRadius.circular(18),
        child: Semantics(
          button: true,
          label: switchAccountLabel,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: row,
          ),
        ),
      ),
    );
  }

  Widget? _buildDemoNotice(BuildContext context) {
    if (!isDemoSession) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.accentTint(context).withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(14),
          border: Border(
            left: BorderSide(color: AppColors.accentDeep(context), width: 3),
          ),
        ),
        child: Text(
          '本地演示数据',
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: AppColors.textSecondary(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildInfoTiles() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 不再单列「账号」：顶部已展示姓名与学号，重复一栏没有信息量。
        _InfoTile(
          label: '类型',
          value: isDemoSession ? '本地演示' : (isGraduateAccount ? '研究生' : '本科生'),
        ),
        if (!isGraduateAccount)
          _SelectInfoTile(
            label: '当前学期',
            values: semesterNames,
            selected: semesterName,
            enabled: !isLoading,
            onChanged: onSelectSemester,
          ),
        _InfoTile(label: '成绩数量', value: '$scoreCount 条'),
      ],
    );
  }

  Widget _buildErrorBlock(BuildContext context) {
    if (errorText?.isNotEmpty != true) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SelectableText(
                errorText!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: AppColors.danger(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: errorText!));
                if (!context.mounted) return;
                AppToast.show(context, '错误信息已复制');
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('复制'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.danger(context),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
        Text(
          '日志默认关闭：在「关于 → 诊断日志」打开记录后复现问题，即可导出完整请求与响应',
          style: TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }

  Widget _buildSyncAction(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: isLoading ? null : onRefresh,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accentButtonSurface(context),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
        child: isLoading
            ? const AnimatedEllipsis(text: '同步中')
            : Text(
                isDemoSession
                    ? '重新载入演示数据'
                    : (isGraduateAccount ? '重新同步全部数据' : '重新同步课表、成绩与个人数据'),
              ),
      ),
    );
  }

  Widget _buildSecondaryActions(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: onOpenScores,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text('查看成绩'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton(
            // 同步中也可以退出：退出时会直接取消请求队列与会话，旧结果
            // 不会再写回登录页或下一个账号。
            onPressed: () async {
              AppScope.of(context).diagnostics.addAction('退出登录');
              // 退出会清掉已保存的学号、密码与会话，误触不可撤销：
              // 先确认再执行（此前是点一下直接退出）。
              final confirmed = await showAppConfirmDialog(
                context,
                title: '退出登录',
                message:
                    '正在进行的同步会被立即取消，并清除已保存的学号、密码与登录会话，下次使用需要重新登录。\n本地课程、备注与设置会保留。',
                confirmLabel: '退出登录',
              );
              if (!confirmed || !context.mounted) return;
              onLogout();
            },
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              foregroundColor: AppColors.accentDeep(context),
            ),
            child: const Text('退出登录'),
          ),
        ),
      ],
    );
  }
}

/// 桌面双栏里的分组小标题：图标 + 文案，不抢主标题的层级。
class _AccountSectionLabel extends StatelessWidget {
  const _AccountSectionLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: secondary),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: secondary,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        ),
      ],
    );
  }
}

/// ehall2「新个人数据」区块：一卡通 / 校园网 / 图书馆 / 邮箱。
///
/// 校园网、图书馆、邮箱来自 ehall2「新个人数据」卡片；一卡通余额改由
/// 一卡通平台（ecard）的校园卡接口读取，取卡账户余额与电子账户余额之和。
/// 任何失败都整块显示为空占位，不影响个人信息展示。
/// Web 端受浏览器跨域限制无法直连 ehall2，不展示。
class _PersonalDataSection extends StatefulWidget {
  const _PersonalDataSection({super.key});

  @override
  State<_PersonalDataSection> createState() => _PersonalDataSectionState();
}

class _PersonalDataSectionState extends State<_PersonalDataSection> {
  List<Ehall2PersonalDataItem>? _items;
  EcardCardBalance? _cardBalance;
  bool _cardBalanceDone = false;
  List<DormEnergyMemo> _dormMemos = const [];
  SettingsRepository? _settings;

  /// 个人页只显示用户选中的（最多两间）宿舍，来自已添加列表。
  /// 从没设置过（老用户升级）时默认显示已添加的前两间，不让个人页突然空白。
  static List<DormEnergyMemo> _pickedDormMemos(SettingsRepository settings) {
    if (settings.dormEnergyPersonalPicksSet) {
      return DormEnergyMemo.selectedForPersonal(
        settings.dormEnergyMemos,
        settings.dormEnergyPersonalPicks,
        maxPicks: SettingsRepository.maxDormEnergyPersonalPicks,
      );
    }
    return DormEnergyMemo.effectiveForPersonal(
      settings.dormEnergyMemos,
      settings.dormEnergyPersonalPicks,
      maxPicks: SettingsRepository.maxDormEnergyPersonalPicks,
    );
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    final settings = _settings;
    if (settings == null) return;
    final memos = _pickedDormMemos(settings);
    if (_sameMemos(memos, _dormMemos)) return;
    setState(() => _dormMemos = memos);
  }

  static bool _sameMemos(
    List<DormEnergyMemo> a,
    List<DormEnergyMemo> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final left = a[i];
      final right = b[i];
      if (left.storageIdentity != right.storageIdentity ||
          left.roomLabel != right.roomLabel ||
          left.balance != right.balance) {
        return false;
      }
    }
    return true;
  }

  Future<void> refresh({bool forceRefresh = false}) async {
    if (!mounted) return;
    await _load(forceRefresh: forceRefresh);
  }

  @override
  void initState() {
    super.initState();
    if (kIsWeb) return;
    // 首帧后加载：优先复用 24 小时缓存，过期后才自动请求学校接口。
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = AppScope.of(context).settingsRepository;
    if (_settings == settings) return;
    _settings?.removeListener(_onSettingsChanged);
    _settings = settings;
    settings.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    _settings?.removeListener(_onSettingsChanged);
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (!mounted) return;
    // 两个来源各自更新，一卡通余额慢或失败不拖住另外三个格子。
    await Future.wait([
      _loadPersonalData(forceRefresh: forceRefresh),
      _loadCardBalance(forceRefresh: forceRefresh),
      _loadDormEnergy(),
    ]);
  }

  Future<void> _loadDormEnergy() async {
    if (!mounted) return;
    final dependencies = AppScope.of(context);
    if (_dormMemos.isEmpty) {
      setState(() {
        _dormMemos = _pickedDormMemos(dependencies.settingsRepository);
      });
    }
    try {
      await dependencies.refreshDormEnergyMemoIfDue();
    } catch (_) {
      // 电费刷新失败保留持久化摘要，不影响其余个人数据。
    }
    if (!mounted) return;
    setState(() {
      _dormMemos = _pickedDormMemos(dependencies.settingsRepository);
    });
  }

  Future<void> _loadPersonalData({bool forceRefresh = false}) async {
    if (!mounted) return;
    try {
      final items = await AppScope.of(
        context,
      ).login.fetchEhall2PersonalData(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() => _items = items);
    } catch (_) {
      if (!mounted) return;
      setState(() => _items = const []);
    }
  }

  Future<void> _loadCardBalance({bool forceRefresh = false}) async {
    if (!mounted) return;
    try {
      final balance = await AppScope.of(
        context,
      ).login.fetchCampusCardBalance(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _cardBalance = balance;
        _cardBalanceDone = true;
      });
    } catch (_) {
      if (!mounted) return;
      // 失败时保留上一次成功读到的余额；第一次就失败则显示「暂无数据」。
      setState(() => _cardBalanceDone = true);
    }
  }

  /// 占位条目：加载中 / 拿不到数据时也把四个格子画出来。
  ///
  /// 用真实的数据模型走同一条渲染路径——加载完成后只是文字从占位换成实际值，
  /// 布局零变化；这正是「始终显示」能避免跳动的前提。
  static List<Ehall2PersonalDataItem> _placeholderItems(String info) {
    return [
      for (final wid in Ehall2PersonalDataItem.widgetIds)
        Ehall2PersonalDataItem(
          wid: wid,
          title: Ehall2PersonalDataItem.displayTitles[wid] ?? '',
          mainInfo: info,
          subInfo: '',
          needRetrieve: '0',
          extraInfo: '',
        ),
    ];
  }

  /// 宿舍电费摘要格：已添加的宿舍逐行展示，没有时显示「未设置」。
  static Ehall2PersonalDataItem _dormEnergyItem(List<DormEnergyMemo> memos) {
    return Ehall2PersonalDataItem(
      wid: 'dorm-energy',
      title: '电费',
      mainInfo: memos.isEmpty
          ? '未设置'
          : '${memos.length} 间',
      subInfo: memos.map((memo) => memo.inlineSummary).join('\n'),
      needRetrieve: '0',
      extraInfo: '',
    );
  }

  @override
  Widget build(BuildContext context) {
    // 这块一旦出现就不再消失：加载中、失败都渲染同一套骨架（只是文字不同），
    // 免得数据回来时下方内容突然被顶下去——界面频繁变动比「暂时没有数据」
    // 更让人难受。
    if (kIsWeb) {
      return SizedBox.shrink();
    }
    final items = _items;
    final baseItems = (items == null || items.isEmpty)
        ? _placeholderItems(items == null ? '加载中…' : '暂无数据')
        : items;
    final cardBalance = _cardBalance;
    final cardMainInfo = cardBalance != null
        ? cardBalance.displayText
        : (_cardBalanceDone ? '暂无数据' : '加载中…');
    final displayItems = [
      for (final item in baseItems)
        if (item.wid == '1')
          Ehall2PersonalDataItem(
            wid: item.wid,
            title: item.title,
            mainInfo: cardMainInfo,
            subInfo: '',
            needRetrieve: '0',
            extraInfo: '',
          )
        else
          item,
      _dormEnergyItem(_dormMemos),
    ];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < displayItems.length; i += 2)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _PersonalDataTile(
                      item: displayItems[i],
                      onTap: _tapActionFor(context, displayItems[i]),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: i + 1 < displayItems.length
                        ? _PersonalDataTile(
                            item: displayItems[i + 1],
                            onTap: _tapActionFor(context, displayItems[i + 1]),
                          )
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 各条目点击后做的事；没有对应动作的条目返回 null（不可点）。
  ///
  /// 校园网与邮箱各自弹指引；图书馆作为唯一的「详情入口」直接进 i图书馆——
  /// 那一页有馆藏查询与研讨室预约，比在个人页弹一段只读数据有用。
  VoidCallback? _tapActionFor(
    BuildContext context,
    Ehall2PersonalDataItem item,
  ) {
    return switch (item.wid) {
      '2' => () => _showCampusNetworkDialog(context, item),
      '3' => () => unawaited(
        pushDeferredPage(
          context,
          load: ilibrary_page.loadLibrary,
          path: '/ilibrary',
          builder: () => ilibrary_page.ILibraryPage(),
        ),
      ),
      '4' => () => _showEmailDialog(context, item),
      'dorm-energy' => () {
        final entry = featureEntries
            .where((candidate) => candidate.id == 'dorm-energy')
            .firstOrNull;
        if (entry != null) openFeatureEntry(context, entry);
      },
      _ => null,
    };
  }

  /// 校园网条目点击弹窗：认证、充值、账单三个指引。
  ///
  /// 与邮箱弹窗同一套路子：应用只负责把入口和步骤讲清楚、给直达链接，
  /// 认证与缴费本身都在学校的页面 / 微信里完成。
  Future<void> _showCampusNetworkDialog(
    BuildContext context,
    Ehall2PersonalDataItem item,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _CampusNetworkDialog(
        item: item,
        onOpenAuth: () => _openExternalLink(
          context,
          Ehall2PersonalDataItem.campusNetworkAuthUrl,
          '打开校园网认证页',
        ),
        onOpenBill: () => _openExternalLink(
          context,
          Ehall2PersonalDataItem.campusNetworkBillUrl,
          '打开校园网自助服务（账单详情）',
        ),
      ),
    );
  }

  /// 邮箱条目点击弹窗：引导自助开户或直接登录学校邮箱。
  ///
  /// 无论是否已绑定都可打开——未绑定时是申请/绑定指引，已绑定时也能
  /// 从这里一键跳转登录邮箱。所有跳转都是系统浏览器打开外部页面，
  /// 申请与绑定操作本身仍需用户在学校页面完成。
  Future<void> _showEmailDialog(
    BuildContext context,
    Ehall2PersonalDataItem item,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _EmailDialog(
        item: item,
        onOpenPortal: () => _openExternalLink(
          context,
          Ehall2PersonalDataItem.ehall2PortalUrl,
          '打开智慧理工服务门户（邮箱开户）',
        ),
        onOpenMailbox: () => _openExternalLink(
          context,
          Ehall2PersonalDataItem.schoolMailUrl,
          '打开学校邮箱登录页',
        ),
        onOpenAccountSecurity: () => _openExternalLink(
          context,
          Ehall2PersonalDataItem.accountSecurityUrl,
          '打开统一身份认证账号安全页（绑定邮箱）',
        ),
      ),
    );
  }
}

class _PersonalDataTile extends StatelessWidget {
  const _PersonalDataTile({required this.item, this.onTap});

  final Ehall2PersonalDataItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // opaque：整个条目区域（含文字间的空白）都可点，否则只有文字本身
      // 能命中，点击体验很差。
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Ehall2PersonalDataItem.displayIcon(item.wid),
                size: 15,
                color: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  item.displayTitle,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            item.displayMainInfo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          // 小字这一行**始终占位**，没有内容时放一个空格。
          //
          // 只把 if 判断去掉是不够的：`Text('')` 的高度是 0，占不住这一行；
          // 放一个空格才有真实行高。这样数据回来时条目不会突然长高，
          // 上下两块半屏的对齐也不会跟着跳。
          Text(
            item.displaySubInfo.isEmpty ? ' ' : item.displaySubInfo,
            maxLines: item.wid == 'dorm-energy' ? 8 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// 打开外部链接；先把当前弹窗关掉，失败时提示并写诊断日志。
///
/// 「邮箱」「校园网」两个条目的弹窗共用。[Navigator] 与 [ScaffoldMessenger]
/// 在 await 之前捕获，避免跨异步间隙使用 BuildContext。
Future<void> _openExternalLink(
  BuildContext context,
  String url,
  String action,
) async {
  final dependencies = AppScope.of(context);
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  dependencies.diagnostics.addAction(action, detail: url);
  navigator.pop();
  final ok = await dependencies.links.open(url);
  if (ok) return;
  dependencies.diagnostics.addAction('$action  失败', detail: url, isError: true);
  AppToast.showOn(messenger, '链接打开失败，请检查是否可用浏览器', error: true);
}

/// 校园网条目点击弹窗：认证、充值、账单三个指引。
///
/// 充值入口在微信企业号里，应用给不出链接，那一项只做说明、不可点。
class _CampusNetworkDialog extends StatelessWidget {
  const _CampusNetworkDialog({
    required this.item,
    this.onOpenAuth,
    this.onOpenBill,
  });

  final Ehall2PersonalDataItem item;
  final VoidCallback? onOpenAuth;
  final VoidCallback? onOpenBill;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 12, 24, 16),
      title: Row(
        children: [
          Icon(
            Icons.wifi_rounded,
            size: 20,
            color: AppColors.accentDeep(context),
          ),
          const SizedBox(width: 8),
          Text(
            '校园网',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 余额在个人页的条目上已经显示，这里不再重复——加载中 / 暂无数据时
          // 点进来也不会看到占位文字被当成余额。
          _EmailDialogOption(
            icon: Icons.wifi_tethering_rounded,
            title: '校园网认证',
            description: '连上校园网后打开 m.njust.edu.cn 完成认证。',
            onTap: onOpenAuth,
          ),
          const SizedBox(height: 10),
          _EmailDialogOption(
            icon: Icons.payments_rounded,
            title: '校园网充值',
            description: '在微信企业号里找「校园网充值」进行充值。',
            // 充值入口在微信里，给不出链接：只做说明，不可点。
          ),
          const SizedBox(height: 10),
          _EmailDialogOption(
            icon: Icons.receipt_long_rounded,
            title: '账单详情',
            description: '打开自助服务，查看流量使用与缴费明细。',
            onTap: onOpenBill,
          ),
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: textSecondary),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

/// 邮箱条目点击弹窗：引导自助开户或直接登录学校邮箱。
class _EmailDialog extends StatelessWidget {
  const _EmailDialog({
    required this.item,
    this.onOpenPortal,
    this.onOpenMailbox,
    this.onOpenAccountSecurity,
  });

  final Ehall2PersonalDataItem item;
  final VoidCallback? onOpenPortal;
  final VoidCallback? onOpenMailbox;
  final VoidCallback? onOpenAccountSecurity;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 12, 24, 16),
      title: Row(
        children: [
          Icon(
            Icons.mail_outline_rounded,
            size: 20,
            color: AppColors.accentDeep(context),
          ),
          const SizedBox(width: 8),
          Text(
            '邮箱',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.isMailBound
                ? '已绑定 ${item.extraInfo}${item.mainInfo.isEmpty ? '' : '，${item.mainInfo}'}。'
                : '尚未绑定学校邮箱。绑定后，个人页这里会显示未读邮件提醒。',
            style: TextStyle(fontSize: 14, height: 1.45, color: textSecondary),
          ),
          const SizedBox(height: 12),
          // 已绑定时不再显示「去绑定」——绑定动作已无意义，只留申请与登录入口；
          // 未绑定时三个入口全列出，到底该绑定、该申请还是直接登录由用户自行判断，
          // 应用只提供直达链接。
          if (!item.isMailBound) ...[
            _EmailDialogOption(
              icon: Icons.link_rounded,
              title: '去绑定',
              description: '在统一身份认证「账号安全」中绑定邮箱。',
              onTap: onOpenAccountSecurity,
            ),
            const SizedBox(height: 10),
          ],
          _EmailDialogOption(
            icon: Icons.app_registration_rounded,
            title: '去申请 edu.cn 邮箱',
            description: '打开智慧理工服务门户，搜索「邮箱开户」自助申请。',
            onTap: onOpenPortal,
          ),
          const SizedBox(height: 10),
          _EmailDialogOption(
            icon: Icons.open_in_new_rounded,
            title: '登录学校邮箱',
            description: '已有邮箱？直接打开 mail.njust.edu.cn 登录查看。',
            onTap: onOpenMailbox,
          ),
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: textSecondary),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

/// 弹窗里的可点击选项行：图标 + 标题 + 一句说明。
class _EmailDialogOption extends StatelessWidget {
  const _EmailDialogOption({
    required this.icon,
    required this.title,
    required this.description,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.accentDeep(context)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              // 纯说明、点不动的条目（如「校园网充值」只有操作路径、没有链接）
              // 不显示箭头，免得看起来像可点却没反应。
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppColors.textSecondary(context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.divider(context), width: 0.8),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectInfoTile extends StatelessWidget {
  const _SelectInfoTile({
    required this.label,
    required this.values,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final List<String> values;
  final String? selected;
  final bool enabled;
  final Future<void> Function(String value) onChanged;

  @override
  Widget build(BuildContext context) {
    // 当前生效学期可能来自缓存或服务端回退值，未必出现在列表中，
    // 补齐后才能正确回显，避免下拉框显示为空。
    final options = <String>[...values];
    final current = selected?.trim() ?? '';
    if (current.isNotEmpty && !options.contains(current)) {
      options.insert(0, current);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.divider(context), width: 0.8),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 22,
              child: options.isEmpty
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '暂无学期列表',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : SemesterSelector(
                      value: options,
                      selected: current.isEmpty ? null : current,
                      onChanged: enabled
                          ? (semesterName) {
                              onChanged(semesterName);
                            }
                          : null,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InputField extends StatefulWidget {
  const _InputField({
    required this.label,
    required this.controller,
    this.obscure = false,
    this.focusNode,
  });

  final String label;
  final TextEditingController controller;
  final bool obscure;
  final FocusNode? focusNode;

  @override
  State<_InputField> createState() => _InputFieldState();
}

class _InputFieldState extends State<_InputField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    // 未聚焦时也要看得见输入框：此前这里用 `cardSoft`（#F7F4FF）填充、四边无
    // 描边，而登录页底色是 #F8F4FF，两者只差一个色阶，输入框在屏幕上等于
    // 不存在，用户只看到一行浮着的 label（与 app_field.dart 顶部记录的是同一
    // 个问题）。改用全项目统一的 `appFieldDecoration`：cardSoft 填充 + divider
    // 常驻描边 + 聚焦主色描边。
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      obscureText: widget.obscure && _obscured,
      style: AppFieldMetrics.textStyle(context),
      decoration: appFieldDecoration(
        context,
        labelText: widget.label,
        suffixIcon: widget.obscure
            ? IconButton(
                tooltip: _obscured ? '显示密码' : '隐藏密码',
                onPressed: () {
                  setState(() {
                    _obscured = !_obscured;
                  });
                  AppScope.of(
                    context,
                  ).diagnostics.addAction(_obscured ? '隐藏密码' : '显示密码');
                },
                color: AppColors.textSecondary(context),
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: AppFieldMetrics.iconSize,
                ),
              )
            : null,
      ),
    );
  }
}

/// 「强制登录」开关：遇到单处登录提示时直接继续，不再询问。
///
/// 只有账号开启了单处登录、且已有其它会话时才会走到这条提示；没开启时
/// 这个开关不起任何作用，所以文案只描述「跳过提示」，不谈踢出。
class _ForceSingleSessionOption extends StatelessWidget {
  const _ForceSingleSessionOption({
    required this.value,
    required this.onChanged,
    required this.onShowHelp,
    required this.onOpenRetrievePassword,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  /// 点「?」时展示完整前因后果。
  final VoidCallback onShowHelp;

  /// 同一行右侧的「找回密码」链接。
  final VoidCallback onOpenRetrievePassword;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    final linkColor = AppColors.accentDeep(context);
    return Row(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => onChanged(!value),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                value: value,
                onChanged: (checked) => onChanged(checked ?? false),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                activeColor: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 2),
              Text(
                '强制登录',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: onShowHelp,
          tooltip: '了解这项设置',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(
            Icons.help_outline_rounded,
            size: 16,
            color: textSecondary,
          ),
        ),
        // 找回密码与强制登录同处一行，靠右放置，避免登录按钮下方再堆一行文字。
        const Spacer(),
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onOpenRetrievePassword,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              '找回密码',
              style: TextStyle(
                fontSize: 12,
                color: linkColor,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
                decorationColor: linkColor,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 登录失败（疑似「账号密码错误 / 账户未激活」）时的排查提醒。
///
/// 只做静态引导：提示用户自行前往 IDS 检查账户状态与「单浏览器登录」偏好，
/// 应用不访问偏好设置、也不代为修改任何设置（隐私边界，见
/// [IdsLoginFailureHint] 的说明）。
class _IdsFailureReminders extends StatelessWidget {
  const _IdsFailureReminders({
    required this.onOpenHome,
    required this.onOpenPreferences,
  });

  final VoidCallback onOpenHome;
  final VoidCallback onOpenPreferences;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final linkColor = AppColors.accentDeep(context);
    final accent = isDark ? AppColors.warning(context) : const Color(0xFFB45309);
    final baseStyle = TextStyle(
      fontSize: 12,
      height: 1.5,
      color: AppColors.textSecondary(context),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFFFF7E8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFF0D9A6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tips_and_updates_outlined, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                '排查建议',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              style: baseStyle,
              children: [
                const TextSpan(text: '1. 请在 '),
                _linkSpan('ids.njust.edu.cn', linkColor, onOpenHome),
                const TextSpan(text: ' 登录检查账户是否可用（已激活、未冻结、未锁定）。'),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              style: baseStyle,
              children: [
                const TextSpan(
                  text:
                      '2. 请前往统一身份认证「个人中心 → 偏好设置」，检查是否'
                      '开启了「只能在一个浏览器上登录，只保留最新登录页面，'
                      '其余将退出登录」选项；若已开启，请自行取消勾选后再试：',
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          GestureDetector(
            onTap: onOpenPreferences,
            child: Text(
              IdsLoginFailureHint.preferencesUrl,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: linkColor,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static WidgetSpan _linkSpan(String text, Color color, VoidCallback onTap) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: GestureDetector(
        onTap: onTap,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: color,
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
  }
}

/// 「单处登录提示」的 Material 标准弹窗。
///
/// 不自动踢人：用户可以先关掉 IDS 的「只能在一个浏览器上登录」设置，或者
/// 明确点击「继续登录」再提交 continue。
class _SingleSessionDialog extends StatefulWidget {
  const _SingleSessionDialog({
    required this.canContinue,
    required this.form,
    required this.ipLocationOf,
  });

  final bool canContinue;
  final IdsSingleSessionForm? form;
  final Future<String?> Function(String ip) ipLocationOf;

  @override
  State<_SingleSessionDialog> createState() => _SingleSessionDialogState();
}

class _SingleSessionDialogState extends State<_SingleSessionDialog> {
  final _scrollController = ScrollController();
  final Map<String, Future<String?>> _ipLocations = {};
  bool _remember = false;

  @override
  void initState() {
    super.initState();
    // 同一个 IP 只查一次。查询在后台进行，卡片先显示脱敏 IP，
    // 属地回来后再替换；用户点「踢出并继续登录」不需要等网络。
    final sessions = widget.form?.sessions ?? const <IdsSingleSessionEntry>[];
    for (final session in sessions) {
      final ip = session.ip.trim();
      if (ip.isEmpty) continue;
      _ipLocations.putIfAbsent(ip, () => widget.ipLocationOf(ip));
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _close(_SingleSessionAction action) {
    Navigator.of(context).pop((action: action, remember: _remember));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sessions = widget.form?.sessions ?? const <IdsSingleSessionEntry>[];
    // 正文按「一段一件事」拆开，段落间距 10dp；整段挤在一起时阅读时容易
    // 分不清哪句是限制、哪句是副作用。
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.5);
    final noteStyle = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      height: 1.5,
    );

    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      icon: Icon(Icons.login_outlined, color: AppColors.accentDeep(context)),
      title: const Text(IdsSingleSessionHint.title),
      content: Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scrollController,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(IdsSingleSessionHint.introLead, style: bodyStyle),
              const SizedBox(height: 8),
              // 这段是两句话的完整说明，不再整段加粗：M3 的正文强调靠文案
              // 顺序，整段 bold 反而更难读。
              Text(IdsSingleSessionHint.introEmphasis, style: bodyStyle),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  style: bodyStyle,
                  children: [
                    const TextSpan(text: '如您对账号安全没有特殊需求，推荐您 '),
                    _closeSingleSessionSpan(
                      context,
                      () => _close(_SingleSessionAction.openPreferences),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                IdsSingleSessionHint.activeSessionsTitle,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              if (sessions.isNotEmpty) ...[
                for (final session in sessions)
                  _SingleSessionEntryCard(
                    entry: session,
                    location:
                        _ipLocations[session.ip.trim()] ??
                        Future<String?>.value(null),
                  ),
              ] else
                Text(IdsSingleSessionHint.noSessionDetail, style: noteStyle),
              const SizedBox(height: 8),
              Text(IdsSingleSessionHint.sessionQuotaNote, style: noteStyle),
              if (!widget.canContinue) ...[
                const SizedBox(height: 8),
                Text(
                  IdsSingleSessionHint.continueUnavailable,
                  style: noteStyle,
                ),
              ],
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _remember = !_remember),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: _remember,
                        onChanged: (value) =>
                            setState(() => _remember = value ?? false),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        activeColor: AppColors.accentDeep(context),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          IdsSingleSessionHint.rememberLabel,
                          style: bodyStyle?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _close(_SingleSessionAction.cancel),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: widget.canContinue
              ? () => _close(_SingleSessionAction.continueLogin)
              : null,
          child: const Text(IdsSingleSessionHint.continueAction),
        ),
      ],
    );
  }
}

/// 句内链接「关闭单处登录」：「单处登录提示」与「强制登录」说明共用。
InlineSpan _closeSingleSessionSpan(BuildContext context, VoidCallback onTap) {
  final linkColor = AppColors.accentDeep(context);
  return WidgetSpan(
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
    child: GestureDetector(
      onTap: onTap,
      child: Text(
        IdsSingleSessionHint.closeAction,
        style: TextStyle(
          fontSize: 14,
          color: linkColor,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationColor: linkColor,
        ),
      ),
    ),
  );
}

/// 弹窗里的单条活跃会话：IP 属地（或脱敏 IP）/ 浏览器 / 登录时间 / 认证类型。
class _SingleSessionEntryCard extends StatelessWidget {
  const _SingleSessionEntryCard({required this.entry, required this.location});

  final IdsSingleSessionEntry entry;
  final Future<String?> location;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final secondary = theme.textTheme.labelSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      height: 1.3,
    );
    // 一条会话压成两行：属地/脱敏 IP + 认证类型一行，浏览器与时间一行。
    // 原来四项各占一行，两三条设备就会把弹窗撑满。
    final detail = [
      if (entry.browser.isNotEmpty) entry.browser,
      if (entry.loginTime.isNotEmpty) entry.loginTime,
    ].join('  ');
    // 完整地址只用于发起属地查询，界面上一律不出现；查不到属地时退回
    // 只保留网段的脱敏 IP，用户不会直接看到转发服务器地址。
    final maskedIp = maskIpAddress(entry.ip);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.devices_rounded,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FutureBuilder<String?>(
                  future: location,
                  builder: (context, snapshot) => Text(
                    IdsSingleSessionHint.ipLocationLabel(
                      snapshot.hasError ? null : snapshot.data,
                      maskedIp,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
              if (entry.authType.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(entry.authType, style: secondary),
              ],
            ],
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: secondary,
            ),
          ],
        ],
      ),
    );
  }
}

enum _SingleSessionAction { cancel, openPreferences, continueLogin }

/// 单处登录弹窗的返回值：用户选择的动作 + 是否勾选了「记住选择」。
typedef _SingleSessionResult = ({_SingleSessionAction action, bool remember});

/// 网页代理失败时的排查提醒（文案见 [WebProxyFailureHint]）。
///
/// 这类故障的原因在服务端，用户端怎么操作都不会好，所以只做两件事：
/// 说清「不是你的账号问题」，并给一个反馈入口（QQ 群）。
class _WebProxyFailureReminders extends StatelessWidget {
  const _WebProxyFailureReminders({
    required this.kind,
    required this.onOpenGroup,
  });

  final WebProxyFailureKind kind;
  final VoidCallback onOpenGroup;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final linkColor = AppColors.accentDeep(context);
    final accent = isDark ? AppColors.warning(context) : const Color(0xFFB45309);
    final baseStyle = TextStyle(
      fontSize: 12,
      height: 1.5,
      color: AppColors.textSecondary(context),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFFFF7E8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFF0D9A6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_off_outlined, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                '网页代理异常',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(WebProxyFailureHint.message(kind), style: baseStyle),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              style: baseStyle,
              children: [
                const TextSpan(text: '问题反馈：'),
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: GestureDetector(
                    onTap: onOpenGroup,
                    child: Text(
                      '反馈群',
                      style: TextStyle(
                        fontSize: 12,
                        color: linkColor,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 登录卡片当前展示哪一种方式。
enum _LoginMode { account, qr }

/// 免密登录面板：把二维码授权链接交给用户，并轮询授权状态。
///
/// 二维码登录的本质是把 CAS 的「手机确认」环节搬到用户自己手机上：链接在
/// 手机浏览器/微信里打开、点确认，App 这边轮询到状态 1 后提交表单即可完成。
///
/// 它是登录卡片的**第二屏**而不是弹窗：免密是一整套流程（四步说明 + 链接 +
/// 状态），塞进半屏弹层会很挤，也容易被误关。
class _QrLoginPanel extends StatefulWidget {
  const _QrLoginPanel({
    super.key,
    required this.viewModel,
    required this.onSwitchToPassword,
  });

  final LoginViewModel viewModel;

  /// 底部「密码登录」：切回账密表单。
  final VoidCallback onSwitchToPassword;

  @override
  State<_QrLoginPanel> createState() => _QrLoginPanelState();
}

class _QrLoginPanelState extends State<_QrLoginPanel> {
  String? _link;

  /// 链接生成时刻：剪贴板里的「生成时间」固定用它，重复复制不会变。
  DateTime? _generatedAt;
  String _deviceModel = '这台设备';
  String _status = '';
  Timer? _timer;
  bool _busy = false;
  bool _savingCard = false;
  bool _expired = false;
  int _elapsedSeconds = 0;

  /// 当前进行到第几步（0 起步），驱动步骤清单的图标与文字状态。
  int _step = 0;

  /// 用户取消了系统分享：此时给出手动粘贴的兜底提示。
  bool _shareCancelled = false;

  /// 发起授权时的公网 IP 与归属地：写进安全提醒，便于用户判断是否本人操作。
  String? _clientIp;
  String? _ipLocation;

  /// 离屏卡片：分享时把它截图成 PNG。
  final GlobalKey _cardKey = GlobalKey();

  /// 只有手机端才有「分享到微信」这条路径；Web 与桌面端改为直接展示二维码。
  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    unawaited(_loadDeviceModel());
  }

  Future<void> _loadDeviceModel() async {
    final model = await DeviceModelService.model();
    if (!mounted) return;
    setState(() => _deviceModel = model);
  }

  Future<void> _requestLink() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _expired = false;
      _shareCancelled = false;
      _step = 0;
      _status = '正在向教务申请授权码…';
    });
    final uuid = await widget.viewModel.startQrLogin();
    if (!mounted) return;
    if (uuid == null) {
      setState(() {
        _busy = false;
        _status = '获取失败，请稍后重试';
      });
      return;
    }
    _generatedAt = DateTime.now();
    // IP 与归属地只用于安全提醒：拿不到就不写，绝不阻塞分享。
    // 必须先取到再拼链接——确认页要把它们显示出来。
    _clientIp = await widget.viewModel.fetchClientIp();
    final ip = _clientIp;
    _ipLocation = ip == null
        ? null
        : await widget.viewModel.fetchIpLocation(ip);
    if (!mounted) return;
    final link = _shareLink(uuid);
    final text = _clipboardText(link);
    // 剪贴板作为保底：分享失败或被取消时用户仍能自己粘贴。
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _link = link;
      _step = 1;
      _status = _isMobile ? '已复制链接，可分享到微信' : '已生成二维码，请用手机扫码';
    });
    _startPolling();
    // Web 与桌面端没有可用的系统分享目标，调起来只会失败一次再弹「分享失败」，
    // 对这两种平台直接跳过，二维码已经渲染在面板里了。
    if (_isMobile) {
      await _shareCard(text);
    }
  }

  /// 把当前登录卡片渲染成 PNG；尚未排版完成时等待一帧。
  Future<Uint8List?> _captureCardPng() async {
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted) return null;
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  /// 保存登录卡片图片，不自动打开分享面板。
  Future<void> _saveCard() async {
    if (_savingCard || _link == null) return;
    setState(() => _savingCard = true);
    try {
      final bytes = await _captureCardPng();
      if (!mounted) return;
      if (bytes == null) {
        AppToast.show(context, '生成登录卡片失败，请重试', error: true);
        return;
      }
      final result = await saveImageToGallery(
        bytes: bytes,
        fileName: '梨课程免密登录.png',
        sourceUrl: '',
        mimeType: 'image/png',
      );
      if (!mounted) return;
      final text = _clipboardText(_link!);
      AppToast.show(
        context,
        result.message,
        duration: const Duration(seconds: 5),
        action: result.saved
            ? SnackBarAction(
                label: '分享',
                onPressed: () => unawaited(_shareCard(text)),
              )
            : null,
      );
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        '保存登录卡片失败：${error.toString().replaceFirst('Exception: ', '')}',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _savingCard = false);
    }
  }

  /// 分享登录卡片（二维码 + 全部说明）；拿不到二维码时退回纯文本。
  Future<void> _shareCard(String text) async {
    try {
      final bytes = await _captureCardPng();
      if (!mounted) return;
      if (bytes == null) {
        await _shareText(text);
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes, name: '梨课程免密登录.png', mimeType: 'image/png'),
          ],
          fileNameOverrides: const ['梨课程免密登录.png'],
          text: text,
          subject: '梨课程免密登录',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.dismissed) {
        setState(() => _shareCancelled = true);
      }
    } catch (_) {
      if (!mounted) return;
      await _shareText(text);
    }
  }

  /// 分享出去的就是 CAS 官方的扫码确认页。
  ///
  /// 曾经在这外面套过一层自建静态页（`course.njust.store/login-auth.html`）：
  /// 用 URL 参数展示发起设备与有效期，再用前端 HMAC 签名防篡改。那层已经去掉——
  /// 密钥写死在公开页面里等于没有，还多一个「代码发了、页面没发」的部署依赖，
  /// 也让用户在非学校域名上点「确认登录」。官方链接本身就会要求已登录的统一
  /// 身份认证账号确认，多包一层只是多一个故障点。
  String _shareLink(String uuid) => widget.viewModel.qrLoginLink(uuid);

  /// 拉起系统分享面板（微信用「发送给朋友 → 文件传输助手」即可）。
  Future<void> _shareText(String text) async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      final result = await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: '梨课程免密登录',
          // iPad 必须有锚点矩形，否则系统分享会崩。
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.dismissed) {
        setState(() => _shareCancelled = true);
      }
    } catch (_) {
      // 分享不可用（桌面 / Web / 无可用目标）：内容已经在剪贴板里，给出手动粘贴提示。
      if (!mounted) return;
      setState(() => _shareCancelled = true);
    }
  }

  /// 复制到剪贴板的完整说明：链接、生成时间、有效期与设备核对提醒。
  ///
  /// 用户多半会把链接粘到微信里再点开，所以必须写清「是谁在登录哪台设备」，
  /// 否则被转发后对方无从判断。
  String _clipboardText(String link) {
    String two(int value) => value.toString().padLeft(2, '0');
    // 固定按 UTC+8 展示：设备时区不一致时，用户对不上「什么时候生成的」。
    final utc8 = (_generatedAt ?? DateTime.now()).toUtc().add(
      const Duration(hours: 8),
    );
    final stamp =
        '${utc8.year}-${two(utc8.month)}-${two(utc8.day)} '
        '${two(utc8.hour)}:${two(utc8.minute)}:${two(utc8.second)}'
        '（UTC+8）';
    return '请用微信扫一扫打开下面的链接，按提示确认登录：\n\n'
        '$link\n'
        '-------\n\n'
        '生成时间：$stamp\n\n'
        '链接约 2 分钟内有效，请尽快访问。\n\n'
        '${_clientIp == null && _ipLocation == null ? '' : '本次授权申请自：${_ipLocation ?? '未知地区'}${_clientIp == null ? '' : '（IP $_clientIp）'}\n\n'}'
        '安全提醒\n\n'
        '打开链接将授权您的 南京理工大学统一身份认证账号 登录到'
        '「$_deviceModel」设备上的梨课程 APP 中。请确认确属您本人操作。'
        '若链接由他人发送给您，或设备名称与你的实际设备不符，'
        '请勿点击，以免账号被他人盗用。';
  }

  void _startPolling() {
    _timer?.cancel();
    _elapsedSeconds = 0;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!mounted || _expired) return;
      _elapsedSeconds += 2;
      // 教务侧的授权码约 2 分钟失效（实测 65 秒仍有效、195 秒已返回 3），
      // 本地超时对齐到 120 秒，避免用户对着一条已经作废的链接干等。
      if (_elapsedSeconds > 120) {
        _markExpired();
        return;
      }
      final status = await widget.viewModel.pollQrLoginStatus();
      if (!mounted || _expired) return;
      switch (status) {
        case 1:
          _timer?.cancel();
          setState(() {
            _step = 3;
            _status = '已确认，正在提交授权…';
          });
          final ok = await widget.viewModel.loginWithQrCode();
          if (!mounted) return;
          if (ok) {
            // 登录成功后 isLoggedIn 变真，整张卡片会切到账号面板，
            // 这里只补一句结果提示。
            AppToast.show(context, '登录成功，已同步课表与成绩');
          } else {
            setState(() => _status = widget.viewModel.lastError ?? '登录失败，请重试');
          }
        case 2:
          setState(() {
            _step = 2;
            _status = '已扫描，等待你点击「确认登录」';
          });
        case 3:
          _markExpired();
      }
    });
  }

  void _markExpired() {
    _timer?.cancel();
    widget.viewModel.cancelQrLogin();
    if (!mounted) return;
    setState(() {
      _expired = true;
      _step = 0;
      _status = '授权码已失效，请重新获取';
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.viewModel.cancelQrLogin();
    super.dispose();
  }

  static const _qrSteps = [
    '点击「获取链接」并发送给「文件传输助手」',
    '在微信「文件传输助手」对话框中打开链接',
    '点击页面上的「确认登录」',
    '返回梨课程，自动完成登录',
  ];

  /// 第 [index] 步的状态：0 未开始、1 当前、2 已完成。
  ///
  /// 第 2、3 步合成一个阶段：粘贴与点击是连续动作，App 感知不到中间事件，
  /// 硬拆会让第 2 步永远不推进。
  int _stateOf(int index) {
    switch (_step) {
      case 0:
        return index == 0 ? 1 : 0;
      case 1:
        if (index == 0) return 2;
        return index <= 2 ? 1 : 0;
      case 2:
        return index <= 2 ? 2 : 1;
      default:
        return 2;
    }
  }

  Widget _buildStepRow(int index, Color textSecondary) {
    final state = _stateOf(index);
    final color = state == 0
        ? AppColors.divider(context)
        : AppColors.accentDeep(context);
    final textColor = state == 0
        ? textSecondary
        : (state == 1 ? AppColors.textPrimary(context) : textSecondary);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            state == 2
                ? Icons.check_circle_rounded
                : (state == 1
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
            size: 16,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${index + 1}. ${_qrSteps[index]}',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: textColor,
                fontWeight: state == 1 ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    // 固定高度 + 固定底栏：按钮和「或」永远贴在卡片底部，
    // 上面的状态、链接再长也不会把按钮推得上下跳。
    return SizedBox(
      height: 404,
      child: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 别让用户以为它和账密登录一样能一直免登：扫码拿到的
                      // 会话没有长效票据兜底，过期就只能重新扫。写在标题上面，
                      // 进来第一眼就能看到，不至于扫完才发现要反复扫。
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.placeholderTint(context),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.science_outlined,
                              size: 15,
                              color: textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '试验功能：免密登录无法自动重登，重启或隔一段时间后'
                                '可能需重新扫码。日常建议用账号密码登录'
                                '（可 30 天免登录）。',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.45,
                                  color: textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '免密登录',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '在手机上打开链接并点击确认，无需输入密码。',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (var index = 0; index < _qrSteps.length; index++)
                        _buildStepRow(index, textSecondary),
                      if (_status.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          _status,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                      if (_shareCancelled && _isMobile) ...[
                        const SizedBox(height: 4),
                        Text(
                          '分享失败？请手动粘贴到文件传输助手并点击链接',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                      if (_link != null) ...[
                        const SizedBox(height: 10),
                        // 链接本身就能扫：Web / 桌面端没有分享目标，二维码是唯一
                        // 顺手的路径，必须在面板里直接画出来，而不是只给一串链接。
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE6E3F2),
                              ),
                            ),
                            child: QrImageView(
                              data: _link!,
                              size: 132,
                              backgroundColor: Colors.white,
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Center(
                          child: Text(
                            '用手机扫码，或在手机上打开下方链接',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.4,
                              color: textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          _link!,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                      if (_ipLocation != null || _clientIp != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          '本次授权申请自：${_ipLocation ?? '未知地区'}'
                          '${_clientIp == null ? '' : '（IP $_clientIp）'}',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : () => unawaited(_requestLink()),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accentButtonSurface(context),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    _link == null
                        ? (_isMobile ? '获取链接' : '生成二维码')
                        : (_expired ? '重新获取' : (_isMobile ? '再次分享' : '刷新二维码')),
                  ),
                ),
              ),
              if (_link != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _savingCard || _busy
                        ? null
                        : () => unawaited(_saveCard()),
                    icon: Icon(
                      kIsWeb ? Icons.download_rounded : Icons.save_alt_rounded,
                      size: 18,
                    ),
                    label: Text(
                      _savingCard ? '正在保存…' : (kIsWeb ? '下载登录卡片' : '保存登录卡片'),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.divider(context),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      '或',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ),
                  Expanded(
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.divider(context),
                    ),
                  ),
                ],
              ),
              Center(
                child: TextButton.icon(
                  onPressed: widget.viewModel.isLoading
                      ? null
                      : widget.onSwitchToPassword,
                  icon: const Icon(Icons.password_rounded, size: 18),
                  label: const Text('密码登录'),
                ),
              ),
            ],
          ),
          // 离屏卡片：放在屏幕外，仅用于截图成 PNG 分享，不参与可见布局。
          if (_link != null)
            Positioned(
              left: -1400,
              top: 0,
              child: RepaintBoundary(
                key: _cardKey,
                child: _QrShareCard(
                  link: _link!,
                  deviceModel: _deviceModel,
                  generatedAt: _generatedAt,
                  location: _ipLocation,
                  clientIp: _clientIp,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 分享用的登录卡片：二维码 + 链接 + 时间 + 归属地 + 安全提醒。
///
/// 微信只会取图片、丢掉文本，所以卡片必须自带全部信息。
class _QrShareCard extends StatelessWidget {
  const _QrShareCard({
    required this.link,
    required this.deviceModel,
    required this.generatedAt,
    this.location,
    this.clientIp,
  });

  final String link;
  final String deviceModel;
  final DateTime? generatedAt;
  final String? location;
  final String? clientIp;

  @override
  Widget build(BuildContext context) {
    String two(int value) => value.toString().padLeft(2, '0');
    final t = (generatedAt ?? DateTime.now()).toUtc().add(
      const Duration(hours: 8),
    );
    final stamp =
        '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}（UTC+8）';
    final secondary = TextStyle(
      fontSize: 10,
      height: 1.5,
      color: const Color(0xFF5A6270),
    );
    final brandGradient = brandGradientFromAccent(
      Theme.of(context).colorScheme.primary,
    );
    return Container(
      width: 320,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 品牌色头部：这张图会被转发到微信里，第一眼要看得出是「梨课程」的
          // 授权页，而不是一张来路不明的二维码。
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: brandGradient,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '梨课程  扫码登录',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '用微信扫一扫，在手机上确认登录',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE6E3F2)),
                    ),
                    // 本地生成二维码：不额外请求教务，也不受 Referer / Cookie 影响。
                    child: QrImageView(
                      data: link,
                      size: 176,
                      backgroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    '扫不出来时，可在微信里打开下方链接',
                    textAlign: TextAlign.center,
                    style: secondary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(link, style: secondary),
                const SizedBox(height: 10),
                Container(height: 0.6, color: const Color(0xFFE6E3F2)),
                const SizedBox(height: 10),
                Text('生成时间：$stamp', style: secondary),
                Text('链接约 2 分钟内有效，请尽快访问。', style: secondary),
                if (location != null || clientIp != null)
                  Text(
                    '本次授权申请自：${location ?? '未知地区'}'
                    '${clientIp == null ? '' : '（IP $clientIp）'}',
                    style: secondary,
                  ),
                const SizedBox(height: 10),
                const Text(
                  '安全提醒',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1F2430),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '打开链接将授权您的 南京理工大学统一身份认证账号 登录到'
                  '「$deviceModel」设备上的梨课程 APP 中。请确认确属您本人操作。'
                  '若链接由他人发送给您，或设备名称与你的实际设备不符，'
                  '请勿点击，以免账号被他人盗用。',
                  style: secondary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 登录说明：统一身份认证的网址可点击直接打开。
class _IdsPortalHint extends StatelessWidget {
  const _IdsPortalHint({required this.url, required this.onOpen});

  final String url;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final linkColor = AppColors.accentDeep(context);
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: AppColors.textSecondary(context),
        ),
        children: [
          const TextSpan(text: '请使用统一身份认证（'),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: onOpen,
              child: Text(
                url,
                style: TextStyle(
                  fontSize: 12,
                  color: linkColor,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                  decorationColor: linkColor,
                ),
              ),
            ),
          ),
          const TextSpan(text: '）的账号密码。'),
        ],
      ),
    );
  }
}
