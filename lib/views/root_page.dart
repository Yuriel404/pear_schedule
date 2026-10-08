import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import '../viewmodels/notice_view_model.dart';
import '../viewmodels/root_view_model.dart';
import '../widgets/data_collection_consent.dart';
import '../widgets/exam_score_alert_dialog.dart';
import '../widgets/notice_dialog.dart';
import '../widgets/semester_start_date_sync.dart';
import '../widgets/update_dialog.dart';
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
  late final NoticeViewModel _notices = AppScope.of(context).notices;

  bool _agreementDialogVisible = false;
  bool _agreementDeclined = false;

  /// 数据收集询问弹窗是否正在展示（与其它弹窗互斥，避免叠层）。
  bool _dataCollectionDialogVisible = false;

  /// 更新 / 公告弹窗是否正在展示，避免重复弹出。
  bool _promptVisible = false;

  /// 开学日期同步待触发（见 [_handleStartDateSync] 的两类触发点）。
  bool _startDateSyncPending = false;

  /// 上一次检查时的登录态，用于识别「刚完成登录」：手动登录不经过
  /// 冷启动自动同步，若只盯冷启动，重新登录后就不会再触发同步。
  bool _lastSeenLoggedIn = false;

  /// 记录上次点击底部「课表」的时间，用于检测双击。
  DateTime? _lastScheduleTap;

  /// 考试 / 成绩提醒弹窗是否正在展示（与公告弹窗互斥，避免叠窗口）。
  bool _alertPromptVisible = false;

  /// 提醒检查是否正在跑：数据层每变一次都会触发，别并发跑两遍。
  bool _alertsChecking = false;

  @override
  void initState() {
    super.initState();
    viewModel.addListener(_handleLoginStateChanged);
    _notices.addListener(_handleNoticeStateChanged);
    // 考试与成绩是「数据到了才谈得上提醒」：监听它们自己的变化，冷启动的
    // 静默刷新（不经过 isAutoSyncing）也能覆盖到。
    AppScope.of(context).exams.addListener(_handleDataChanged);
    AppScope.of(context).scores.addListener(_handleDataChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowAgreementDialog();
      // 数据收集询问独立触发，不挂在「同意协议」之后：已经同意过协议的
      // 老用户不会再走那个分支，而他们同样需要看到并做出选择。
      unawaited(_maybeAskDataCollection());
      _refreshRemotePrompts();
      unawaited(_prefetchSemesterDates());
      // 本地缓存也先过一遍：此时只为建立「已读基线」，不会弹任何东西。
      unawaited(_checkDataAlerts());
    });
  }

  @override
  void dispose() {
    AppScope.of(context).exams.removeListener(_handleDataChanged);
    AppScope.of(context).scores.removeListener(_handleDataChanged);
    _notices.removeListener(_handleNoticeStateChanged);
    viewModel.removeListener(_handleLoginStateChanged);
    super.dispose();
  }

  void _handleDataChanged() {
    unawaited(_checkDataAlerts());
  }

  /// 检查有没有「该提醒的新增」：考试要未来的，成绩要当前学期的，两者都
  /// 只提醒本地没提示过的（见 ExamScoreAlertService）。
  ///
  /// 触发点：首帧（拿缓存建基线）、考试 / 成绩数据变化（冷启动静默刷新、
  /// 自动同步、手动刷新都会走到）。没登录、协议没同意、已有弹窗在展示时
  /// 一律不打扰。
  Future<void> _checkDataAlerts() async {
    if (!mounted ||
        _alertsChecking ||
        _alertPromptVisible ||
        _promptVisible ||
        _agreementDialogVisible ||
        _dataCollectionDialogVisible ||
        _agreementDeclined ||
        !viewModel.hasAcceptedUserAgreement ||
        !viewModel.isLoggedIn) {
      return;
    }
    _alertsChecking = true;
    try {
      final dependencies = AppScope.of(context);
      final semester = dependencies.schedule.semesterName;
      final newExams = await dependencies.alerts.pendingExams(
        dependencies.exams.exams,
      );
      if (!mounted) return;
      if (newExams.isNotEmpty) {
        await _presentExamAlert(newExams);
      }
      if (!mounted) return;
      final newScores = await dependencies.alerts.pendingScores(
        dependencies.scores.scores,
        currentSemester: semester,
      );
      if (!mounted || newScores.isEmpty) return;
      await _presentScoreAlert(newScores, semester: semester);
    } finally {
      _alertsChecking = false;
    }
  }

  /// 展示考试提醒：先发系统通知（通知栏随时能看见），再弹窗。
  Future<void> _presentExamAlert(List<ExamEntry> exams) async {
    final dependencies = AppScope.of(context);
    _alertPromptVisible = true;
    try {
      await dependencies.notifications.notifyExams(exams);
      if (!mounted) return;
      await showExamAlertDialog(context, exams);
    } finally {
      _alertPromptVisible = false;
    }
    if (!mounted) return;
    // 弹窗真的展示过之后才登记已读：中途被打断（页面销毁、被别的弹窗挤掉）
    // 下次还会再提示一次，不会静默丢掉提醒。
    await dependencies.alerts.markExamsShown(exams);
  }

  /// 展示成绩提醒（仅当前学期）：与考试同一套流程。
  Future<void> _presentScoreAlert(
    List<ScoreEntry> scores, {
    String? semester,
  }) async {
    final dependencies = AppScope.of(context);
    _alertPromptVisible = true;
    try {
      await dependencies.notifications.notifyScores(scores, semester: semester);
      if (!mounted) return;
      await showScoreAlertDialog(context, scores, semester: semester);
    } finally {
      _alertPromptVisible = false;
    }
    if (!mounted) return;
    await dependencies.alerts.markScoresShown(scores);
  }

  void _handleLoginStateChanged() {
    _maybeShowAgreementDialog();
    // 状态变化（例如刚同意协议、启动恢复完成）后补一次：首帧那次可能因为
    // 启动尚未完成、或协议弹窗正在展示而被跳过。
    unawaited(_maybeAskDataCollection());
    // 状态变化（例如刚同意协议）后，若已经拿到待展示内容就补一次弹窗。
    unawaited(_presentPendingPrompt());
    // 刚登录成功时考试 / 成绩可能已经在仓库里了，但仓库自身的通知早于本页
    // 监听，这里补一次检查。
    unawaited(_checkDataAlerts());
    _handleStartDateSync();
  }

  /// 「获取到课表-学期」后，为默认选中的学期补一次开学日期同步。
  ///
  /// 触发点有两类：
  /// - 冷启动自动同步结束：教务返回哪一学期就选中哪一学期，赋值发生在数据层，
  ///   不经过任何 UI 事件，因此不会像手动切换学期那样触发同步（手动切换在
  ///   `LoginPage._selectSemester` 里），这里在启动同步结束后补上；
  /// - 登录态从未登录变为已登录：手动登录（含重装后首次登录）根本不经过
  ///   冷启动自动同步，若只盯冷启动，这条路径永远拿不到弹窗。
  ///
  /// 触发后的行为：本地未设置开学日期且有参考数据 → 弹窗帮忙带上当前学期
  /// 的日期；本地是学生手动设置的 → 完全静默（用户坚持自己的想法，不打扰）。
  ///
  /// 传入 `manual: false`：拉不到数据时保持静默，与公告 / 更新同一套契约。
  /// 弹窗推迟到下一帧：先让学生看到课表，弹窗问「开学日期」时眼前有上下文。
  void _handleStartDateSync() {
    final loggedIn = viewModel.isLoggedIn;
    final becameLoggedIn = loggedIn && !_lastSeenLoggedIn;
    _lastSeenLoggedIn = loggedIn;

    if (viewModel.isAutoSyncing) {
      _startDateSyncPending = true;
      return;
    }
    if (becameLoggedIn) _startDateSyncPending = true;
    if (!_startDateSyncPending) return;
    // 已有弹窗在展示时不叠加：等下一次状态变化（弹窗关闭）再补。
    if (_agreementDialogVisible || _promptVisible) return;
    // 未登录（含刚退出登录）时不弹：自动带上当前学期的开学日期是登录态
    // 的服务，退出登录时账号/会话的状态变化也会走到这里，此时学期名只是
    // 本地缓存，弹窗既不合时宜也没有意义。手动同步（设置页按钮）不受影响。
    if (!loggedIn) {
      _startDateSyncPending = false;
      return;
    }
    final semester = AppScope.of(context).schedule.semesterName?.trim() ?? '';
    // 学期名还没就绪（登录同步尚未写出课表）：不消费 pending，等课表数据
    // 到达后的下一次状态变化再触发，否则登录一成功就检查会白跑一趟。
    if (semester.isEmpty) return;
    _startDateSyncPending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(syncSemesterStartDate(context, semester: semester));
    });
  }

  void _handleNoticeStateChanged() {
    unawaited(_presentPendingPrompt());
  }

  /// 静默拉取更新与公告。
  ///
  /// 拉不到、解析不出、没有新内容都不会产生任何提示——这正是本模块的契约。
  Future<void> _refreshRemotePrompts() async {
    if (!mounted) return;
    await _notices.refreshIfStale(ttl: Duration.zero);
  }

  /// 提前把云端校历拉到内存。
  ///
  /// 这样切换学期时"感受不到网络"：提示是从已经拿到的信息里算出来的，
  /// 不需要等一次请求。拉不到同样静默，学生可以照常手动设置开学日期。
  Future<void> _prefetchSemesterDates() async {
    if (!mounted) return;
    try {
      await AppScope.of(context).semesterSync.prefetchCatalog();
    } catch (_) {
      // 校历属于"有就用"的能力，失败不打断启动流程。
    }
  }

  /// 展示待提示的更新与公告：两个弹窗分开，依次弹出，互不影响。
  Future<void> _presentPendingPrompt() async {
    if (!mounted ||
        _promptVisible ||
        _agreementDialogVisible ||
        _dataCollectionDialogVisible ||
        _agreementDeclined ||
        !viewModel.hasAcceptedUserAgreement ||
        !_notices.hasPending) {
      return;
    }
    final dependencies = AppScope.of(context);
    // 与「发现新版本」胶囊共用同一把锁：已经有弹窗在展示就不再弹第二层。
    if (!_notices.beginUpdatePrompt()) return;
    _promptVisible = true;
    try {
      final update = _notices.pendingUpdate;
      if (update != null) {
        await showUpdateDialog(
          context,
          update: update,
          onInstall: _notices.canInstall ? _notices.installPendingUpdate : null,
          downloadProgress: _notices.downloadProgress,
        );
        if (!mounted) return;
        await _notices.markUpdateShown();
      }

      if (!mounted) return;
      final notices = _notices.pendingNotices;
      if (notices.isNotEmpty) {
        await showNoticeDialog(
          context,
          notices,
          onOpenLink: (url) => dependencies.links.open(url),
        );
        if (!mounted) return;
        await _notices.markNoticesShown();
      }
    } finally {
      _promptVisible = false;
      _notices.endUpdatePrompt();
    }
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
        // 同意协议之后才去拉更新与公告：应用还用不了的时候不该弹窗打扰。
        await _refreshRemotePrompts();
        // 再单独问一次数据收集（只问一次）。与协议分开问：同意协议是「能不能
        // 用」，数据收集是「愿不愿意帮忙」，混在一个弹窗里会让人以为不授权就
        // 用不了应用。
        await _maybeAskDataCollection();
        return;
      }
      setState(() {
        _agreementDeclined = true;
      });
      await SystemNavigator.pop();
    });
  }

  /// 询问是否允许数据收集：默认关闭，且**只问一次**。
  ///
  /// 触发点三处：首帧、启动/登录状态变化、同意使用协议之后。之所以不只挂在
  /// 「同意协议」之后：已经同意过协议的老用户根本不走那个分支，而这次改版后
  /// 他们同样需要看到并做出选择——**没被问过的都要问一遍**。
  ///
  /// 无论点「允许」还是「暂不开启」都会记下「已问过」；想改随时可以去
  /// 「设置 → 隐私」。未授权时 Clarity / Firebase 都不会初始化，这一点由
  /// `telemetry_gate` 保证，不依赖本弹窗的返回值。
  Future<void> _maybeAskDataCollection() async {
    if (!mounted ||
        _dataCollectionDialogVisible ||
        _agreementDialogVisible ||
        _agreementDeclined ||
        _promptVisible ||
        _alertPromptVisible ||
        // 启动存档还没恢复完，此时读到的授权状态不可信。
        !viewModel.hasCheckedStartup ||
        // 协议还没同意时先弹协议：应用还用不了，问「要不要上报数据」没有意义。
        !viewModel.hasAcceptedUserAgreement) {
      return;
    }
    final settings = AppScope.of(context).settings;
    if (settings.dataCollectionAsked) return;

    _dataCollectionDialogVisible = true;
    final allowed = await askDataCollectionConsent(context);
    _dataCollectionDialogVisible = false;
    if (!mounted) return;
    await settings.markDataCollectionAsked();
    if (!allowed) return;
    await settings.setDataCollectionEnabled(true);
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
                    final isDoubleTap =
                        _lastScheduleTap != null &&
                        viewModel.currentIndex == 1 &&
                        now.difference(_lastScheduleTap!).inMilliseconds < 300;
                    _lastScheduleTap = now;
                    if (isDoubleTap) {
                      AppScope.of(context).schedule.jumpToCurrentWeek();
                      AppScope.of(
                        context,
                      ).diagnostics.addAction('双击「课表」', detail: '回到当前周');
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
