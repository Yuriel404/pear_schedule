import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../viewmodels/root_view_model.dart';
import 'apps_page.dart';
import 'login_page.dart';
import 'schedule_page.dart';

class RootPage extends StatefulWidget {
  const RootPage({super.key});

  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> {
  late final AppViewModel viewModel = AppScope.of(context).root;

  bool _agreementDialogVisible = false;
  bool _agreementDeclined = false;

  /// 记录上次点击底部「课表」的时间，用于检测双击。
  DateTime? _lastScheduleTap;

  @override
  void initState() {
    super.initState();
    viewModel.addListener(_handleLoginStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowAgreementDialog();
    });
  }

  @override
  void dispose() {
    viewModel.removeListener(_handleLoginStateChanged);
    super.dispose();
  }

  void _handleLoginStateChanged() {
    _maybeShowAgreementDialog();
  }

  void _maybeShowAgreementDialog() {
    if (!mounted ||
        _agreementDialogVisible ||
        _agreementDeclined ||
        !viewModel.hasCheckedStartup ||
        viewModel.hasAcceptedUserAgreement) {
      return;
    }
    _agreementDialogVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final accepted =
          await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) {
              return AlertDialog(
                backgroundColor: AppColors.card(context),
                title: const Text('使用协议'),
                content: const SingleChildScrollView(
                  child: Text(
                    '请在使用本应用前仔细阅读以下内容：\n\n'
                    '1. 本应用为非官方课程表工具，仅用于个人学习信息查询、整理与展示，不代表学校或任何官方机构。\n\n'
                    '2. 为实现登录、课表、成绩、考试安排等功能，本应用可能在本地处理和保存你主动输入的账号、密码与登录会话凭据（用于下次启动免重复登录），以及学校系统返回的姓名、学号、课表、成绩、考试安排等信息。\n\n'
                    '3. 上述数据默认仅用于本应用内的登录验证、信息展示、缓存和个性化设置，不会主动上传至开发者服务器；但版本检测、图片加载及学校系统访问等功能会产生必要的网络请求。\n\n'
                    '4. 本应用展示的数据来源于学校相关系统或用户自行输入内容，开发者不保证数据始终实时、完整或绝对准确，请以学校官方通知和系统信息为准。\n\n'
                    '5. 因学校系统调整、统一认证策略变化、接口失效、网络异常、验证码机制、第三方资源问题或不可抗力导致的功能异常、登录失败或数据缺失，本应用不承担责任。\n\n'
                    '6. 用户应妥善保管个人账号、密码及设备安全。因用户自行泄露账号、借用他人账号、在不安全环境中使用或进行不当操作造成的后果，由用户自行承担。\n\n'
                    '7. 用户不得利用本应用从事任何违法违规行为，不得破坏、绕过或滥用学校相关系统及本应用功能。\n\n'
                    '8. 点击“同意并继续”即表示你已阅读、理解并同意本隐私政策与免责声明；若不同意，则无法继续使用本应用。',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('不同意'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('同意并继续'),
                  ),
                ],
              );
            },
          ) ??
          false;
      _agreementDialogVisible = false;
      if (!mounted) {
        return;
      }
      if (accepted) {
        await viewModel.acceptUserAgreement();
        return;
      }
      setState(() {
        _agreementDeclined = true;
      });
      await SystemNavigator.pop();
    });
  }

  Widget _buildAgreementBlockedPage(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.gpp_maybe_outlined,
                  size: 44,
                  color: AppColors.textSecondary(context),
                ),
                const SizedBox(height: 16),
                Text(
                  '未同意使用协议，当前无法使用应用。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: SystemNavigator.pop,
                  child: const Text('退出应用'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _currentPage() {
    switch (viewModel.currentIndex) {
      case 0:
        return const AppsPage();
      case 1:
        return const SchedulePage();
      case 2:
        return const LoginPage();
      default:
        return const SchedulePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        if (!viewModel.hasCheckedStartup) {
          return const Scaffold(
            body: SafeArea(child: Center(child: CircularProgressIndicator())),
          );
        }
        if (!viewModel.hasAcceptedUserAgreement || _agreementDeclined) {
          return _buildAgreementBlockedPage(context);
        }
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                // 首帧之后才开始的自动同步：用细进度条提示，不阻塞界面。
                SizedBox(
                  height: 2,
                  child: viewModel.isAutoSyncing
                      ? const LinearProgressIndicator(minHeight: 2)
                      : null,
                ),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey(viewModel.currentIndex),
                    child: _currentPage(),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(6, 0, 6, 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BottomNavigationBar(
                currentIndex: viewModel.currentIndex,
                type: BottomNavigationBarType.fixed,
                backgroundColor: AppColors.navBackground(context),
                selectedItemColor: AppColors.primaryDeep,
                unselectedItemColor: AppColors.textSecondary(context),
                selectedFontSize: 12,
                unselectedFontSize: 12,
                onTap: (index) {
                  // 双击底部「课表」标签：快速回到开学日期推算的当前周。
                  if (index == 1) {
                    final now = DateTime.now();
                    final isDoubleTap = _lastScheduleTap != null &&
                        viewModel.currentIndex == 1 &&
                        now.difference(_lastScheduleTap!).inMilliseconds < 300;
                    _lastScheduleTap = now;
                    if (isDoubleTap) {
                      AppScope.of(context).schedule.jumpToCurrentWeek();
                      AppScope.of(context)
                          .diagnostics
                          .addAction('双击「课表」', detail: '回到当前周');
                      _lastScheduleTap = null;
                      return;
                    }
                  } else {
                    _lastScheduleTap = null;
                  }
                  viewModel.selectTab(index);
                },
                items: const [
                  BottomNavigationBarItem(
                    icon: Icon(Icons.apps_outlined),
                    activeIcon: Icon(Icons.apps_rounded),
                    label: '应用',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.calendar_view_week_outlined),
                    activeIcon: Icon(Icons.calendar_view_week_rounded),
                    label: '课表',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.person_outline_rounded),
                    activeIcon: Icon(Icons.person_rounded),
                    label: '个人',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
