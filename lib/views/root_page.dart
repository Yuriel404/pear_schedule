import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/account_navigation.dart';
import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/deferred_navigation.dart';
import '../app/evaluation_navigation.dart';
import '../app/feature_entries.dart';
import '../app/feature_launcher.dart';
import '../app/runtime_support.dart';
import '../app/window_setup.dart';
import '../app/window_size.dart';
import '../models/course_block_data.dart';
import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import '../repositories/feature_guide_store.dart';
import '../viewmodels/notice_view_model.dart';
import '../viewmodels/root_view_model.dart';
import '../viewmodels/schedule_view_model.dart';
import '../widgets/adaptive_nav_shell.dart';
import '../widgets/app_toast.dart';
import '../widgets/clock_skew_notice.dart';
import '../widgets/data_collection_consent.dart';
import '../widgets/desktop/desktop_command_palette.dart';
import '../widgets/desktop/desktop_mini_schedule.dart';
import '../widgets/desktop/desktop_rail.dart';
import '../widgets/desktop/desktop_shortcuts_dialog.dart';
import '../widgets/desktop/sidebar_app_picker.dart';
import '../widgets/exam_score_alert_dialog.dart';
import '../widgets/feature_guide_overlay.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/notice_dialog.dart';
import '../widgets/semester_start_date_sync.dart';
import '../widgets/update_dialog.dart';
import '../services/exam_score_alerts.dart';
import '../services/agenda_reminder_plan.dart';
import '../services/notification_service.dart';
import 'apps_page.dart';
// 诊断日志页也走延迟加载：只在隐藏入口或「关于」里打开，平时不该进首屏包。
import 'calendar_export_page.dart' deferred as calendar_export_page;
import 'course_location_page.dart' deferred as course_location_page;
import 'diagnostic_page.dart' deferred as diagnostic_page;
// 成绩与考试页只由「点通知」进入，改成 deferred：Web 端切出主 chunk，加载与
// 压栈统一走 pushDeferredPage（见 _openNotificationTarget）。
import 'agenda_page.dart' deferred as agenda_page;
import 'desktop_learning_page.dart' deferred as desktop_learning_page;
import 'exams_page.dart' deferred as exams_page;
import 'free_classrooms_page.dart' deferred as free_classrooms_page;
import 'login_page.dart';
import 'schedule_page.dart';
import 'settings_page.dart' deferred as settings_page;
import 'week_change_settings_page.dart';
import 'scores_page.dart' deferred as scores_page;

/// 手机端三个主 tab：应用 / 课表 / 个人。
const List<FloatingNavBarItem> _rootNavItems = [
  FloatingNavBarItem(
    icon: Icons.apps_outlined,
    activeIcon: Icons.apps_rounded,
    label: '应用',
  ),
  FloatingNavBarItem(
    icon: Icons.calendar_view_week_outlined,
    activeIcon: Icons.calendar_view_week_rounded,
    label: '课表',
  ),
  FloatingNavBarItem(
    icon: Icons.person_outline_rounded,
    activeIcon: Icons.person_rounded,
    label: '个人',
  ),
];

/// 桌面端四个高频模块：课表 / 空教室 / 大纲与实验 / 工具箱。
/// 账号与设置固定在导航栏底部，不占主模块位置。
const List<FloatingNavBarItem> _desktopNavItems = [
  FloatingNavBarItem(
    icon: Icons.calendar_view_week_outlined,
    activeIcon: Icons.calendar_view_week_rounded,
    label: '课表',
  ),
  FloatingNavBarItem(
    icon: Icons.meeting_room_outlined,
    activeIcon: Icons.meeting_room_rounded,
    label: '空教室',
  ),
  FloatingNavBarItem(
    icon: Icons.menu_book_outlined,
    activeIcon: Icons.menu_book_rounded,
    label: '大纲/实验',
  ),
  FloatingNavBarItem(
    icon: Icons.grid_view_outlined,
    activeIcon: Icons.grid_view_rounded,
    label: '工具箱',
  ),
];

class RootPage extends StatefulWidget {
  const RootPage({super.key});

  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> with WidgetsBindingObserver {
  late final AppViewModel viewModel = AppScope.of(context).root;
  late final NoticeViewModel _notices = AppScope.of(context).notices;

  bool _agreementDialogVisible = false;
  bool _agreementDeclined = false;

  /// 更新 / 公告弹窗是否正在展示，避免重复弹出。
  bool _promptVisible = false;

  /// 开学日期同步待触发（见 [_handleStartDateSync] 的两类触发点）。
  bool _startDateSyncPending = false;

  /// 上一次检查时的登录态，用于识别「刚完成登录」：手动登录不经过
  /// 冷启动自动同步，若只盯冷启动，重新登录后就不会再触发同步。
  bool _lastSeenLoggedIn = false;

  /// 已经构建过的 tab 下标集合。
  ///
  /// 三个 tab 用 [IndexedStack] 常驻，切走再回来不会重建页面：课表滚动位置、
  /// 单日视图开关、应用中心编辑态、登录页正在输入的内容与二维码轮询都能保住。
  /// 但三个页面都在冷启动时立即构建会拉高首帧耗时，所以按需构建——只有访问过
  /// 的 tab 才真正创建，没访问过的先占位。
  final Set<int> _visitedTabs = <int>{};

  /// 桌面四个模块的下标与懒加载集合（0 课表 / 1 空教室 / 2 大纲与实验 / 3 工具箱）。
  int _desktopIndex = 0;
  final Set<int> _visitedDesktopModules = <int>{0};

  /// 命令面板搜到课程后，把选中请求交给课表页。
  final ValueNotifier<CourseBlockData?> _pendingCourseSelection =
      ValueNotifier<CourseBlockData?>(null);

  /// 是否处于桌面迷你悬浮条形态（窗口置顶、只显示下一节课倒计时）。
  bool _miniMode = false;

  /// 上一次按系统返回键的时间：两次以内再按一次才退出应用。
  DateTime? _lastBackAt;

  /// 记录上次点击底部「课表」的时间，用于检测双击回到当前周。
  DateTime? _lastScheduleTap;

  /// 首次引导：双击底部「课表」回到本周。只给手机底部导航形态用。
  bool _showScheduleNavGuide = false;
  bool _scheduleNavGuideChecked = false;

  /// 底部导航各项的引导定位键（与 `_rootNavItems` 下标一致）。
  final List<GlobalKey> _rootNavItemKeys = [
    GlobalKey(),
    GlobalKey(),
    GlobalKey(),
  ];

  /// 「个人」连点计数与上一次点击时间：隐藏入口用，超过 [_tapWindow] 重新计数。
  int _personalTapCount = 0;
  DateTime? _lastPersonalTap;

  /// **必须连续点击**：相邻两次的间隔超过这个值就从头数。
  ///
  /// 800ms 大约是「手指抬起再落下」的两倍时长：正常连点（间隔 120–300ms）
  /// 轻松通过，而「点一下、看一眼、再点」会被判成重新开始。窗口放得比这更宽，
  /// 用户零散点几次也会凑够 7 次，入口就不算隐藏了。
  static const _personalTapWindow = Duration(milliseconds: 800);

  /// 考试 / 成绩提醒弹窗是否正在展示（与公告弹窗互斥，避免叠窗口）。
  bool _alertPromptVisible = false;

  /// 提醒检查是否正在跑：数据层每变一次都会触发，别并发跑两遍。
  bool _alertsChecking = false;

  /// 「游客日程是否并入本账号」的询问是否正在展示。
  bool _guestMergeDialogVisible = false;

  /// 启动后的远端内容（更新 / 公告 / 云端校历）是否已经拉过。
  ///
  /// 「启动检查完成」与「已同意协议」可能谁先到，所以拉取由首帧、登录态回调
  /// 与同意回调三处共同驱动，靠这个标志保证只跑第一次。
  bool _remotePromptsStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    viewModel.addListener(_handleLoginStateChanged);
    _notices.addListener(_handleNoticeStateChanged);
    // 考试与成绩是「数据到了才谈得上提醒」：监听它们自己的变化，冷启动的
    // 静默刷新（不经过 isAutoSyncing）也能覆盖到。
    AppScope.of(context).exams.addListener(_handleDataChanged);
    AppScope.of(context).scores.addListener(_handleDataChanged);
    // 通知点击：App 本来就在前台时走这条监听。
    AppScope.of(
      context,
    ).notifications.tapPayload.addListener(_handleNotificationTap);
    // 登录正式学号后，若游客分区还有日程，问一次要不要并进来。
    AppScope.of(context).guestMergePrompt.addListener(_handleGuestMergePrompt);
    // 原生考试提醒：不经过 flutter_local_notifications，点击目标由原生转交。
    AppScope.of(context).notifications.listenNativeRoutes(_handleNativeRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowPolicyDialog();
      _maybeShowGuestMergeDialog();
      // 没同意《使用协议与隐私政策》之前不发任何网络请求：更新、公告、
      // 云端校历都属于「用了才需要」的能力，在用户做出选择前拉取既没必要，
      // 也不合规。同意之后由 [_maybeStartRemotePrompts] 补上这一次。
      _maybeStartRemotePrompts();
      // 已同意协议后不再回启动拦截页，补一次首次进入课表 tab 的引导检查。
      unawaited(_maybeShowScheduleNavGuide());
      // 本地缓存也先过一遍：此时只为建立「已读基线」，不会弹任何东西。
      unawaited(_checkDataAlerts());
      // App 是被通知拉起来的：直接进对应页面。
      unawaited(_handleNotificationLaunch());
    });
  }

  /// 应用是被通知点击拉起的：读出 payload 并跳到对应页面。
  ///
  /// 后台同步发的通知点进来应该直接看到考试 / 成绩，而不是停在课表让用户自己找。
  ///
  /// 启动时自动登录往往还没跑完，这时先记下来，等登录态就绪再跳
  /// （见 [_consumeNotificationPayload]）。
  Future<void> _handleNotificationLaunch() async {
    if (!mounted) return;
    // 原生考试提醒优先：它不经过通知插件，payload 只能单独取一次。
    final nativeRoute = await AppScope.of(
      context,
    ).notifications.takeNativeRoute();
    if (!mounted) return;
    if (nativeRoute != null) {
      AppScope.of(context).notifications.tapPayload.value = nativeRoute;
      _consumeNotificationPayload();
      return;
    }
    final payload = await AppScope.of(
      context,
    ).notifications.takeLaunchPayload();
    if (!mounted || payload == null) return;
    AppScope.of(context).notifications.tapPayload.value = payload;
    _consumeNotificationPayload();
  }

  /// 原生通知（考试提醒）被点击：与插件通知共用同一套目标跳转。
  void _handleNativeRoute(String route) {
    if (!mounted) return;
    AppScope.of(context).notifications.tapPayload.value = route;
    _consumeNotificationPayload();
  }

  /// App 在前台时用户点了通知栏里的通知。
  void _handleNotificationTap() => _consumeNotificationPayload();

  /// 消费一次通知点击：登录态就绪才跳，否则留着等下一次状态变化。
  void _consumeNotificationPayload() {
    if (!mounted) return;
    final notifier = AppScope.of(context).notifications.tapPayload;
    final payload = notifier.value;
    if (payload == null) return;
    // 日程提醒不依赖登录：未登录时日程照样能用，点了就要能进去。
    final isAgenda = agendaEntryIdFromPayload(payload) != null;
    // 未登录（含自动登录还没完成）时先不跳：考试 / 成绩页此刻没有内容可看，
    // 跳过去只会看到空页面。payload 留着，登录态变化时再试一次。
    if (!isAgenda && !viewModel.isLoggedIn) return;
    // 先清空：同一次点击不应被处理两次。
    notifier.value = null;
    _openNotificationTarget(payload);
  }

  void _openNotificationTarget(String payload) {
    // 这两个页面都是延迟加载的库：先把 chunk 拉下来再压栈。用户此刻已经点过
    // 通知，不需要额外的过渡界面。
    switch (payload) {
      case AppNotificationService.scorePayload:
        unawaited(
          pushDeferredPage(
            context,
            load: scores_page.loadLibrary,
            path: '/scores',
            builder: () => scores_page.ScoresPage(),
          ),
        );
      case AppNotificationService.evaluationPayload:
        unawaited(openEvaluationOverview(context));
      case AppNotificationService.examPayload:
        unawaited(
          pushDeferredPage(
            context,
            load: exams_page.loadLibrary,
            path: '/exams',
            builder: () => exams_page.ExamsPage(),
          ),
        );
      case final String payload when agendaEntryIdFromPayload(payload) != null:
        // 日程提醒点进来：先把日程页切到那条所在的日期，再压栈。
        final entryId = agendaEntryIdFromPayload(payload)!;
        final agenda = AppScope.of(context).agenda;
        final target = agenda.entries
            .where((entry) => entry.id == entryId)
            .firstOrNull;
        if (target?.date != null) {
          agenda.selectDate(target!.date!);
          agenda.focusEntry(entryId);
        }
        unawaited(
          pushDeferredPage(
            context,
            load: agenda_page.loadLibrary,
            path: '/agenda',
            builder: () => agenda_page.AgendaPage(),
          ),
        );
      case AppNotificationService.weekChangePayload:
        // 周次变化点进来直接看清单：变化本身比设置项更值得先看到。
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const WeekChangeSettingsPage(),
              settings: const RouteSettings(name: '/settings/week-change'),
            ),
          ),
        );
    }
  }

  /// 底部「个人」的隐藏入口。
  ///
  /// 日志收集默认关闭，入口不做成可见按钮（普通用户不需要，也不该误碰）：
  /// - 未开启：**连续**连点 7 次直接开启采集，并提示入口位置；
  /// - 已开启：**连续**连点 4 次直接进日志页，省去「关于 → 诊断日志」两步。
  ///
  /// 相邻点击间隔超过 [_personalTapWindow] 就重新计数，中途停一下就得从头来。
  void _handlePersonalTap() {
    final now = DateTime.now();
    final continued =
        _lastPersonalTap != null &&
        now.difference(_lastPersonalTap!) < _personalTapWindow;
    _personalTapCount = continued ? _personalTapCount + 1 : 1;
    _lastPersonalTap = now;

    final diagnostics = AppScope.of(context).diagnostics;
    if (diagnostics.isEnabled) {
      if (_personalTapCount < 4) return;
      _resetPersonalTapCount();
      diagnostics.addAction('连点「个人」', detail: '打开日志收集');
      unawaited(
        pushDeferredPage(
          context,
          load: diagnostic_page.loadLibrary,
          path: '/diagnostic',
          builder: () => diagnostic_page.DiagnosticPage(),
        ),
      );
      return;
    }

    if (_personalTapCount < 7) {
      // 第 3 次给个路标：还差 4 次，免得用户点到一半不知道还要点几下。
      // 提示只停留 2 秒，不挡住底部导航栏。
      if (_personalTapCount == 3) {
        AppToast.show(
          context,
          '再点击 4 次即可开启日志',
          duration: const Duration(seconds: 2),
        );
      }
      return;
    }
    _resetPersonalTapCount();
    unawaited(_enableLogCollection());
  }

  void _resetPersonalTapCount() {
    _personalTapCount = 0;
    _lastPersonalTap = null;
  }

  Future<void> _enableLogCollection() async {
    final diagnostics = AppScope.of(context).diagnostics;
    await diagnostics.setEnabled(true);
    if (!mounted) return;
    AppToast.show(context, '日志功能已开启！可从个人右上角进入');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppScope.of(
      context,
    ).guestMergePrompt.removeListener(_handleGuestMergePrompt);
    AppScope.of(
      context,
    ).notifications.tapPayload.removeListener(_handleNotificationTap);
    AppScope.of(context).exams.removeListener(_handleDataChanged);
    AppScope.of(context).scores.removeListener(_handleDataChanged);
    _notices.removeListener(_handleNoticeStateChanged);
    viewModel.removeListener(_handleLoginStateChanged);
    _pendingCourseSelection.dispose();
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
        _agreementDeclined ||
        !viewModel.hasAcceptedUserAgreement ||
        !viewModel.isLoggedIn) {
      return;
    }
    final dependencies = AppScope.of(context);
    // 登录 / 换号同步期间仓库可能先被清空再填入新数据：清空只是中间态，
    // 不拿它做成绩或考试的提醒判定，等同步结束后的那次检查再比。
    if (dependencies.session.running) return;
    _alertsChecking = true;
    try {
      if (dependencies.account.isDemoSession) return;
      // 「贴脸提醒」这一层由用户说了算，且**考试与成绩各自独立**：关掉哪一项，
      // 哪一项就不再打断当前操作（数据照常同步）。这里刻意**不**标记已读——
      // 下次打开开关时这次的变动还会提醒。
      final settings = dependencies.settings;
      if (settings.examAlertPopupEnabled) {
        final newExams = await dependencies.alerts.pendingExams(
          dependencies.exams.exams,
        );
        if (!mounted) return;
        if (newExams.isNotEmpty) {
          await _presentExamAlert(newExams);
        }
      }
      if (!mounted || !settings.scoreAlertPopupEnabled) return;
      // 成绩正在刷新或上次刷新失败时，内存里的表可能是换号清空的中间态；
      // 不把它当基线，等一次成功的成绩同步落定后再比较。
      if (dependencies.scores.isRefreshing ||
          dependencies.scores.lastError != null) {
        return;
      }
      // 成绩快照属于当前学号，改动结果也牢牢绑定在这个学号上。
      final studentId = dependencies.account.lastLoginStudentId ?? '';
      final scoreChanges = await dependencies.alerts.pendingScoreChanges(
        dependencies.scores.scores,
        studentId: studentId,
      );
      if (!mounted || scoreChanges.isEmpty) return;
      await _presentScoreAlert(scoreChanges, studentId: studentId);
    } finally {
      _alertsChecking = false;
    }
  }

  /// 展示考试提醒：通知只在"还没通知过"时发（后台可能已经发过一次），
  /// 弹窗则一定要给——用户点开 App 就该看到变动，而不是只剩通知栏一条。
  Future<void> _presentExamAlert(List<ExamEntry> exams) async {
    final dependencies = AppScope.of(context);
    _alertPromptVisible = true;
    List<ExamEntry> notified = const [];
    try {
      // 通知也是一层独立开关：关掉的人只想进 App 时看弹窗，不想被通知栏打扰。
      notified = dependencies.settings.examAlertNotificationEnabled
          ? await dependencies.alerts.pendingExamNotifications(exams)
          : const [];
      if (notified.isNotEmpty) {
        await dependencies.notifications.notifyExams(
          notified,
          teacherOf: dependencies.exams.teacherOf,
        );
      }
      if (!mounted) return;
      await showExamAlertDialog(
        context,
        exams,
        teacherOf: dependencies.exams.teacherOf,
      );
    } finally {
      _alertPromptVisible = false;
    }
    if (!mounted) return;
    // 弹窗真的展示过之后才登记已读：中途被打断（页面销毁、被别的弹窗挤掉）
    // 下次还会再提示一次，不会静默丢掉提醒。
    await dependencies.alerts.markExamsShown(exams);
    if (notified.isNotEmpty) {
      await dependencies.alerts.markExamsNotified(notified);
    }
  }

  /// 展示成绩变动：与考试同一套流程——通知按"已通知"去重，弹窗则每次进来
  /// 都给一次。弹窗与通知各占一个快照槽位，谁先跑都不会吞掉另一边的提醒。
  Future<void> _presentScoreAlert(
    List<ScoreChange> changes, {
    required String studentId,
  }) async {
    final dependencies = AppScope.of(context);
    final scores = dependencies.scores.scores;
    _alertPromptVisible = true;
    var notified = const <ScoreChange>[];
    var openEvaluation = false;
    try {
      if (dependencies.settings.scoreAlertNotificationEnabled) {
        notified = await dependencies.alerts.pendingScoreChanges(
          scores,
          slot: ScoreAlertSlot.notification,
          studentId: studentId,
        );
        if (notified.isNotEmpty) {
          await dependencies.notifications.notifyScoreChanges(notified);
        }
      }
      if (!mounted) return;
      openEvaluation = await showScoreAlertDialog(context, changes);
    } finally {
      _alertPromptVisible = false;
    }
    if (!mounted) return;
    await dependencies.alerts.markScoreChangesHandled(
      scores,
      studentId: studentId,
    );
    if (notified.isNotEmpty) {
      await dependencies.alerts.markScoreChangesHandled(
        scores,
        slot: ScoreAlertSlot.notification,
        studentId: studentId,
      );
    }
    if (openEvaluation && mounted) {
      unawaited(openEvaluationOverview(context));
    }
  }

  void _handleLoginStateChanged() {
    // 登录 / 退出 / 换号都会走到这里：顺带把后台任务的注册状态对齐
    // （退出登录会取消任务，换号会清掉上一个账号的提醒记录）。
    // 启动恢复期间设置与账号会分别通知，此时本地状态尚未完整；首次注册由
    // MyApp 在 root.initialize() 完成后统一处理，这里只响应就绪后的变化。
    if (viewModel.hasCheckedStartup) {
      unawaited(AppScope.of(context).syncBackgroundSchedule());
    }
    _maybeShowPolicyDialog();
    // 启动检查完成 / 刚同意协议，都可能让「可以拉远端内容」从假变真。
    _maybeStartRemotePrompts();
    // 冷启动停在课表 tab 时补一次双击回本周引导；已展示过或无课表 tab 时内部跳过。
    unawaited(_maybeShowScheduleNavGuide());
    // 状态变化（例如刚同意协议）后，若已经拿到待展示内容就补一次弹窗。
    unawaited(_presentPendingPrompt());
    // 刚登录成功时考试 / 成绩可能已经在仓库里了，但仓库自身的通知早于本页
    // 监听，这里补一次检查。
    unawaited(_checkDataAlerts());
    // 登录态刚就绪：补一次通知点击跳转（自动登录比首帧慢时会走到这里）。
    _consumeNotificationPayload();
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

  /// 首次启动时拉一次远端内容：更新 / 公告 + 云端校历。
  ///
  /// 两个前置条件缺一不可：启动检查完成（存档读出来了，才知道有没有同意过）、
  /// 已同意《使用协议与隐私政策》。同意本身是一次网络请求之外的用户决定，
  /// 没做完决定就去拉更新与公告并不合适。
  void _maybeStartRemotePrompts() {
    if (_remotePromptsStarted ||
        !mounted ||
        !viewModel.hasCheckedStartup ||
        !viewModel.hasAcceptedUserAgreement) {
      return;
    }
    _remotePromptsStarted = true;
    _refreshRemotePrompts();
    unawaited(_prefetchSemesterDates());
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

  /// 展示启动后会主动打扰用户的内容：更新 / 公告弹窗，随后是「设备时间异常」提示条。
  ///
  /// 顺序是刻意的：时间异常影响的正是公告的定时显示，但它属于旁路提示，不该
  /// 打断"看公告"这条主线，因此排在两个弹窗之后。
  Future<void> _presentPendingPrompt() async {
    if (!mounted ||
        _promptVisible ||
        _agreementDialogVisible ||
        _agreementDeclined ||
        !viewModel.hasAcceptedUserAgreement) {
      return;
    }
    if (_notices.hasPending) {
      await _presentRemotePrompts();
      if (!mounted) return;
    }
    await _maybeShowClockSkewNotice();
  }

  /// 展示待提示的更新与公告：两个弹窗分开，依次弹出，互不影响。
  Future<void> _presentRemotePrompts() async {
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
          onOpenLink: (url) => dependencies.links.open(url),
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

  /// 「设备时间异常」提示条：每天最多一次，且不叠在别的弹窗上。
  ///
  /// 频次判据用**校准后的此刻**：设备时钟本身可能就是错的，拿它算"今天弹过没有"
  /// 会让"每天一次"在用户把时间改对之前彻底失效。提示条只给「知道了」——
  /// 偏差没修好就不该被永久关掉，真想安静的用户可以在设置页看到当前差多少。
  Future<void> _maybeShowClockSkewNotice() async {
    if (!mounted || _promptVisible || _alertPromptVisible) return;
    final dependencies = AppScope.of(context);
    final clock = dependencies.serverClock;
    if (!clock.isAbnormal) return;
    final now = clock.now();
    if (!dependencies.settings.shouldPromptClockSkew(now)) return;
    // 先记账再弹：万一弹出的瞬间页面被销毁，也不至于同一天里反复弹。
    await dependencies.settings.markClockSkewPrompted(now);
    if (!mounted) return;
    showClockSkewNotice(
      context,
      offset: clock.offset,
      dependencies: dependencies,
    );
  }

  /// 展示《使用协议与隐私政策》弹窗。
  ///
  /// 判据是**政策版本**（[AppViewModel.needsPolicyConsent]）而不是「同意过没有」：
  /// 政策有实质改动、版本号 +1 之后，已经同意过旧版的老用户也会再看到一次并重新
  /// 选择；版本没变就只在首次启动弹这一回。
  ///
  /// 协议与数据收集合在同一个弹窗里（用户启动一次只需做一次决定），但**按钮分开**：
  /// 「同意，不收集」与「同意并允许」是两条独立的路——把同意收集做成同意协议的
  /// 默认附属属于搭售，不合规。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // 回到前台时对账一次：退到后台期间系统可能清过通知，也可能跨了天。
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(AppScope.of(context).scheduleAgendaReminders());
    }
  }

  void _handleGuestMergePrompt() {
    if (!mounted) return;
    _maybeShowGuestMergeDialog();
  }

  /// 游客日程并入本账号的一次性询问。
  ///
  /// 只在「登录了正式学号」「游客分区还有内容」「这个学号没问过」三个条件同时
  /// 成立时弹一次。选「暂不并入」也记成已询问，游客数据原样保留。
  void _maybeShowGuestMergeDialog() {
    final accountId = AppScope.of(context).guestMergePrompt.value;
    if (!mounted || accountId == null || _guestMergeDialogVisible) return;
    if (_agreementDialogVisible || _alertPromptVisible) return;
    _guestMergeDialogVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final dependencies = AppScope.of(context);
      final merged = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('把游客日程并入本账号？'),
          content: const Text('只补入本账号没有的条目。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('暂不并入'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('并入'),
            ),
          ],
        ),
      );
      _guestMergeDialogVisible = false;
      if (merged == true) {
        await dependencies.mergeGuestAgenda(accountId);
      } else {
        await dependencies.dismissGuestMergePrompt(accountId);
      }
    });
  }

  void _maybeShowPolicyDialog() {
    if (!mounted ||
        _agreementDialogVisible ||
        _agreementDeclined ||
        !viewModel.hasCheckedStartup ||
        !viewModel.needsPolicyConsent) {
      return;
    }
    _agreementDialogVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final decision = await showPolicyDialog(context);
      if (!mounted) {
        _agreementDialogVisible = false;
        return;
      }
      if (decision == PolicyDecision.deferred) {
        // 关闭/返回只是「这次还没决定」，不是拒绝：停在未同意页，用户可再点
        // 「阅读协议」重新进入，避免一次误触返回就把应用退出。
        _agreementDialogVisible = false;
        return;
      }
      if (decision == PolicyDecision.declined) {
        _agreementDialogVisible = false;
        setState(() {
          _agreementDeclined = true;
        });
        await SystemNavigator.pop();
        return;
      }
      // 同意协议，并按用户对数据收集的独立选择落盘（两者不绑定）。
      //
      // 注意：在 acceptPolicy 完成前**不能**把 _agreementDialogVisible 置回
      // false。这段时间里任何一次 viewModel.notifyListeners（启动同步、设置
      // 恢复等）都会重新走 _maybeShowPolicyDialog；而 acceptPolicy 落盘前
      // needsPolicyConsent 仍是 true，于是会再叠一个未勾选的新弹窗——用户看到
      // 的就是「点了同意又回到原点，怎么点都出不去」。
      try {
        await viewModel.acceptPolicy(
          dataCollection: decision == PolicyDecision.agreedWithData,
        );
      } finally {
        _agreementDialogVisible = false;
      }
      // 同意之后才去拉更新与公告：应用还用不了的时候不该弹窗打扰。
      _maybeStartRemotePrompts();
      // 刚同意协议后可能正停在课表 tab，补一次双击回本周引导检查。
      unawaited(_maybeShowScheduleNavGuide());
    });
  }

  Widget _buildAgreementBlockedPage(BuildContext context) {
    return _buildConsentPage(
      context,
      icon: Icons.gpp_bad_outlined,
      title: '你选择了不同意《使用协议与隐私政策》，当前无法使用应用。',
      hint: '改主意了可以重新同意；也可以直接退出应用。',
      primaryLabel: '重新阅读协议',
    );
  }

  /// 「还没做出选择」时挡在应用前面的页面。
  ///
  /// 与 [_buildAgreementBlockedPage]（明确拒绝）分开：这句提示只在用户真的
  /// 拒绝过时出现。之前两者共用同一句「未同意使用协议，当前无法使用应用」，
  /// 于是存档读不到、同意没写进去、弹窗还没来得及弹……任何情况都会显示这句
  /// 话，用户自然觉得「无论同不同意都这么说」。
  Widget _buildConsentRequiredPage(BuildContext context) {
    return _buildConsentPage(
      context,
      icon: Icons.gpp_maybe_outlined,
      title: '使用前请先阅读并同意《使用协议与隐私政策》。',
      hint: '同意后即可正常使用；你随时可以在「设置 → 隐私」里调整。',
      primaryLabel: '阅读协议',
    );
  }

  Widget _buildConsentPage(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String hint,
    required String primaryLabel,
  }) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 44, color: AppColors.textSecondary(context)),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _retryPolicyConsent,
                  child: Text(primaryLabel),
                ),
                const SizedBox(height: 6),
                TextButton(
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

  /// 在被拒绝后的死页面上给用户一条回来的路。
  ///
  /// 之前这里只有「退出应用」，而 `SystemNavigator.pop()` 在 iOS / Web 上并不
  /// 真的退出：用户点了「不同意」就再也回不到弹窗，只能杀进程。拒绝是用户的
  /// 权利，但不是单行道。
  void _retryPolicyConsent() {
    setState(() {
      _agreementDeclined = false;
    });
    _maybeShowPolicyDialog();
  }

  Widget _pageFor(int index) {
    switch (index) {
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

  /// 底部导航条的点击。
  ///
  /// 除切页外还挂着两个隐藏交互：双击「课表」回到当前周、连点「个人」开日志。
  ///
  /// 双击只在「当前已经在课表页」时判定：这样它不会吃掉「从别的 tab 点回课表」
  /// 的第一次点击，快速连点切页也不会误触发；命中后给一条 Toast 说明周次被改了，
  /// 不再像旧版那样静默跳周。
  void _handleNavTap(int index) {
    if (index == 1) {
      final now = DateTime.now();
      // 只有「点之前就已经在课表页」才参与双击判定：从别的 tab 点回课表的
      // 第一次点击不记录，否则「点回课表 + 紧接着再点一次」会被误判成双击。
      final wasOnSchedule = viewModel.currentIndex == 1;
      final isDoubleTap =
          wasOnSchedule &&
          _lastScheduleTap != null &&
          now.difference(_lastScheduleTap!).inMilliseconds < 300;
      _lastScheduleTap = wasOnSchedule ? now : null;
      if (isDoubleTap) {
        _lastScheduleTap = null;
        AppScope.of(context).schedule.jumpToCurrentWeek();
        AppScope.of(context).diagnostics.addAction('双击「课表」', detail: '回到当前周');
        AppToast.show(context, '已回到当前周');
        return;
      }
    } else {
      _lastScheduleTap = null;
    }
    // 连点底部「个人」是日志收集的隐藏入口，见 _handlePersonalTap。
    if (index == 2) {
      _handlePersonalTap();
    } else {
      // 切到别的 tab 也算"夹杂了其他操作"，前面的连点作废。
      _resetPersonalTapCount();
    }
    viewModel.selectTab(index);
  }

  /// 系统返回键（含手势返回）的兜底。
  ///
  /// 根页是导航栈最底层，默认行为是直接退出应用：用户在任何 tab 误触一次返回
  /// 就等于关 App。这里改成两级：先回到课表页（主页面），已经在课表页时再按一次
  /// 才真正退出，中间用 SnackBar 明确告知。返回键在二级页面仍由各页面自己的
  /// 路由处理（本回调只在根页是当前路由时触发）。
  void _handleRootBack() {
    if (AdaptiveNavShell.usesSideNavigation(context)) {
      if (_desktopIndex != 0) {
        setState(() => _desktopIndex = 0);
        return;
      }
      final now = DateTime.now();
      final lastBackAt = _lastBackAt;
      if (lastBackAt != null &&
          now.difference(lastBackAt) <= const Duration(seconds: 2)) {
        SystemNavigator.pop();
        return;
      }
      _lastBackAt = now;
      AppToast.show(context, '再按一次返回键退出应用');
      return;
    }
    if (viewModel.currentIndex != 1) {
      viewModel.selectTab(1);
      return;
    }
    final now = DateTime.now();
    final lastBackAt = _lastBackAt;
    if (lastBackAt != null &&
        now.difference(lastBackAt) <= const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackAt = now;
    AppToast.show(context, '再按一次返回键退出应用');
  }

  /// 连点计数期间在页面里点了任何东西（卡片、按钮、空白）就从头数。
  ///
  /// 只有底部导航条上的点击不算打断——那正是连点本身，而且导航条浮在 body
  /// 之上，它的点击不会冒泡到这里。
  void _handleBodyPointerDown(PointerDownEvent event) {
    if (_personalTapCount == 0) return;
    _resetPersonalTapCount();
  }

  /// 桌面端设置入口：与首页「设置」卡片共用延迟加载，避免把整页设置拉进首屏包。
  Future<void> _openDesktopSettings() async {
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: settings_page.loadLibrary,
      path: '/settings',
      builder: () => settings_page.SettingsPage(),
    );
  }

  Future<void> _openScoresFromDesktop() async {
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: scores_page.loadLibrary,
      path: '/scores',
      builder: () => scores_page.ScoresPage(),
    );
  }

  Future<void> _openExamsFromDesktop() async {
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: exams_page.loadLibrary,
      path: '/exams',
      builder: () => exams_page.ExamsPage(),
    );
  }

  /// 宽屏命令面板（Ctrl/Cmd+K）里的动作。
  ///
  /// 桌面端把「四模块切换 + 课程/周次检索 + 空教室/大纲/导出」都汇进这里：
  /// 输入课程名可直达该课，输入数字可跳到对应周次；不常用的检索项只在输入
  /// 关键词时出现，打开面板时仍是一屏可扫完的常用命令。
  List<DesktopCommand> _desktopCommands() {
    final dependencies = AppScope.of(context);
    final settings = dependencies.settings;
    final loggedIn = viewModel.isLoggedIn;
    final desktop = WindowWidth.of(
      MediaQuery.sizeOf(context).width,
    ).usesSideNavigation;
    final schedule = dependencies.schedule;
    final commands = <DesktopCommand>[];

    if (desktop) {
      final labels = ['前往课表', '前往空教室', '前往大纲与实验', '前往工具箱'];
      final descriptions = [
        '查看每周课程与日程',
        '按日期与时间段查询空闲教室',
        '课程大纲与实验系统',
        '全部校园服务与常用入口',
      ];
      final keywordSets = <List<String>>[
        const ['课表', '日程', 'calendar', 'schedule'],
        const ['空教室', '空闲教室', '教室', 'classroom'],
        const ['大纲', '实验', 'outline', 'experiment'],
        const ['工具箱', '应用中心', '功能', 'apps', 'toolbox'],
      ];
      for (var index = 0; index < _desktopNavItems.length; index++) {
        commands.add(
          DesktopCommand(
            id: 'desktop-nav-$index',
            label: labels[index],
            description: descriptions[index],
            icon: _desktopNavItems[index].activeIcon,
            shortcut: '${index + 1}',
            keywords: keywordSets[index],
            onInvoke: () => _selectDesktopModule(index),
          ),
        );
      }
      commands.add(
        DesktopCommand(
          id: 'open-account',
          label: '打开账号与同步',
          description: '登录、同步与校园数据',
          icon: Icons.person_outline_rounded,
          keywords: const ['账号', '个人', '登录', '同步', 'profile', 'account'],
          onInvoke: () => unawaited(openAccountDestination(context)),
        ),
      );
      commands.add(
        DesktopCommand(
          id: 'jump-today',
          label: '回到本周',
          description: '跳回当前真实所在周',
          icon: Icons.today_rounded,
          shortcut: 'T',
          keywords: const ['今天', '本周', 'today', 'current week'],
          onInvoke: _jumpToTodayDesktop,
        ),
      );
      commands.add(
        DesktopCommand(
          id: 'open-course-search',
          label: '搜索全校课程与大纲',
          description: '按课程名、教师或院系查询',
          icon: Icons.travel_explore_rounded,
          keywords: const ['搜课', '课程查询', '大纲', 'course', 'outline'],
          onInvoke: () => unawaited(_openCourseLocationFromDesktop()),
        ),
      );
      commands.add(
        DesktopCommand(
          id: 'export-ics',
          label: '导出课表（.ics）',
          description: '把课表导出为日历文件',
          icon: Icons.event_available_outlined,
          keywords: const ['导出', '日历', 'ics', 'export', 'calendar'],
          onInvoke: () => unawaited(_openCalendarExportFromDesktop()),
        ),
      );
      if (RuntimeSupport.isDesktop) {
        commands.add(
          DesktopCommand(
            id: 'mini-window',
            label: '打开迷你悬浮条',
            description: '置顶显示当前 / 下一节课与倒计时',
            icon: Icons.picture_in_picture_alt_rounded,
            keywords: const [
              '迷你',
              '悬浮',
              '置顶',
              '小窗',
              '画中画',
              'mini',
              'float',
              'pip',
            ],
            onInvoke: () => unawaited(_enterMiniMode()),
          ),
        );
      }

      // 周次：默认不列，输入数字或“第 12 周”才出现。
      for (
        var week = ScheduleViewModel.minWeek;
        week <= ScheduleViewModel.maxWeek;
        week++
      ) {
        commands.add(
          DesktopCommand(
            id: 'week-$week',
            label: '跳转到第 $week 周',
            description: '切换到该周的单周课表',
            icon: Icons.date_range_rounded,
            keywords: ['第$week周', '第 $week 周', '$week', '周次', 'week'],
            showOnEmptyQuery: false,
            onInvoke: () => _jumpToWeekDesktop(week),
          ),
        );
      }

      // 当前课表里的每门课：输入课程名 / 教师 / 课程号可直达，并在右侧面板
      // 选中；同一课程号（多个上课时段）只生成一条。
      final seenCourses = <String>{};
      for (final course in schedule.scheduleCourses) {
        final key = course.courseCode.isNotEmpty
            ? course.courseCode
            : '${course.title}|${course.teacher}';
        if (!seenCourses.add(key)) continue;
        final meta = [
          if (course.teacher.isNotEmpty) course.teacher,
          if (course.courseCode.isNotEmpty) course.courseCode,
        ].join(' · ');
        commands.add(
          DesktopCommand(
            id: 'course-$key',
            label: '在课表中查看 ${course.title}',
            description: meta.isEmpty ? '定位到课程并查看详情' : meta,
            icon: Icons.menu_book_outlined,
            keywords: [
              course.title,
              if (course.courseCode.isNotEmpty) course.courseCode,
              if (course.teacher.isNotEmpty) course.teacher,
              '课程',
              'course',
            ],
            showOnEmptyQuery: false,
            onInvoke: () => _openCourseOnSchedule(course),
          ),
        );
      }
    } else {
      for (var index = 0; index < _rootNavItems.length; index++) {
        commands.add(
          DesktopCommand(
            id: 'nav-$index',
            label: '前往${_rootNavItems[index].label}',
            description: index == 0
                ? '全部校园服务与常用入口'
                : index == 1
                ? '查看每周课程与日程'
                : '账号、同步与校园数据',
            icon: _rootNavItems[index].activeIcon,
            shortcut: '${index + 1}',
            keywords: switch (index) {
              0 => const ['apps', '应用中心', '功能'],
              1 => const ['课表', '日程', 'calendar', 'schedule'],
              _ => const ['个人', '登录', '账号', 'profile'],
            },
            onInvoke: () => viewModel.selectTab(index),
          ),
        );
      }
    }

    commands.addAll([
      DesktopCommand(
        id: 'open-settings',
        label: '打开设置',
        description: '主题、通知、课表显示与隐私',
        icon: Icons.settings_outlined,
        keywords: const ['设置', '偏好', '主题', '通知', '隐私', 'settings'],
        onInvoke: () => unawaited(_openDesktopSettings()),
      ),
      DesktopCommand(
        id: 'shortcuts',
        label: '查看键盘快捷键',
        description: 'Ctrl+K、1-4、←/→、T 与课程右键菜单',
        icon: Icons.keyboard_alt_outlined,
        keywords: const ['快捷键', '键盘', '帮助', 'help', 'shortcut'],
        onInvoke: () => unawaited(showDesktopShortcutsDialog(context)),
      ),
      if (loggedIn) ...[
        DesktopCommand(
          id: 'open-scores',
          label: '查看成绩',
          description: '当前学期的成绩与学分',
          icon: Icons.query_stats_rounded,
          keywords: const ['成绩', '学分', '绩点', 'scores'],
          onInvoke: () => unawaited(_openScoresFromDesktop()),
        ),
        DesktopCommand(
          id: 'open-exams',
          label: '查看考试安排',
          description: '考试时间与考场',
          icon: Icons.fact_check_outlined,
          keywords: const ['考试', '考场', 'exams'],
          onInvoke: () => unawaited(_openExamsFromDesktop()),
        ),
        if (dependencies.login.canResumeSession)
          DesktopCommand(
            id: 'resync',
            label: '重新同步课表与成绩',
            description: '从教务系统拉取最新数据',
            icon: Icons.sync_rounded,
            keywords: const ['同步', '刷新', '更新', 'sync', 'refresh'],
            onInvoke: () => unawaited(dependencies.login.resync()),
          ),
      ],
      DesktopCommand(
        id: 'toggle-theme',
        label: settings.themeMode == 'dark' ? '切换到浅色主题' : '切换到深色主题',
        description: '在浅色与深色之间切换',
        icon: settings.themeMode == 'dark'
            ? Icons.light_mode_outlined
            : Icons.dark_mode_outlined,
        keywords: const ['主题', '深色', '浅色', '夜间', 'theme', 'dark', 'light'],
        onInvoke: () => unawaited(
          settings.setThemeMode(
            settings.themeMode == 'dark' ? 'light' : 'dark',
          ),
        ),
      ),
    ]);
    return commands;
  }

  void _selectDesktopModule(int index) {
    if (index < 0 || index >= _desktopNavItems.length) return;
    if (index == _desktopIndex) return;
    setState(() {
      _desktopIndex = index;
      _visitedDesktopModules.add(index);
    });
  }

  void _jumpToWeekDesktop(int week) {
    final schedule = AppScope.of(context).schedule;
    _selectDesktopModule(0);
    schedule.selectWeek(week);
  }

  void _jumpToTodayDesktop() {
    final dependencies = AppScope.of(context);
    _selectDesktopModule(0);
    dependencies.schedule.jumpToCurrentWeek();
    dependencies.agenda.goToToday();
  }

  void _openCourseOnSchedule(CourseBlockData course) {
    _selectDesktopModule(0);
    _pendingCourseSelection.value = course;
  }

  Future<void> _openCourseLocationFromDesktop() async {
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: course_location_page.loadLibrary,
      path: '/course-location',
      builder: () => course_location_page.CourseLocationPage(),
    );
  }

  Future<void> _openCalendarExportFromDesktop() async {
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: calendar_export_page.loadLibrary,
      path: '/calendar-export',
      builder: () => calendar_export_page.CalendarExportPage(),
    );
  }

  Future<void> _enterMiniMode() async {
    if (!RuntimeSupport.isDesktop) {
      if (mounted) AppToast.show(context, '迷你悬浮条仅在桌面端可用');
      return;
    }
    if (!mounted || _miniMode) return;
    setState(() => _miniMode = true);
    await enterDesktopMiniWindow();
  }

  Future<void> _exitMiniMode() async {
    if (!mounted) return;
    setState(() => _miniMode = false);
    await restoreDesktopWindow();
  }

  Future<void> _openCommandPalette() async {
    if (!mounted) return;
    await showDesktopCommandPalette(context, commands: _desktopCommands());
  }

  /// 用户固定到侧栏的应用。存档里认不出的 id、当前账号不可见的入口直接跳过。
  List<FeatureEntry> _sidebarAppEntries(BuildContext context) {
    final apps = AppScope.of(context).apps;
    final visible = <String, FeatureEntry>{};
    for (final entry in featureEntries) {
      if (isSidebarPinnable(entry) &&
          isFeatureVisible(entry, isGraduate: apps.isGraduateAccount)) {
        visible[entry.id] = entry;
      }
    }
    return [for (final id in apps.desktopSidebarAppIds) ?visible[id]];
  }

  /// 悬浮导航条（外壳、宽度上限、键盘让位都在 widget 里）。
  /// 桌面端走四模块 + 用户固定应用的工作台；窄窗口保持「应用 / 课表 / 个人」三个 tab。
  Widget _buildShell(BuildContext context) {
    final desktop = WindowWidth.of(
      MediaQuery.sizeOf(context).width,
    ).usesSideNavigation;
    final apps = AppScope.of(context).apps;
    // 侧栏固定应用的变化来自设置：监听 AppsViewModel（聚合了设置与账号），
    // 在弹窗里勾选/取消后左侧栏与命令上下文立即同步，无需等页面返回。
    return ListenableBuilder(
      listenable: apps,
      builder: (context, _) {
        final pinnedEntries = desktop
            ? _sidebarAppEntries(context)
            : const <FeatureEntry>[];
        final pinnedItems = [
          for (final entry in pinnedEntries)
            FloatingNavBarItem(
              icon: entry.data.icon,
              activeIcon: entry.data.icon,
              label: entry.data.label,
            ),
        ];
        return AdaptiveNavShell(
          currentIndex: desktop ? _desktopIndex : viewModel.currentIndex,
          onTap: desktop ? _handleDesktopModuleTap : _handleNavTap,
          items: desktop ? _desktopNavItems : _rootNavItems,
          navItemKeys: desktop ? const <GlobalKey>[] : _rootNavItemKeys,
          pinnedItems: pinnedItems,
          onPinnedTap: desktop
              ? (index) {
                  if (index < 0 || index >= pinnedEntries.length) return;
                  openFeatureEntry(context, pinnedEntries[index]);
                }
              : null,
          onManagePinnedApps: desktop
              ? () => unawaited(showSidebarAppPicker(context))
              : null,
          onOpenCommandPalette: () => unawaited(_openCommandPalette()),
          onPreviousWeek: desktop && _desktopIndex == 0
              ? () => _jumpWeekDesktop(-1)
              : null,
          onNextWeek: desktop && _desktopIndex == 0
              ? () => _jumpWeekDesktop(1)
              : null,
          onToday: desktop && _desktopIndex == 0 ? _jumpToTodayDesktop : null,
          railFooter: [
            DesktopRailButton(
              icon: Icons.search_rounded,
              label: '命令',
              tooltip: '搜索页面、课程与操作',
              shortcut: 'Ctrl+K',
              onTap: () => unawaited(_openCommandPalette()),
            ),
            DesktopRailButton(
              icon: Icons.person_outline_rounded,
              label: '账号',
              tooltip: '账号与同步',
              onTap: () => unawaited(openAccountDestination(context)),
            ),
            DesktopRailButton(
              icon: Icons.settings_outlined,
              label: '设置',
              tooltip: '打开设置',
              onTap: () => unawaited(_openDesktopSettings()),
            ),
          ],
          child: desktop
              ? _buildDesktopPageStack(context)
              : Stack(
                  children: [
                    Positioned.fill(child: _buildPageStack(context)),
                    if (_showScheduleNavGuide && !desktop)
                      Positioned.fill(
                        child: FeatureGuideOverlay(
                          bottomObstruction: floatingNavBarCoverHeight(context),
                          steps: [
                            FeatureGuideStep(
                              targetKey: _rootNavItemKeys[1],
                              title: '双击课表回本周',
                              description: '双击底部「课表」即可回到本周。',
                            ),
                          ],
                          onFinished: () => unawaited(_finishScheduleNavGuide()),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }

  void _handleDesktopModuleTap(int index) {
    _selectDesktopModule(index);
  }

  void _jumpWeekDesktop(int delta) {
    final schedule = AppScope.of(context).schedule;
    if (schedule.showWholeSemester) schedule.showWholeSemester = false;
    schedule.changeWeek(delta);
  }

  /// 桌面四模块：课表 / 空教室 / 大纲与实验 / 工具箱。
  Widget _buildDesktopPageStack(BuildContext context) {
    _visitedDesktopModules.add(_desktopIndex);
    return Column(
      children: [
        SizedBox(
          height: 2,
          child: viewModel.isAutoSyncing
              ? const LinearProgressIndicator(minHeight: 2)
              : null,
        ),
        Expanded(
          child: IndexedStack(
            index: _desktopIndex,
            children: [
              for (var index = 0; index < _desktopNavItems.length; index++)
                TickerMode(
                  key: ValueKey<int>(100 + index),
                  enabled: index == _desktopIndex,
                  child: _visitedDesktopModules.contains(index)
                      ? _desktopPageFor(index)
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _desktopPageFor(int index) {
    switch (index) {
      case 0:
        return SchedulePage(selectionRequest: _pendingCourseSelection);
      case 1:
        return _DeferredDesktopModule(
          load: free_classrooms_page.loadLibrary,
          builder: (_) => free_classrooms_page.FreeClassroomsPage(),
        );
      case 2:
        return _DeferredDesktopModule(
          load: desktop_learning_page.loadLibrary,
          builder: (_) => desktop_learning_page.DesktopLearningPage(),
        );
      default:
        return const AppsPage();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        // 初始化还没完成时只铺一层与原生启动屏同色的背景。
        // 只有几十毫秒，不放转圈、不放启动页：任何额外的画面切换都会让
        // 用户觉得「启动了一次，又启动了一次」。
        if (!viewModel.hasCheckedStartup) {
          return const Scaffold();
        }
        // 只有「用户明确拒绝」才进拒绝页；「还没作答 / 存档里读不到已同意」
        // 一律走请求页，不再显示「未同意使用协议，当前无法使用应用」这句
        // 判决式文案。曾经两者共用同一个判据（只看同意布尔），任何让存档读到
        // false 的情形都会直接落到那句话上，而政策弹窗的判据是版本号——两边
        // 不同步时弹窗不再出现，用户无论同意与否都被这句话挡在外面。
        if (_agreementDeclined) {
          return _buildAgreementBlockedPage(context);
        }
        if (!viewModel.hasAcceptedUserAgreement) {
          return _buildConsentRequiredPage(context);
        }
        if (_miniMode) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) unawaited(_exitMiniMode());
            },
            child: DesktopMiniSchedule(
              onRestore: () => unawaited(_exitMiniMode()),
            ),
          );
        }
        // 外壳统一处理宽屏侧栏与底部胶囊，页面不再自己判断窗口宽度。
        return PopScope(
          // 根页默认按下返回键会直接退出应用，容易误触丢表单；改成
          // 「先回课表页，再按一次才退出」，细节见 _handleRootBack。
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _handleRootBack();
          },
          child: _buildShell(context),
        );
      },
    );
  }

  /// 首次进入课表 tab 时展示一次「双击底部「课表」回本周」引导。
  ///
  /// 只给手机底部导航形态用：桌面侧栏没有「双击课表 tab」这条手势。
  /// 已同意协议且有课表 tab（未停留在启动拦截页）才展示，避免和启动弹窗叠在一起。
  Future<void> _maybeShowScheduleNavGuide() async {
    if (_scheduleNavGuideChecked || !mounted) return;
    if (!viewModel.hasAcceptedUserAgreement) return;
    if (viewModel.currentIndex != 1) return;
    final scope = AppScope.of(context);
    if (WindowWidth.of(MediaQuery.sizeOf(context).width).usesSideNavigation) {
      return;
    }
    _scheduleNavGuideChecked = true;
    final seen = await scope.featureGuides.hasSeen(
      FeatureGuideStore.scheduleNavDoubleTap,
    );
    if (!mounted || seen || viewModel.currentIndex != 1) return;
    setState(() => _showScheduleNavGuide = true);
  }

  Future<void> _finishScheduleNavGuide() async {
    await AppScope.of(
      context,
    ).featureGuides.markSeen(FeatureGuideStore.scheduleNavDoubleTap);
    if (!mounted) return;
    setState(() => _showScheduleNavGuide = false);
  }

  /// tab 页本体：访问过的页才构建，构建后由 IndexedStack 常驻，切走再回来
  /// 不丢状态；TickerMode 停掉非当前页的动画。
  Widget _buildPageStack(BuildContext context) {
    _visitedTabs.add(viewModel.currentIndex);
    // 首次进入课表 tab 后补查引导：切到 tab 的那次点击回调里就安排检查。
    if (viewModel.currentIndex == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_maybeShowScheduleNavGuide());
      });
    }
    return Listener(
      // 连点「个人」的过程中，只要在页面里点了任何东西就从头数。
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handleBodyPointerDown,
      child: Column(
        children: [
          SizedBox(
            height: 2,
            child: viewModel.isAutoSyncing
                ? const LinearProgressIndicator(minHeight: 2)
                : null,
          ),
          Expanded(
            child: IndexedStack(
              index: viewModel.currentIndex,
              children: [
                for (var index = 0; index < 3; index++)
                  TickerMode(
                    key: ValueKey<int>(index),
                    enabled: index == viewModel.currentIndex,
                    child: _visitedTabs.contains(index)
                        ? _pageFor(index)
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 桌面模块的延迟加载壳：只有第一次切到该模块才触发代码分包加载。
class _DeferredDesktopModule extends StatefulWidget {
  const _DeferredDesktopModule({required this.load, required this.builder});

  final Future<void> Function() load;
  final WidgetBuilder builder;

  @override
  State<_DeferredDesktopModule> createState() => _DeferredDesktopModuleState();
}

class _DeferredDesktopModuleState extends State<_DeferredDesktopModule> {
  late final Future<void> _loading = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '模块加载失败：${snapshot.error}',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary(context)),
              ),
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        return widget.builder(context);
      },
    );
  }
}
