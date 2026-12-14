import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/deferred_navigation.dart';
import '../models/exam_entry.dart';
import '../models/nav_bar_style.dart';
import '../models/score_entry.dart';
import '../viewmodels/notice_view_model.dart';
import '../viewmodels/root_view_model.dart';
import '../widgets/app_toast.dart';
import '../widgets/clock_skew_notice.dart';
import '../widgets/data_collection_consent.dart';
import '../widgets/exam_score_alert_dialog.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/notice_dialog.dart';
import '../widgets/semester_start_date_sync.dart';
import '../widgets/update_dialog.dart';
import '../services/exam_score_alerts.dart';
import '../services/agenda_reminder_plan.dart';
import '../services/notification_service.dart';
import 'apps_page.dart';
// 诊断日志页也走延迟加载：只在隐藏入口或「关于」里打开，平时不该进首屏包。
import 'diagnostic_page.dart' deferred as diagnostic_page;
// 成绩与考试页只由「点通知」进入，改成 deferred：Web 端切出主 chunk，加载与
// 压栈统一走 pushDeferredPage（见 _openNotificationTarget）。
import 'agenda_page.dart' deferred as agenda_page;
import 'exams_page.dart' deferred as exams_page;
import 'login_page.dart';
import 'schedule_page.dart';
import 'week_change_settings_page.dart';
import 'scores_page.dart' deferred as scores_page;

class RootPage extends StatefulWidget {
  const RootPage({super.key});

  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage>
    with WidgetsBindingObserver {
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

  /// 上一次按系统返回键的时间：两次以内再按一次才退出应用。
  DateTime? _lastBackAt;

  /// 记录上次点击底部「课表」的时间，用于检测双击回到当前周。
  DateTime? _lastScheduleTap;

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
    _alertsChecking = true;
    try {
      final dependencies = AppScope.of(context);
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
      final scoreChanges = await dependencies.alerts.pendingScoreChanges(
        dependencies.scores.scores,
      );
      if (!mounted || scoreChanges.isEmpty) return;
      await _presentScoreAlert(scoreChanges);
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
        await dependencies.notifications.notifyExams(notified);
      }
      if (!mounted) return;
      await showExamAlertDialog(context, exams);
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
  Future<void> _presentScoreAlert(List<ScoreChange> changes) async {
    final dependencies = AppScope.of(context);
    final scores = dependencies.scores.scores;
    _alertPromptVisible = true;
    var notified = const <ScoreChange>[];
    try {
      if (dependencies.settings.scoreAlertNotificationEnabled) {
        notified = await dependencies.alerts.pendingScoreChanges(
          scores,
          slot: ScoreAlertSlot.notification,
        );
        if (notified.isNotEmpty) {
          await dependencies.notifications.notifyScoreChanges(notified);
        }
      }
      if (!mounted) return;
      await showScoreAlertDialog(context, changes);
    } finally {
      _alertPromptVisible = false;
    }
    if (!mounted) return;
    await dependencies.alerts.markScoreChangesHandled(scores);
    if (notified.isNotEmpty) {
      await dependencies.alerts.markScoreChangesHandled(
        scores,
        slot: ScoreAlertSlot.notification,
      );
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
          content: const Text(
            '登录前记录的日程与待办还在本机。并入后只补入本账号没有的条目，'
            '不会覆盖已有内容。',
          ),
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

  /// 悬浮导航条（外壳、宽度上限、键盘让位都在 widget 里）。
  /// 宽屏侧边导航。与底部胶囊共用同一组入口和切换逻辑，只是空间关系不同。
  Widget _buildNavRail(BuildContext context) {
    return NavigationRail(
      selectedIndex: viewModel.currentIndex,
      onDestinationSelected: _handleNavTap,
      labelType: NavigationRailLabelType.all,
      backgroundColor: AppColors.surfaceLow(context),
      destinations: const [
        NavigationRailDestination(
          icon: Icon(Icons.apps_outlined),
          selectedIcon: Icon(Icons.apps_rounded),
          label: Text('应用'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.calendar_view_week_outlined),
          selectedIcon: Icon(Icons.calendar_view_week_rounded),
          label: Text('课表'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: Text('个人'),
        ),
      ],
    );
  }

  Widget _buildFloatingNav(BuildContext context) {
    // 贴底样式与悬浮样式共用同一套按钮，只是外壳不同（见 FloatingNavBarSlot）。
    final docked =
        AppScope.of(context).settings.navBarStyle == NavBarStyle.docked;
    return FloatingNavBarSlot(
      docked: docked,
      currentIndex: viewModel.currentIndex,
      onTap: _handleNavTap,
      items: const [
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
      ],
    );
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
        // 底栏是否压在内容上方：悬浮 + 允许内容穿过时才为真。关掉后底栏正常
        // 占据底部空间，各页的 floatingNavBarInset() 也按同一判据返回 0。
        final navOverlaysContent = navBarOverlaysContent(context);
        // 宽屏（平板横屏/桌面/Web）把底部胶囊换成侧边 NavigationRail：
        // 手机壳拉宽后底部导航会离拇指很远，侧栏更接近桌面应用的空间关系。
        final wide = MediaQuery.sizeOf(context).width >= 900;
        // 访问过的 tab 才真正构建，避免冷启动一次建三个页面；建好后用
        // IndexedStack 常驻，切走再回来不会丢状态（滚动位置、输入内容等）。
        _visitedTabs.add(viewModel.currentIndex);
        return PopScope(
          // 根页默认按下返回键会直接退出应用，容易误触丢表单；改成
          // 「先回课表页，再按一次才退出」，细节见 _handleRootBack。
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _handleRootBack();
          },
          child: Scaffold(
            // 页面铺满整屏，导航条浮在上面：这才有「内容从条子身后穿过」的观感。
            // 各 tab 页自己用 floatingNavBarInset() 留出底部空间（见浮条 widget）。
            extendBody: navOverlaysContent && !wide,
            body: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  if (wide) _buildNavRail(context),
                  if (wide) const VerticalDivider(width: 1),
                  Expanded(
                    child: Listener(
                      // 连点「个人」的过程中，只要在页面里点了任何东西（卡片、按钮、
                      // 空白处）就从头数：这个入口要求"连续且不夹杂其他操作"。
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: _handleBodyPointerDown,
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
                            // IndexedStack 让三个 tab 常驻：切页不再销毁页面状态。
                            // TickerMode 把非当前页的动画/ticker 停掉，避免后台空转。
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
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: wide ? null : _buildFloatingNav(context),
          ),
        );
      },
    );
  }
}
