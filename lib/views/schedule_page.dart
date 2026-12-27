import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/a11y_announce.dart';
import '../app/account_navigation.dart';
import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../app/route_observer.dart';
import '../app/deferred_navigation.dart';
import '../app/motion_spec.dart';
import '../app/window_size.dart';
import '../models/agenda_entry.dart';
import '../repositories/feature_guide_store.dart';
import '../widgets/feature_guide_overlay.dart';
import '../models/agenda_schedule_link.dart';
import '../models/agenda_view_mode.dart';
import '../models/course_block_data.dart';
import '../models/course_overlap_order.dart';
import '../models/peer_overlay_course.dart';
import '../models/schedule_row_height_mode.dart';
import '../models/schedule_snapshot.dart';
import '../repositories/account_repository.dart';
import '../services/export_delivery.dart';
import '../services/image_save_service.dart';
import '../services/peer_schedule_service.dart';
import '../services/screenshot_watch.dart';
import '../viewmodels/agenda_view_model.dart';
import '../viewmodels/schedule_view_model.dart';
import '../data/schedule_data.dart';
// 设置页与自定义课程编辑器都只在用户点开时才用得到，改成 deferred 导入：
// Web 端会被切到独立 chunk，首屏少下一块（自定义课程编辑器同时被课表网格引用，
// 见 lib/widgets/schedule_grid.dart）。
import 'custom_courses_page.dart' deferred as custom_courses_page;
import 'agenda_page.dart' deferred as agenda_page;
import 'settings_page.dart' deferred as settings_page;
import 'schedule_fullscreen_page.dart';
import '../widgets/agenda_course_sheet.dart';
import '../widgets/agenda_editor_sheet.dart';
import '../widgets/agenda_quick_add_sheet.dart';
import '../widgets/schedule_agenda_tray.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/course_week_change_card.dart';
import '../widgets/day_agenda_view.dart';
import '../widgets/desktop/schedule_context_panel.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/schedule_grid.dart';
import '../widgets/schedule_more_menu.dart';
import '../widgets/schedule_top_toolbar.dart';
import '../widgets/schedule_share_card.dart';
import '../widgets/schedule_view_switch.dart';
import '../widgets/screenshot_privacy_hint.dart';
import '../widgets/semester_start_date_hint.dart';
import '../widgets/week_selector.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, this.selectionRequest});

  /// 桌面命令面板选中某门课程后，通过它把选中请求递进课表页。
  final ValueNotifier<CourseBlockData?>? selectionRequest;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> with RouteAware {
  late final ScheduleViewModel viewModel = AppScope.of(context).schedule;
  late final PeerScheduleService _peerService = PeerScheduleService(
    accountKeyProvider: () => AppScope.of(context).account.lastLoginStudentId,
  );

  AccountRepository? _account;
  String? _accountScope;
  int _peerLoadGeneration = 0;

  /// 本机保存的同学课表；为空表示还没用过协作功能，不显示叠加入口。
  List<ScheduleSnapshot> _peers = const [];

  /// 分享图正在生成：避免连点叠出好几张离屏画布。
  bool _sharingSchedule = false;

  /// 课表页当前是否显示单日视图。
  ///
  /// 只存在会话内，不落盘：它是「看哪一屏」的临时选择，不该影响下次启动。
  bool _dayMode = false;

  /// 宽屏右侧上下文面板是否展开。
  bool _contextPanelVisible = true;

  /// 周次选择浮层的锚点：用顶部横条的实际矩形定位浮层。
  final GlobalKey _weekPickerAnchorKey = GlobalKey();
  bool _weekPickerOpen = false;

  /// 当前选中的课程（右侧面板显示课程详情）；为空时显示今日概览。
  CourseBlockData? _selectedCourse;

  ///
  /// 周课表按周分页后相邻周各有一个网格实例，键也按周各备一个；整学期
  /// 视图单独一个。GlobalKey 不能在不同页面之间复用，否则翻页时会丢状态。
  final Map<int, GlobalKey<ScheduleGridState>> _weekGridKeys = {};
  final GlobalKey<ScheduleGridState> _semesterGridKey =
      GlobalKey<ScheduleGridState>();

  /// 周课表横向分页：与日程的周条 / 日页共用同一套 PageView 手感。
  late final PageController _weekPagerController;
  bool _weekSyncScheduled = false;

  /// 程序化跨多周翻页动画进行中：期间 PageView 会逐页触发 `onPageChanged`，
  /// 不能让它回写 viewModel（否则会触发新的同步、打断本次动画）。
  bool _weekPagerAnimating = false;

  final GlobalKey _agendaButtonKey = GlobalKey();
  bool _draggingAgendaButton = false;
  bool _agendaButtonEditing = false;
  double? _agendaButtonRight;
  double? _agendaButtonBottom;
  double? _agendaButtonDragStartRight;
  double? _agendaButtonDragStartBottom;

  /// 首次引导：长按拖动待办按钮。
  bool _showAgendaGuide = false;
  bool _agendaGuideChecked = false;

  /// 设置变化时重建页头（例如在设置页关闭姓名学号显示）。
  Listenable? _settings;

  @override
  void initState() {
    super.initState();
    _weekPagerController = PageController(
      initialPage: viewModel.selectedWeek - ScheduleViewModel.minWeek,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_maybeShowAgendaGuide());
    });
    final account = AppScope.of(context).account;
    _account = account;
    _accountScope = account.lastLoginStudentId;
    account.addListener(_onAccountChanged);
    viewModel.addListener(_onScheduleChanged);
    unawaited(ScreenshotWatch.instance.add(_handleScreenshot));
    unawaited(_reloadPeers());
    widget.selectionRequest?.addListener(_consumeSelectionRequest);
    viewModel.weekViewRequest.addListener(_consumeWeekViewRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumeSelectionRequest();
    });
  }

  /// 日程页点「周」后回到这里：确保原课表页退出单日 / 整学期，展示单周课表。
  void _consumeWeekViewRequest() {
    if (!mounted) return;
    if (_dayMode) {
      setState(() {
        _dayMode = false;
        _selectedCourse = null;
      });
    }
    // 从单日视图切回时可能是在 _dayMode 期间换的周，分页器当时没有跟；
    // 退出单日后补一次对齐。
    _onScheduleChanged();
  }

  /// 日 / 月 / 清单由独立日程页承载，课表页只保留周课表与整学期。
  Future<void> _openAgendaCalendar({
    AgendaViewMode initialMode = AgendaViewMode.timeline,
  }) async {
    final agenda = AppScope.of(context).agenda;
    _alignAgendaDate(agenda);
    await agenda.setViewMode(initialMode);
    await agenda_page.loadLibrary();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => agenda_page.AgendaPage()),
    );
  }

  /// 命令面板选了某门课：切到包含它的周次、退出单日/整学期视图，并选中进右侧面板。
  void _consumeSelectionRequest() {
    final request = widget.selectionRequest?.value;
    if (request == null || !mounted) return;
    widget.selectionRequest!.value = null;
    final weeks = request.activeWeeks;
    final targetWeek = weeks.isEmpty
        ? viewModel.selectedWeek
        : weeks.contains(viewModel.selectedWeek)
        ? viewModel.selectedWeek
        : weeks.reduce(
            (a, b) =>
                (a - viewModel.selectedWeek).abs() <=
                    (b - viewModel.selectedWeek).abs()
                ? a
                : b,
          );
    if (viewModel.showWholeSemester || viewModel.selectedWeek != targetWeek) {
      viewModel.selectWeek(targetWeek);
    }
    setState(() {
      _dayMode = false;
      _selectedCourse = request;
      _contextPanelVisible = true;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = AppScope.of(context).settings;
    if (!identical(_settings, settings)) {
      _settings?.removeListener(_onSettingsChanged);
      _settings = settings;
      settings.addListener(_onSettingsChanged);
    }
    final route = ModalRoute.of(context);
    if (route != null) appRouteObserver.subscribe(this, route);
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _maybeShowAgendaGuide() async {
    if (_agendaGuideChecked || !mounted) return;
    _agendaGuideChecked = true;
    final scope = AppScope.of(context);
    final seen = await scope.featureGuides.hasSeen(
      FeatureGuideStore.scheduleAgendaButton,
    );
    if (!mounted || seen) return;
    if (!scope.settings.scheduleAgendaButtonVisible) return;
    setState(() => _showAgendaGuide = true);
  }

  Future<void> _finishAgendaGuide() async {
    await AppScope.of(context).featureGuides.markSeen(
      FeatureGuideStore.scheduleAgendaButton,
    );
    if (!mounted) return;
    setState(() => _showAgendaGuide = false);
  }

  /// 从别的页面（尤其是「课表协作」）返回时重读一次同学课表。
  @override
  void didPopNext() {
    unawaited(_reloadPeers());
  }

  /// 切换账号后重新读取新学号的叠加同学课表，并清掉旧账号留下的叠加勾选。
  void _onAccountChanged() {
    final next = _account?.lastLoginStudentId;
    if (next == _accountScope) return;
    _accountScope = next;
    if (!mounted) return;
    if (_peers.isNotEmpty) {
      setState(() => _peers = const []);
    }
    unawaited(_reloadPeers());
  }

  Future<void> _reloadPeers() async {
    final generation = ++_peerLoadGeneration;
    final scope = _accountScope;
    final peers = await _peerService.loadAll();
    if (!mounted ||
        generation != _peerLoadGeneration ||
        scope != _accountScope) {
      return;
    }
    setState(() => _peers = peers);
    final settings = AppScope.of(context).settings;
    final available = {for (final peer in peers) peer.id};
    final current = settings.visiblePeerIds;
    final kept = [
      for (final id in current)
        if (available.contains(id)) id,
    ];
    if (kept.length != current.length) {
      unawaited(settings.setVisiblePeerIds(kept));
    }
  }

  /// 叠加层要画哪些课：只取当前勾选的同学、指定周有课的条目。
  ///
  /// [week] 为空表示整学期视图（不按周过滤）；分页里每一页传各自的周次。
  List<PeerOverlayCourse> _overlayCoursesForWeek(int? week) {
    final ids = AppScope.of(context).settings.visiblePeerIds;
    if (ids.isEmpty || _peers.isEmpty) return const [];
    final whole = week == null;
    final result = <PeerOverlayCourse>[];
    for (final peer in _peers) {
      if (!ids.contains(peer.id)) continue;
      for (final course in peer.courses) {
        // 整学期视图不按周过滤，和主线课表保持同一套取舍。
        if (!whole && course.weeks.isNotEmpty && !course.weeks.contains(week)) {
          continue;
        }
        result.add(
          PeerOverlayCourse(
            owner: peer.displayOwner,
            title: course.title,
            dayIndex: course.dayIndex,
            startSection: course.startSection,
            sectionCount: course.sectionCount,
          ),
        );
      }
    }
    return result;
  }

  /// 选择要在课表上叠加谁。
  Future<void> _pickOverlayPeers() async {
    await _reloadPeers();
    if (!mounted) return;
    if (_peers.isEmpty) return;
    final settings = AppScope.of(context).settings;
    final selected = {...settings.visiblePeerIds};
    final confirmed = await showAppSheet<Set<String>>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setLocal) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.92,
          snap: true,
          snapSizes: const [0.5, 0.92],
          builder: (sheetContext, scrollController) => ListView(
            controller: scrollController,
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  '叠加显示',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(sheetContext),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '勾选的课表会以浅色叠在你的课表上，重叠处以你的课为准。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppColors.textSecondary(sheetContext),
                  ),
                ),
              ),
              for (final peer in _peers)
                CheckboxListTile(
                  value: selected.contains(peer.id),
                  onChanged: (value) => setLocal(() {
                    if (value == true) {
                      selected.add(peer.id);
                    } else {
                      selected.remove(peer.id);
                    }
                  }),
                  title: Text(peer.displayOwner),
                  subtitle: Text('${peer.courses.length} 门课'),
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(selected),
                  child: const Text('完成'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == null || !mounted) return;
    await settings.setVisiblePeerIds(confirmed.toList());
    if (mounted) setState(() {});
  }

  /// 右侧面板勾选「课表叠加」后立即落盘并重绘主网格。
  Future<void> _setVisiblePeers(Set<String> ids) async {
    await AppScope.of(context).settings.setVisiblePeerIds(ids.toList());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _account?.removeListener(_onAccountChanged);
    viewModel.removeListener(_onScheduleChanged);
    _weekPagerController.dispose();
    _settings?.removeListener(_onSettingsChanged);
    widget.selectionRequest?.removeListener(_consumeSelectionRequest);
    viewModel.weekViewRequest.removeListener(_consumeWeekViewRequest);
    ScreenshotWatch.instance.remove(_handleScreenshot);
    appRouteObserver.unsubscribe(this);
    super.dispose();
  }

  GlobalKey<ScheduleGridState> _gridKeyFor(int week) =>
      _weekGridKeys.putIfAbsent(week, () => GlobalKey<ScheduleGridState>());

  /// 视图模型改了选中周（周次下拉、键盘翻周、命令面板、回到本周等）后，
  /// 把分页控制器对齐到同一页。与日程页 `_moveController` 同一套规则：
  /// 相邻一周用动画滑过去，跨多周直接跳，减少动态效果时一律直接跳。
  void _onScheduleChanged() {
    if (!mounted || _weekSyncScheduled) return;
    _weekSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _weekSyncScheduled = false;
      if (!mounted) return;
      _syncWeekPager();
    });
  }

  void _syncWeekPager() {
    if (_dayMode || viewModel.showWholeSemester) return;
    if (_weekPagerAnimating) return;
    final controller = _weekPagerController;
    if (!controller.hasClients) return;
    final target = viewModel.selectedWeek - ScheduleViewModel.minWeek;
    final current = controller.page?.round();
    if (current == target) return;
    if (!MotionSpec.reduced(context) && current != null) {
      // 跨一周：沿用既有的一次性 220ms 翻页。
      // 跨多周（如「回本周」）：同样让整页滑动翻过去，不做瞬时跳页；
      // 页数越多时长略增，但封顶，避免 20 多周拖太久。
      final distance = (target - current).abs();
      final duration = distance <= 1
          ? MotionSpec.state
          : Duration(
              milliseconds:
                  (MotionSpec.state.inMilliseconds +
                          (distance - 1) * _syncWeekPagerMsPerExtraPage)
                      .clamp(MotionSpec.state.inMilliseconds,
                          _syncWeekPagerMaxMs)
                      .toInt(),
            );
      _weekPagerAnimating = true;
      unawaited(
        controller
            .animateToPage(
              target,
              duration: duration,
              curve: MotionSpec.decelerate,
            )
            .whenComplete(() {
              _weekPagerAnimating = false;
              // 动画期间被挡下的选中周变更，在动画结束后再对齐一次。
              if (mounted) _onScheduleChanged();
            }),
      );
      return;
    }
    controller.jumpToPage(target);
  }

  /// 跨多周动画时，每多一周增加的毫秒数。
  static const int _syncWeekPagerMsPerExtraPage = 28;

  /// 跨多周动画时长的上限（毫秒）。
  static const int _syncWeekPagerMaxMs = 520;

  /// 用户跟手翻到另一周：翻页本身已经给出方向与进度，这里只把选中周、
  /// 选中课程和读屏播报同步过去。
  void _onWeekPageChanged(int page) {
    // 程序化跨多周翻页时，中间页也会触发 onPageChanged；此时选中周已经
    // 是目标周，不再回写，避免把动画打断。
    if (_weekPagerAnimating) return;
    final week = ScheduleViewModel.minWeek + page;
    if (week == viewModel.selectedWeek) return;
    viewModel.selectWeek(week);
    setState(() {
      _selectedCourse = null;
    });
    HapticFeedback.selectionClick();
    announceForA11y(context, '第 $week 周');
    AppScope.of(context).diagnostics.addAction('切换周次', detail: '第 $week 周');
  }

  /// 截屏时提醒：只有这一页在最上层、且姓名 / 学号确实露着才提示。
  ///
  /// 用户点头像旁的「眼睛」隐藏之后就不再提示——那时截图里本来也没有能识别
  /// 身份的东西，再提醒只是噪音。
  void _handleScreenshot() {
    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final hasName = viewModel.studentName != null;
    final hidden =
        !AppScope.of(context).settings.showStudentNameInSchedule ||
        viewModel.hideStudentName;
    debugPrint(
      '[screenshot] schedule: current=$isCurrent hasName=$hasName hidden=$hidden',
    );
    if (!isCurrent) return;
    if (hidden || !hasName) return;
    showScreenshotPrivacyHint(context);
  }

  /// 进全屏：把此刻正在画的这份课表原样交给全屏页。
  ///
  /// 顶部学期卡片与底部导航条都在 RootPage 的 Scaffold 里，推一张新路由过去
  /// 天然把它们盖住，不用为此在页面之间传递「要不要显示导航条」的状态。
  void _openFullscreen() {
    AppScope.of(context).diagnostics.addAction('全屏查看课表');
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ScheduleFullscreenPage(
            weekLabel: viewModel.showWholeSemester
                ? '整学期 · 全部课程'
                : '第 ${viewModel.selectedWeek} 周',
            buildCourses: () => viewModel.visibleCourses([
              ...viewModel.scheduleCourses,
              ...viewModel.examCourses(),
            ]),
            headerDates: viewModel.showWholeSemester
                ? null
                : viewModel.headerDates(),
            currentWeek: viewModel.showWholeSemester
                ? null
                : viewModel.selectedWeek,
            backgroundImageBytes: viewModel.scheduleBackgroundBytes,
            backgroundVideoPath: viewModel.scheduleBackgroundVideoPath,
            backgroundImageOpacity: viewModel.scheduleBackgroundOpacity,
            backgroundImageTransform: viewModel.scheduleBackgroundTransform,
            peerOverlayCourses: _overlayCoursesForWeek(
              viewModel.showWholeSemester ? null : viewModel.selectedWeek,
            ),
            onRefresh: _handleRefresh,
            onEmptySlotLongPress: _openCustomCourseEditorAtSlot,
          ),
        ),
      ),
    );
  }

  /// 导出前先问一句：这次带不带自定义背景、带不带学号姓名。
  ///
  /// 这两样都是「发出去就收不回」的东西，**不替用户做默认决定**。背景与身份
  /// 都没有可选项时不再多弹一层，按用户点的动作直接生成并保存或分享。
  Future<void> _openExportOptions(ExportDelivery delivery) async {
    if (_sharingSchedule || !mounted) return;
    final hasBackground =
        viewModel.scheduleBackgroundBytes != null ||
        (viewModel.scheduleBackgroundVideoPath?.isNotEmpty ?? false);
    // 顶部已经点了「隐藏姓名」或设置里关闭了姓名学号显示，就不提供这一项：
    // 那是用户对外的表态，分享图不该绕过它。
    final hideIdentity =
        !AppScope.of(context).settings.showStudentNameInSchedule ||
        viewModel.hideStudentName;
    final identity = hideIdentity ? null : viewModel.studentName;
    final hasIdentity = identity != null && identity.trim().isNotEmpty;

    if (!hasBackground && !hasIdentity) {
      await _exportScheduleImage(
        const _ScheduleShareOptions(withBackground: false, withIdentity: false),
        delivery,
      );
      return;
    }

    var withBackground = hasBackground;
    var withIdentity = hasIdentity;
    final saving = delivery == ExportDelivery.save;
    final options = await showAppDialog<_ScheduleShareOptions>(
      context: context,
      icon: saving ? Icons.download_rounded : Icons.ios_share_rounded,
      title: saving ? '保存课表图片' : '分享课表图片',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasBackground)
              SwitchListTile(
                value: withBackground,
                contentPadding: EdgeInsets.zero,
                title: const Text('带上自定义背景'),
                subtitle: Text(
                  viewModel.scheduleBackgroundBytes != null
                      ? '图片背景会原样画进分享图。'
                      : '视频背景在截图里画不出来，会自动退回纯色底。',
                ),
                onChanged: (value) =>
                    setDialogState(() => withBackground = value),
              ),
            if (hasIdentity)
              SwitchListTile(
                value: withIdentity,
                contentPadding: EdgeInsets.zero,
                title: const Text('印上姓名学号'),
                subtitle: Text(identity),
                onChanged: (value) =>
                    setDialogState(() => withIdentity = value),
              ),
            const SizedBox(height: 4),
            Text(
              '分享图只含学期、周次与整张课表，不含顶部卡片和底部导航栏。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppDialogAction(
          label: saving ? '生成并保存' : '生成并分享',
          variant: AppDialogActionVariant.primary,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(
            _ScheduleShareOptions(
              withBackground: withBackground,
              withIdentity: withIdentity,
            ),
          ),
        ),
      ],
      barrierDismissible: true,
    );
    if (options == null || !mounted) return;
    await _exportScheduleImage(options, delivery);
  }

  /// 把当前课表截成一张图，再按用户选择的动作保存或交给系统分享。
  ///
  /// 和学期报告用的是同一套离屏渲染：把卡片插进 Overlay 再挪到屏幕外，既能被
  /// 完整布局绘制，用户又看不见；直接在页面里抓只能抓到一屏，滚出视口的部分
  /// 会被裁掉。导出图只含「学期 + 周次（+ 姓名学号）+ 课表 + 梨课程水印」，
  /// 不带顶部卡片与底部导航条。
  Future<void> _exportScheduleImage(
    _ScheduleShareOptions options,
    ExportDelivery delivery,
  ) async {
    if (_sharingSchedule || !mounted) return;
    _sharingSchedule = true;
    final overlay = Overlay.of(context, rootOverlay: true);
    final boundaryKey = GlobalKey();
    final media = MediaQuery.of(context);
    final courses = viewModel.visibleCourses([
      ...viewModel.scheduleCourses,
      ...viewModel.examCourses(),
    ]);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -2000,
        top: 0,
        child: Material(
          type: MaterialType.transparency,
          child: MediaQuery(
            // 固定画布 + 固定字号：360 宽里排下的东西必须处处一致，跟随系统
            // 字号会直接把卡片撑破。
            data: media.copyWith(textScaler: TextScaler.noScaling),
            child: RepaintBoundary(
              key: boundaryKey,
              child: ScheduleShareCard(
                semester: viewModel.semesterName ?? '未知学期',
                weekLabel: viewModel.showWholeSemester
                    ? '整学期 · 全部课程'
                    : '第 ${viewModel.selectedWeek} 周',
                identity: options.withIdentity ? viewModel.studentName : null,
                days: scheduleDays,
                headerDates: viewModel.showWholeSemester
                    ? null
                    : viewModel.headerDates(),
                times: scheduleTimes,
                endTimes: scheduleEndTimes,
                courses: courses,
                currentWeek: viewModel.showWholeSemester
                    ? null
                    : viewModel.selectedWeek,
                backgroundImageBytes: options.withBackground
                    ? viewModel.scheduleBackgroundBytes
                    : null,
                backgroundVideoPath: options.withBackground
                    ? viewModel.scheduleBackgroundVideoPath
                    : null,
                backgroundImageOpacity: viewModel.scheduleBackgroundOpacity,
                backgroundImageTransform: viewModel.scheduleBackgroundTransform,
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      // 插进去之后要等一帧完成布局，字体与课程卡片才有内容可截。
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (!mounted) return;
      final boundary =
          boundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      // 部分 GPU 最大纹理边长只有 8192，超了整个导出会失败，按最长边收口。
      final ratio = (8192 / boundary.size.longestSide).clamp(1.0, 3.0);
      final image = await boundary.toImage(pixelRatio: ratio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null || !mounted) return;
      final bytes = data.buffer.asUint8List();
      final subject = '${viewModel.semesterName ?? ''} 课表'.trim();
      if (delivery == ExportDelivery.save) {
        AppScope.of(context).diagnostics.addAction('保存课表图片');
        final result = await saveImageToGallery(
          bytes: bytes,
          fileName: '梨课程课表.png',
          sourceUrl: '',
          mimeType: 'image/png',
        );
        if (!mounted) return;
        AppToast.show(
          context,
          result.message,
          duration: const Duration(seconds: 5),
          action: result.saved
              ? SnackBarAction(
                  label: '分享',
                  onPressed: () =>
                      unawaited(_shareScheduleImageBytes(bytes, subject)),
                )
              : null,
        );
      } else {
        AppScope.of(context).diagnostics.addAction('分享课表图片');
        await _shareScheduleImageBytes(bytes, subject);
      }
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        delivery == ExportDelivery.save ? '保存失败：$error' : '分享失败：$error',
        error: true,
      );
    } finally {
      entry.remove();
      _sharingSchedule = false;
    }
  }

  Future<void> _shareScheduleImageBytes(Uint8List bytes, String subject) async {
    if (!mounted) return;
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes, name: '梨课程课表.png', mimeType: 'image/png'),
          ],
          fileNameOverrides: const ['梨课程课表.png'],
          subject: subject,
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        '分享失败：${error.toString().replaceFirst('Exception: ', '')}',
        error: true,
      );
    }
  }

  /// 当前视图形态。三个入口（周课表 / 单日 / 整学期）共用这一份判定。
  ScheduleViewMode get _scheduleViewMode {
    if (_dayMode) return ScheduleViewMode.day;
    if (viewModel.showWholeSemester) return ScheduleViewMode.semester;
    return ScheduleViewMode.week;
  }

  /// 统一切换视图形态。
  ///
  /// 以前周课表、单日、整学期由两个布尔量分别维护，从单日直接切整学期时会
  /// 出现两个状态同时为真的中间态。现在所有入口都调用这里，状态只改一次。
  void _setScheduleView(ScheduleViewMode mode) {
    // 日 / 月 / 清单由独立日程页承载：这里把「单日」当作入口打开它，
    // 不在原课表页再维护第二套单日界面。
    if (mode == ScheduleViewMode.day) {
      unawaited(_openAgendaCalendar(initialMode: AgendaViewMode.timeline));
      return;
    }
    if (mode == _scheduleViewMode) return;
    final previous = _scheduleViewMode;
    setState(() {
      _dayMode = false;
      viewModel.showWholeSemester = mode == ScheduleViewMode.semester;
      _selectedCourse = null;
    });
    AppScope.of(context).diagnostics.addAction(
      mode == ScheduleViewMode.week ? '切换到周课表' : '切换为整学期课表',
    );
    // 整学期与单周的差别不一定一眼能看出来（整学期视图要滚动才察觉），
    // 提示文案与诊断日志保持同口径。
    if (previous == ScheduleViewMode.semester ||
        mode == ScheduleViewMode.semester) {
      AppToast.show(
        context,
        mode == ScheduleViewMode.semester ? '已切换为整学期课表' : '已切换为单周课表',
        duration: const Duration(seconds: 2),
      );
    }
  }

  /// 单周 ↔ 整学期切换。
  ///
  /// 原先这是周次栏上一个独立图标按钮，和「周次下拉」「更多」并排成三列，
  /// 横向被撑得很散。它本质也是"视图切换"，收进「更多」后周次栏只剩
  /// 下拉 + 一个菜单按钮，间距立刻回到正常。
  void _toggleWholeSemester() {
    _setScheduleView(
      viewModel.showWholeSemester
          ? ScheduleViewMode.week
          : ScheduleViewMode.semester,
    );
  }

  /// 窄屏顶部信息条。
  ///
  /// 原来的抬头卡片把学期/姓名、周次、更多排成两行，加上 40 的图标命中区，
  /// 实际高度接近 96；手机上一屏能看到的课表因此少了一节。这里压成一行：
  /// 左侧两行文字（学期 + 姓名/状态），右侧周次与更多；姓名显示开关和同学
  /// 课表叠加入口收进「更多」菜单，不再各占一个 40 的图标位。
  Widget _buildCompactHero(
    BuildContext context, {
    required bool compact,
    required bool showLoginHint,
    required bool hasCachedOnlineSchedule,
  }) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final onHero = AppColors.heroOnSurface(context);
    final title = viewModel.headerTitle;
    final signingIn = viewModel.isSigningIn;
    final studentName = viewModel.studentName;
    final showIdentity =
        studentName != null && settings.showStudentNameInSchedule;
    final hidden =
        !settings.showStudentNameInSchedule || viewModel.hideStudentName;
    String? subtitle;
    if (!showIdentity && studentName == null && !signingIn) {
      if (showLoginHint) {
        subtitle = '未登录';
      } else if (hasCachedOnlineSchedule) {
        subtitle = viewModel.isSyncing ? '正在同步…' : '显示缓存';
      }
    }
    final weekLocked = viewModel.showWholeSemester || _dayMode;
    final peersVisible = settings.visiblePeerIds.isNotEmpty;
    return Container(
      key: const ValueKey('schedule-compact-hero'),
      constraints: const BoxConstraints(minHeight: 56),
      padding: EdgeInsets.fromLTRB(compact ? 10 : 12, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.heroSurface(context),
        borderRadius: BorderRadius.circular(compact ? 18 : 22),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (signingIn) ...[
                      ExcludeSemantics(
                        child: SizedBox(
                          width: compact ? 12 : 14,
                          height: compact ? 12 : 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: onHero,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onHero,
                          fontSize: compact ? 14 : 15,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
                if (showIdentity || subtitle != null) ...[
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      if (showIdentity)
                        Flexible(
                          child: _StudentIdentityButton(
                            text: hidden
                                ? _maskValue(studentName)
                                : studentName,
                            color: onHero,
                            textColor: onHero.withValues(alpha: 0.86),
                            compact: compact,
                            fontSize: compact ? 11 : 11.5,
                            hidden: hidden,
                            onTap: _toggleStudentNameVisibility,
                          ),
                        )
                      else if (subtitle != null)
                        Flexible(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: onHero.withValues(alpha: 0.86),
                              fontSize: compact ? 11 : 11.5,
                              height: 1.2,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          Opacity(
            opacity: weekLocked ? 0.55 : 1,
            child: IgnorePointer(
              ignoring: weekLocked,
              child: WeekSelector(
                compact: true,
                value: viewModel.selectedWeek,
                currentWeek: viewModel.currentWeek,
                onTap: showLoginHint ? null : _openWeekPicker,
                onBackToCurrent: viewModel.jumpToCurrentWeek,
              ),
            ),
          ),
          const SizedBox(width: 2),
          ScheduleMoreMenuButton(
            compact: true,
            foreground: onHero,
            dayMode: _dayMode,
            wholeSemester: viewModel.showWholeSemester,
            oneScreenMode:
                settings.scheduleRowHeightMode == ScheduleRowHeightMode.even,
            canToggleStudentName: showIdentity,
            hideStudentName: hidden,
            canOverlayPeers: _peers.isNotEmpty,
            peersVisible: peersVisible,
            showAgendaButton: settings.scheduleAgendaButtonVisible,
            onSelected: _handleMoreAction,
          ),
        ],
      ),
    );
  }

  /// 宽屏顶部工具条（840 以上替代抬头卡片）。
  ///
  /// 信息与抬头卡一致，只是压成一行：主标题沿用同一套取值（未登录时是
  /// 「本地自定义课表」，有缓存时加「（缓存）」），次要信息取学生姓名，
  /// 没有姓名时退回缓存提示。
  Widget _buildWideToolbar(
    BuildContext context, {
    required bool showLoginHint,
    required bool hasCachedOnlineSchedule,
  }) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final title = viewModel.headerTitle;
    final studentName = viewModel.studentName;
    final showIdentity =
        studentName != null && settings.showStudentNameInSchedule;
    final hidden =
        !settings.showStudentNameInSchedule || viewModel.hideStudentName;
    String? studentLine;
    if (!showIdentity && studentName == null && !viewModel.isSigningIn) {
      if (showLoginHint) {
        studentLine = '未登录，可在应用中添加自定义课程';
      } else if (hasCachedOnlineSchedule) {
        studentLine = viewModel.isSyncing ? '正在尝试从远程获取最新课表…' : '账号未登录，显示缓存内容';
      }
    }
    final weekLocked = viewModel.showWholeSemester || _dayMode;
    return ScheduleTopToolbar(
      title: title,
      titleLeading: viewModel.isSigningIn
          ? ExcludeSemantics(
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accentDeep(context),
                ),
              ),
            )
          : null,
      studentLine: studentLine,
      studentIdentity: showIdentity
          ? _StudentIdentityButton(
              text: hidden ? _maskValue(studentName) : studentName,
              compact: false,
              color: AppColors.textSecondary(context),
              textColor: AppColors.textSecondary(context),
              fontSize: 12,
              hidden: hidden,
              onTap: _toggleStudentNameVisibility,
            )
          : null,
      weekSelector: Opacity(
        opacity: weekLocked ? 0.55 : 1,
        child: IgnorePointer(
          ignoring: weekLocked,
          child: WeekSelector(
            compact: true,
            // 工具条是普通浅色表面，不能沿用 Hero 的白字，否则白底白字。
            foreground: AppColors.textPrimary(context),
            value: viewModel.selectedWeek,
            currentWeek: viewModel.currentWeek,
            onTap: showLoginHint ? null : _openWeekPicker,
            onBackToCurrent: viewModel.jumpToCurrentWeek,
          ),
        ),
      ),
      viewSwitch: ScheduleViewSwitch(
        value: _scheduleViewMode,
        onChanged: _setScheduleView,
      ),
      panelButton: _buildContextPanelToggle(context),
      moreButton: ScheduleMoreMenuButton(
        dayMode: _dayMode,
        wholeSemester: viewModel.showWholeSemester,
        oneScreenMode:
            settings.scheduleRowHeightMode == ScheduleRowHeightMode.even,
        canToggleStudentName: showIdentity,
        hideStudentName: hidden,
        canOverlayPeers: _peers.isNotEmpty,
        peersVisible: settings.visiblePeerIds.isNotEmpty,
        showAgendaButton: settings.scheduleAgendaButtonVisible,
        onSelected: _handleMoreAction,
      ),
    );
  }

  /// 无卡片极简抬头的窄屏布局。
  ///
  /// 周次是主标题，学期放在旁边作为辅助信息；保留学生身份入口，不渲染同步
  /// 状态，也不提供「今天」按钮。自定义背景仍由下方课表卡片承载。
  Widget _buildMinimalCompactHeader(
    BuildContext context, {
    required bool compact,
    required bool showLoginHint,
  }) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final semester = viewModel.semesterName?.trim() ?? '';
    final studentName = viewModel.studentName;
    final showIdentity =
        studentName != null && settings.showStudentNameInSchedule;
    final hidden =
        !settings.showStudentNameInSchedule || viewModel.hideStudentName;
    final weekLocked = viewModel.showWholeSemester || _dayMode;
    final peersVisible = settings.visiblePeerIds.isNotEmpty;
    return Container(
      key: const ValueKey('schedule-minimal-header'),
      constraints: const BoxConstraints(minHeight: 56),
      padding: EdgeInsets.fromLTRB(compact ? 16 : 20, 6, compact ? 8 : 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Opacity(
                opacity: weekLocked ? 0.55 : 1,
                child: IgnorePointer(
                  ignoring: weekLocked,
                  child: WeekSelector(
                    compact: true,
                    prominent: true,
                    foreground: titleColor,
                    value: viewModel.selectedWeek,
                    currentWeek: viewModel.currentWeek,
                    onTap: showLoginHint ? null : _openWeekPicker,
                    onBackToCurrent: viewModel.jumpToCurrentWeek,
                  ),
                ),
              ),
              if (semester.isNotEmpty)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      semester,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
              ScheduleMoreMenuButton(
                compact: true,
                foreground: secondary,
                dayMode: _dayMode,
                wholeSemester: viewModel.showWholeSemester,
                oneScreenMode:
                    settings.scheduleRowHeightMode ==
                    ScheduleRowHeightMode.even,
                canToggleStudentName: showIdentity,
                hideStudentName: hidden,
                canOverlayPeers: _peers.isNotEmpty,
                peersVisible: peersVisible,
                showAgendaButton: settings.scheduleAgendaButtonVisible,
                onSelected: _handleMoreAction,
              ),
            ],
          ),
          if (showIdentity)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: _StudentIdentityButton(
                text: hidden ? _maskValue(studentName) : studentName,
                color: secondary,
                textColor: secondary,
                compact: compact,
                fontSize: compact ? 12 : 13,
                hidden: hidden,
                onTap: _toggleStudentNameVisibility,
              ),
            ),
        ],
      ),
    );
  }

  /// 无卡片极简抬头的宽屏布局。
  ///
  /// 周次留在左侧作为主标题，学期与学生身份退到辅助位置；视图切换和右侧
  /// 面板入口保留，但不再放「今天」。
  Widget _buildMinimalWideHeader(
    BuildContext context, {
    required bool showLoginHint,
  }) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final semester = viewModel.semesterName?.trim() ?? '';
    final studentName = viewModel.studentName;
    final showIdentity =
        studentName != null && settings.showStudentNameInSchedule;
    final hidden =
        !settings.showStudentNameInSchedule || viewModel.hideStudentName;
    final weekLocked = viewModel.showWholeSemester || _dayMode;
    final peersVisible = settings.visiblePeerIds.isNotEmpty;
    return Container(
      key: const ValueKey('schedule-minimal-wide-header'),
      height: LayoutMetrics.topBarHeight,
      padding: const EdgeInsets.only(left: 8, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Opacity(
                  opacity: weekLocked ? 0.55 : 1,
                  child: IgnorePointer(
                    ignoring: weekLocked,
                    child: WeekSelector(
                      compact: true,
                      prominent: true,
                      foreground: titleColor,
                      value: viewModel.selectedWeek,
                      currentWeek: viewModel.currentWeek,
                      onTap: showLoginHint ? null : _openWeekPicker,
                      onBackToCurrent: viewModel.jumpToCurrentWeek,
                    ),
                  ),
                ),
                if (semester.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      semester,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                      ),
                    ),
                  ),
                if (showIdentity) ...[
                  const SizedBox(width: 16),
                  Flexible(
                    child: _StudentIdentityButton(
                      text: hidden ? _maskValue(studentName) : studentName,
                      color: secondary,
                      textColor: secondary,
                      compact: false,
                      fontSize: 12,
                      hidden: hidden,
                      onTap: _toggleStudentNameVisibility,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ScheduleViewSwitch(
            value: _scheduleViewMode,
            onChanged: _setScheduleView,
          ),
          _buildContextPanelToggle(context),
          ScheduleMoreMenuButton(
            dayMode: _dayMode,
            wholeSemester: viewModel.showWholeSemester,
            oneScreenMode:
                settings.scheduleRowHeightMode == ScheduleRowHeightMode.even,
            canToggleStudentName: showIdentity,
            hideStudentName: hidden,
            canOverlayPeers: _peers.isNotEmpty,
            peersVisible: peersVisible,
            showAgendaButton: settings.scheduleAgendaButtonVisible,
            onSelected: _handleMoreAction,
          ),
        ],
      ),
    );
  }

  /// 宽屏右侧上下文面板的开关；仅在 1200 以上提供（更窄的窗口放三栏会压扁课表）。
  Widget _buildContextPanelToggle(BuildContext context) {
    if (WindowWidth.of(MediaQuery.sizeOf(context).width) != WindowWidth.large) {
      return const SizedBox.shrink();
    }
    final visible = _contextPanelVisible;
    return Tooltip(
      message: visible ? '收起上下文面板' : '展开上下文面板',
      child: IconButton(
        onPressed: () => setState(() => _contextPanelVisible = !visible),
        icon: Icon(
          visible
              ? Icons.keyboard_double_arrow_right_rounded
              : Icons.keyboard_double_arrow_left_rounded,
          size: 20,
          color: AppColors.textSecondary(context),
        ),
        style: IconButton.styleFrom(
          fixedSize: const Size(32, 32),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }

  /// 姓名/学号整块区域（眼睛 + 文本）与「更多」菜单共用同一个开关。
  Future<void> _toggleStudentNameVisibility() async {
    final scope = AppScope.of(context);
    if (viewModel.hideStudentName) {
      setState(() => viewModel.hideStudentName = false);
      scope.diagnostics.addAction('显示学号姓名');
      return;
    }
    setState(() => viewModel.hideStudentName = true);
    scope.diagnostics.addAction('隐藏学号姓名');
    final settings = scope.settings;
    if (!settings.showStudentNameInSchedule) return;
    final hidePermanently = await showAppDialog<bool>(
      context: context,
      icon: Icons.visibility_off_outlined,
      title: '以后也不显示姓名学号？',
      content: const Text('本次已打码。以后课表页不再显示姓名与学号，可随时在「设置 → 课表显示」中重新打开。'),
      actions: [
        AppDialogAction(
          label: '仅本次',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '以后不显示',
          variant: AppDialogActionVariant.primary,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (hidePermanently != true) return;
    await settings.setShowStudentNameInSchedule(false);
    if (!mounted) return;
    setState(() => viewModel.hideStudentName = false);
    scope.diagnostics.addAction('永久隐藏学号姓名');
  }

  /// 「更多」菜单的动作分发。
  ///
  /// 抬头卡与宽屏顶部工具条用的是同一个按钮，动作就在这一处接。
  void _handleMoreAction(ScheduleMoreAction action) {
    switch (action) {
      case ScheduleMoreAction.save:
        unawaited(_openExportOptions(ExportDelivery.save));
      case ScheduleMoreAction.share:
        unawaited(_openExportOptions(ExportDelivery.share));
      case ScheduleMoreAction.fullscreen:
        _openFullscreen();
      case ScheduleMoreAction.wholeSemester:
        _toggleWholeSemester();
      case ScheduleMoreAction.oneScreen:
        unawaited(_toggleOneScreenMode());
      case ScheduleMoreAction.dayMode:
        unawaited(_openAgendaCalendar(initialMode: AgendaViewMode.timeline));
      case ScheduleMoreAction.createAgenda:
        unawaited(_createAgendaEntry());
      case ScheduleMoreAction.toggleAgendaButton:
        unawaited(_setAgendaButtonVisible());
      case ScheduleMoreAction.toggleStudentName:
        _toggleStudentNameVisibility();
      case ScheduleMoreAction.overlayPeers:
        unawaited(_pickOverlayPeers());
    }
  }

  /// 「一屏显示全部课程」：在均分（一屏）与自适应（按内容拉长）之间切换。
  ///
  /// 默认就是均分；想放大阅读或看完整备注时切到自适应，课表允许滚动。
  Future<void> _toggleOneScreenMode() async {
    final settings = AppScope.of(context).settings;
    final next = settings.scheduleRowHeightMode == ScheduleRowHeightMode.even
        ? ScheduleRowHeightMode.adaptive
        : ScheduleRowHeightMode.even;
    await settings.setScheduleRowHeightMode(next);
    if (mounted) setState(() {});
  }

  void _alignAgendaDate(AgendaViewModel agenda) {
    final start = viewModel.semesterStartDate;
    if (start == null) return;
    final weekStart = DateTime(
      start.year,
      start.month,
      start.day,
    ).add(Duration(days: (viewModel.selectedWeek - 1) * 7));
    // 看当前周时对齐到今天，看别的周时对齐到那一周的周一。
    final highlighted = viewModel.highlightedDayIndex();
    agenda.selectDate(highlighted == null ? weekStart : DateTime.now());
  }

  Widget _buildDayAgenda(BuildContext context) {
    final agenda = AppScope.of(context).agenda;
    return ListenableBuilder(
      listenable: agenda,
      builder: (context, child) {
        final date = agenda.selectedDate;
        final courses = agendaCoursesOn(
          date: date,
          semesterStartDate: viewModel.semesterStartDate,
          courses: [...viewModel.scheduleCourses, ...viewModel.examCourses()],
          effective: (course, week) =>
              viewModel.effectiveCourse(course, week: week),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildDayNavBar(context, agenda, date),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
                    child: DayAgendaView(
                      date: date,
                      courses: courses,
                      timedEntries: agenda.selectedDayTimedEntries,
                      allDayEntries: agenda.selectedDayAllDayEntries,
                      previousNightEntries:
                          agenda.selectedDayPreviousNightEntries,
                      showCompleted: agenda.showCompleted,
                      highlightEntryId: agenda.highlightEntryId,
                      onEntryTap: (entry) =>
                          _openAgendaEditor(entry, allowDelete: true),
                      onEntryToggle: (entry) => agenda.toggleDone(entry.id),
                      onEntryRescheduled: _rescheduleAgendaEntry,
                      onCourseTap: _showAgendaCourseSheet,
                      onEmptySlotTap: (minute) => _openAgendaEditor(
                        agenda.draftEvent(date: date, startMinute: minute),
                      ),
                      onEmptyRangeSelected: (start, end) => _openAgendaEditor(
                        agenda
                            .draftEvent(date: date, startMinute: start)
                            .copyWith(endMinute: end),
                      ),
                      onEmptyAllDayTap: () => _openAgendaEditor(
                        agenda.draftEvent(date: date).copyWith(allDay: true),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              right: 14,
              // 底栏浮在内容上时，加号要落在胶囊上方，否则会被挡住。
              bottom: floatingNavBarCoverHeight(context) + 14,
              child: FloatingActionButton.small(
                heroTag: 'schedule-day-agenda-fab',
                tooltip: '新建日程或待办',
                onPressed: _createAgendaEntry,
                backgroundColor: AppColors.accentButtonSurface(context),
                foregroundColor: Colors.white,
                child: const Icon(Icons.add_rounded),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDayNavBar(
    BuildContext context,
    AgendaViewModel agenda,
    DateTime date,
  ) {
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
    final isToday = AgendaEntry.isSameDay(date, agenda.today);
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        height: 42,
        child: Row(
          children: [
            IconButton(
              tooltip: '前一天',
              visualDensity: VisualDensity.compact,
              onPressed: () => agenda.shiftDay(-1),
              icon: Icon(
                Icons.chevron_left_rounded,
                size: 22,
                color: secondary,
              ),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pickAgendaDate(agenda),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${date.month} 月 ${date.day} 日',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isToday ? '今天' : '周${labels[date.weekday - 1]}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
                        color: isToday
                            ? AppColors.accentDeep(context)
                            : secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            TextButton(
              onPressed: agenda.goToToday,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accentDeep(context),
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('今天'),
            ),
            IconButton(
              tooltip: '后一天',
              visualDensity: VisualDensity.compact,
              onPressed: () => agenda.shiftDay(1),
              icon: Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: secondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAgendaDate(AgendaViewModel agenda) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: agenda.selectedDate,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
      helpText: '选择日期',
    );
    if (picked == null || !mounted) return;
    agenda.selectDate(picked);
  }

  /// 从课表页新建日程 / 待办：与日程页共用同一个快速创建面板。
  Future<void> _createAgendaEntry() async {
    final agenda = AppScope.of(context).agenda;
    // 新建条目的日期跟随正在看的那一周，避免默认落在今天、保存后却看不见。
    _alignAgendaDate(agenda);
    final entry = await pickAgendaCreationEntry(
      context,
      defaultDate: agenda.selectedDate,
      courseOptions: _agendaCourseOptions(),
    );
    if (entry == null || !mounted) return;
    await _saveAgendaEntry(entry);
  }

  /// 课表单日视图里长按拖动日程后改期；与独立日程页共用同一套仓库规则。
  Future<void> _rescheduleAgendaEntry(
    AgendaEntry entry,
    DateTime date,
    int startMinute,
    int endMinute,
  ) async {
    final agenda = AppScope.of(context).agenda;
    final change = await agenda.rescheduleEntry(
      entry,
      date: date,
      startMinute: startMinute,
      endMinute: endMinute,
    );
    if (change == null || !mounted) return;
    final target = change.after.date ?? date;
    final scope = change.isDetachedInstance ? '本次' : '';
    final what = entry.isTodo ? '待办' : '日程';
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '已移动$scope$what到 ${target.month} 月 ${target.day} 日 '
            '${AgendaEntry.formatMinute(change.after.startMinute ?? 0)}',
          ),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () => unawaited(agenda.undoReschedule(change)),
          ),
        ),
      );
  }

  Future<void> _openAgendaEditor(
    AgendaEntry initial, {
    bool allowDelete = false,
  }) async {
    final agenda = AppScope.of(context).agenda;
    final result = await showAgendaEditor(
      context,
      initial: initial,
      courseOptions: _agendaCourseOptions(),
      allowDelete: allowDelete,
    );
    if (result == null || !mounted) return;
    if (result.deleted) {
      await agenda.remove(initial.id);
      _showAgendaSnack('已删除');
      return;
    }
    final entry = result.entry;
    if (entry == null) return;
    await _saveAgendaEntry(entry);
  }

  Future<void> _setAgendaButtonVisible({bool? visible}) async {
    final settings = AppScope.of(context).settings;
    final next = visible ?? !settings.scheduleAgendaButtonVisible;
    await settings.setScheduleAgendaButtonVisible(next);
    if (!mounted) return;
    if (!next) {
      setState(() => _agendaButtonEditing = false);
    }
    AppToast.show(context, next ? '已显示待办按钮' : '已隐藏待办按钮，可在「更多」中重新显示');
  }

  Future<void> _createAgendaTodoFromTray(DateTime date) async {
    final entry = await pickAgendaCreationEntry(
      context,
      initialKind: AgendaEntryKind.todo,
      defaultDate: date,
      courseOptions: _agendaCourseOptions(),
    );
    if (entry == null || !mounted) return;
    await _saveAgendaEntry(entry);
  }

  void _startAgendaButtonDrag(double right, double bottom) {
    HapticFeedback.mediumImpact();
    setState(() {
      _agendaButtonEditing = true;
      _draggingAgendaButton = true;
      _agendaButtonRight = right;
      _agendaButtonBottom = bottom;
      _agendaButtonDragStartRight = right;
      _agendaButtonDragStartBottom = bottom;
    });
  }

  void _updateAgendaButtonDrag(
    LongPressMoveUpdateDetails details,
    BoxConstraints constraints,
    double minBottom,
  ) {
    final size =
        (_agendaButtonKey.currentContext?.findRenderObject() as RenderBox?)
            ?.size ??
        const Size(150, 44);
    final maxRight = math.max(8.0, constraints.maxWidth - size.width - 8);
    final maxBottom = math.max(8.0, constraints.maxHeight - size.height - 8);
    final safeMinBottom = math.min(minBottom, maxBottom);
    final right =
        ((_agendaButtonDragStartRight ?? _agendaButtonRight ?? 16) -
                details.offsetFromOrigin.dx)
            .clamp(8.0, maxRight)
            .toDouble();
    final bottom =
        ((_agendaButtonDragStartBottom ??
                    _agendaButtonBottom ??
                    safeMinBottom) -
                details.offsetFromOrigin.dy)
            .clamp(safeMinBottom, maxBottom)
            .toDouble();
    setState(() {
      _agendaButtonRight = right;
      _agendaButtonBottom = bottom;
    });
  }

  void _endAgendaButtonDrag() {
    final right = _agendaButtonRight;
    final bottom = _agendaButtonBottom;
    if (right != null && bottom != null) {
      unawaited(
        AppScope.of(
          context,
        ).settings.setScheduleAgendaButtonPosition(right, bottom),
      );
    }
    setState(() => _draggingAgendaButton = false);
  }

  Future<void> _saveAgendaEntry(AgendaEntry entry) async {
    final agenda = AppScope.of(context).agenda;
    try {
      final saved = await agenda.save(entry);
      if (!mounted) return;
      if (saved.movedToOtherDay && saved.date != null) {
        _showMovedSnack(agenda, saved.date!);
        return;
      }
      _showAgendaSnack(entry.isTodo ? '已保存待办' : '已保存日程');
    } on FormatException catch (error) {
      _showAgendaSnack(error.message);
    }
  }

  void _showAgendaCourseSheet(CourseBlockData course) {
    unawaited(
      showAgendaCourseSheet(
        context,
        course: course,
        timeText: agendaCourseTimeText(course),
        onAdd: (kind) => _addAgendaForCourse(course, kind),
      ),
    );
  }

  Future<void> _addAgendaForCourse(
    CourseBlockData course,
    AgendaEntryKind kind,
  ) async {
    final agenda = AppScope.of(context).agenda;
    final entry = await pickAgendaCreationEntry(
      context,
      initialKind: kind,
      defaultDate: agenda.selectedDate,
      courseKey: agendaCourseKeyOf(course),
      courseTitle: course.title,
      courseOptions: _agendaCourseOptions(),
    );
    if (entry == null || !mounted) return;
    await _saveAgendaEntry(entry);
  }

  List<CourseBlockData> _agendaCourseOptions() {
    final all = [...viewModel.scheduleCourses, ...viewModel.examCourses()];
    final seen = <String>{};
    final result = <CourseBlockData>[];
    for (final course in all) {
      if (seen.add(agendaCourseKeyOf(course))) result.add(course);
    }
    result.sort((left, right) => left.title.compareTo(right.title));
    return result;
  }

  /// 条目落在正在看的日期之外时的提示，带「查看」跳转。
  ///
  /// 不直接改选中日期：用户在看今天，顺手记一条下周的事，页面不该自己跳走。
  void _showMovedSnack(AgendaViewModel agenda, DateTime date) {
    if (!mounted) return;
    AppToast.show(
      context,
      '已保存至 ${date.month} 月 ${date.day} 日',
      action: SnackBarAction(
        label: '查看',
        onPressed: () => agenda.selectDate(date),
      ),
    );
  }

  void _showAgendaSnack(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  /// 在顶部横条下方弹出周次选择浮层。
  ///
  /// 浮层按顶部横条的位置和宽度锚定，不参与课表页的布局；打开期间由一个
  /// 独立的弹层路由承载，因此返回键、Esc、点按或滑动外部都能直接收回。
  Future<void> _openWeekPicker() async {
    if (_weekPickerOpen || !mounted) return;
    final anchorContext = _weekPickerAnchorKey.currentContext;
    final renderObject = anchorContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final anchorRect =
        renderObject.localToGlobal(Offset.zero) & renderObject.size;
    _weekPickerOpen = true;
    try {
      await showWeekPicker(
        context: context,
        anchorRect: anchorRect,
        initialWeek: viewModel.selectedWeek,
        currentWeek: viewModel.currentWeek,
        minWeek: ScheduleViewModel.minWeek,
        maxWeek: ScheduleViewModel.maxWeek,
        onSelected: _selectWeekFromPicker,
      );
    } finally {
      _weekPickerOpen = false;
    }
  }

  void _selectWeekFromPicker(int week) {
    final delta = week - viewModel.selectedWeek;
    if (delta == 0) return;
    _changeWeek(delta);
  }

  void _changeWeek(int delta) {
    if (delta == 0) {
      return;
    }
    final nextWeek = (viewModel.selectedWeek + delta)
        .clamp(ScheduleViewModel.minWeek, ScheduleViewModel.maxWeek)
        .toInt();
    if (nextWeek == viewModel.selectedWeek) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      AppToast.showOn(
        messenger,
        viewModel.selectedWeek == ScheduleViewModel.minWeek
            ? '已经是第 1 周'
            : '已经是第 25 周',
        duration: const Duration(milliseconds: 900),
      );
      return;
    }
    viewModel.changeWeek(delta);
    _selectedCourse = null;
    HapticFeedback.selectionClick();
    announceForA11y(context, '第 ${viewModel.selectedWeek} 周');
    AppScope.of(
      context,
    ).diagnostics.addAction('切换周次', detail: '第 ${viewModel.selectedWeek} 周');
  }

  Future<void> _openCustomCourseEditorAtSlot(
    int dayIndex,
    int startSection, {
    int? week,
  }) async {
    // 长按课表时先把页面里可能残留的输入焦点收掉：新页面是新增课程，
    // 不该带着上一处的焦点或键盘进去。
    FocusManager.instance.primaryFocus?.unfocus();
    AppScope.of(context).diagnostics.addAction(
      '长按课表空白处',
      detail: '添加自定义课程（星期${dayIndex + 1}  第${startSection + 1}节起）',
    );
    // 编辑器所在的库是延迟加载的（Web 端独立 chunk）：先把 chunk 拉下来再打开。
    // Android 上没有 chunk 概念，这一步立即完成，行为与原来一致。
    await custom_courses_page.loadLibrary();
    if (!mounted) return;
    await custom_courses_page.openCustomCourseEditor(
      context,
      initialDayIndex: dayIndex,
      initialStartSection: startSection,
      initialWeeks: [week ?? viewModel.selectedWeek],
    );
  }

  /// 宽屏单击课程：右侧面板立即切到该课程，完整详情留给双击或面板按钮。
  void _handleCourseSelected(CourseBlockData course) {
    setState(() {
      _selectedCourse = course;
      _contextPanelVisible = true;
    });
  }

  /// 桌面端单击空白格：按当前周次与节次时间创建一条日程，直接打开编辑器。
  ///
  /// 没有开学日期或正在看整学期时无法确定具体日期，退回原有的「新建自定义课程」
  /// 入口，保证点击空白不会没有反应。
  Future<void> _createAgendaAtSlot(
    int dayIndex,
    int startSection, {
    int? week,
  }) async {
    final startDate = viewModel.semesterStartDate;
    final activeWeek = week ?? viewModel.selectedWeek;
    if (startDate == null ||
        viewModel.showWholeSemester ||
        startSection >= scheduleTimes.length ||
        startSection >= scheduleEndTimes.length) {
      await _openCustomCourseEditorAtSlot(
        dayIndex,
        startSection,
        week: activeWeek,
      );
      return;
    }
    final agenda = AppScope.of(context).agenda;
    final weekStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    ).add(Duration(days: (activeWeek - 1) * 7));
    final date = weekStart.add(Duration(days: dayIndex));
    final startMinute = _minutesFromClock(scheduleTimes[startSection]);
    final endMinute = _minutesFromClock(scheduleEndTimes[startSection]);
    if (startMinute == null || endMinute == null || endMinute <= startMinute) {
      await _openCustomCourseEditorAtSlot(dayIndex, startSection);
      return;
    }
    final draft = agenda
        .draftEvent(date: date, startMinute: startMinute)
        .copyWith(endMinute: endMinute, allDay: false);
    await _openAgendaEditor(draft);
  }

  static int? _minutesFromClock(String value) {
    final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(value);
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) return null;
    return hour * 60 + minute;
  }

  /// 下拉刷新：与个人页「重新同步课表与成绩」按钮走同一条通路
  /// （`LoginViewModel.resync`），即「用户主动发起」级别——不加随机前导延时，
  /// 课表、考试、成绩一起重新拉取一遍。
  ///
  /// 结果无论成败都给一句提示：下拉手势没有别的反馈渠道，而同步失败时界面
  /// 仍会继续展示本地缓存，不说的话看起来跟刷新成功一模一样。
  Future<void> _handleRefresh() async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('下拉刷新课表');
    void show(String message) {
      AppToast.show(context, message, duration: const Duration(seconds: 2));
      announceForA11y(context, message);
    }

    // 已经有一轮同步在跑（冷启动自动同步、上一次下拉）时 resync 会直接返回，
    // 既没有新的成功也没有新的失败，不能当成「已更新」来提示。
    if (dependencies.login.isLoading) {
      show('正在同步中，请稍候');
      return;
    }
    // 本地没有任何可续期的身份（未登录 / 已退出）时无从同步，提示去登录页。
    if (!dependencies.login.canResumeSession) {
      show('请先登录教务系统');
      return;
    }
    await dependencies.login.resync();
    if (!mounted) return;
    final error = dependencies.login.lastError;
    show(error == null ? '课表已同步' : '同步失败：$error');
  }

  Future<void> _openSemesterStartDateSettings() async {
    AppScope.of(context).diagnostics.addAction('打开设置', detail: '设置学期开始日期');
    // 周次推算全靠这个日期，进设置前先把取值规则说清楚（每学期提醒一次）。
    await remindSemesterStartRule(context, semester: viewModel.semesterName);
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: settings_page.loadLibrary,
      path: '/settings',
      builder: () => settings_page.SettingsPage(),
    );
  }

  /// 一页周课表：横向分页里的某一周，或整学期视图（[week] 为 null）。
  Widget _buildWeekGrid({
    required List<CourseBlockData> courses,
    required int? week,
    required CourseBlockData? resolvedSelection,
    required bool isLarge,
    required double bottomObstructed,
    required double extraScrollFactor,
  }) {
    final whole = week == null;
    return ScheduleGrid(
      key: whole ? _semesterGridKey : _gridKeyFor(week),
      days: scheduleDays,
      headerDates: whole ? null : viewModel.headerDatesForWeek(week),
      highlightedDayIndex: whole
          ? null
          : viewModel.highlightedDayIndexForWeek(week),
      times: scheduleTimes,
      endTimes: scheduleEndTimes,
      courses: courses,
      bottomObstruction: bottomObstructed,
      extraScrollFactor: extraScrollFactor,
      currentWeek: week,
      onEmptySlotLongPress: (dayIndex, startSection) =>
          _openCustomCourseEditorAtSlot(dayIndex, startSection, week: week),
      onEmptySlotTap: isLarge && !whole
          ? (dayIndex, startSection) =>
                _createAgendaAtSlot(dayIndex, startSection, week: week)
          : null,
      onCourseTap: isLarge ? _handleCourseSelected : null,
      selectedCourseKey: isLarge && resolvedSelection != null
          ? courseOrderIdentity(resolvedSelection)
          : null,
      peerOverlayCourses: _overlayCoursesForWeek(week),
      backgroundImageBytes: viewModel.scheduleBackgroundBytes,
      backgroundVideoPath: viewModel.scheduleBackgroundVideoPath,
      backgroundImageOpacity: viewModel.scheduleBackgroundOpacity,
      backgroundImageTransform: viewModel.scheduleBackgroundTransform,
      onRefresh: _handleRefresh,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final allCourses = [
          ...viewModel.scheduleCourses,
          ...viewModel.examCourses(),
        ];
        final visibleCourses = viewModel.visibleCourses(allCourses);
        final scheduleBackgroundBytes = viewModel.scheduleBackgroundBytes;
        final signingIn = viewModel.isSigningIn;
        final hasCachedOnlineSchedule =
            !viewModel.isLoggedIn && viewModel.hasLiveData;
        final showLoginHint =
            !viewModel.isLoggedIn && allCourses.isEmpty && !signingIn;
        final showSyncingHint = signingIn && allCourses.isEmpty;
        final showEmptyHint =
            allCourses.isEmpty && !showLoginHint && !showSyncingHint;
        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 420;
            // 抬头卡片换工具条的判据用**窗口宽度**，不是本页可用宽度：本页宽度
            // 已经扣掉了侧边导航栏，840 的窗口在这里只剩 760，会把这一档判丢。
            // 断点口径统一在 window_size.dart，各页不要自己换算。
            final useWideHeader = WindowWidth.of(
              MediaQuery.sizeOf(context).width,
            ).replacesHeaderWithToolbar;
            final useMinimalHeader = AppScope.of(
              context,
            ).settings.scheduleMinimalHeaderEnabled;
            // 桌面宽窗体：留白略放大到 12，面板圆角从移动端的大圆角收到 16，
            // 用细描边替代托起整块的大阴影。课表仍然铺满可用宽度，不设上限。
            final pagePadding = useWideHeader ? 12.0 : (compact ? 4.0 : 6.0);
            final sectionGap = compact ? 10.0 : 12.0;
            final cardRadius = useWideHeader ? 16.0 : (compact ? 22.0 : 28.0);
            final cardColor = AppColors.card(context);
            // 课表铺满整个视口（一屏看到最多内容），被胶囊挡住的那段垫在内容末尾：
            // 滚动区间因此一定覆盖得住遮挡，滑到底时最后一节正好停在胶囊上沿。
            // 多留 8px 是最后一行与胶囊之间的间隙。
            // 底栏不再压内容时（贴底样式 / 关掉穿透），遮挡高度按 0 算：
            // 那时课表的下沿就是底栏的上沿，不需要再垫一截滚动区。
            //
            // 均分模式还要更严格：它要求「刚好一屏、不出滚动条」，所以整段
            // 遮挡和额外滚动都不给，内容高度正好等于视口高度。
            final rowHeightMode = AppScope.of(
              context,
            ).settings.scheduleRowHeightMode;
            final noScrollMode = rowHeightMode == ScheduleRowHeightMode.even;
            final navCover = noScrollMode
                ? 0.0
                : floatingNavBarCoverHeight(context);
            final bottomObstructed = navCover <= 0
                ? 0.0
                : (navCover - pagePadding + 8).clamp(0.0, 200.0);
            // 用户要求「末尾还能再往上滑半屏」：只在课表本来就能滚动时生效。
            final extraScrollFactor =
                !noScrollMode &&
                    AppScope.of(context).settings.scheduleExtraScroll
                ? 0.5
                : 0.0;
            // 三栏工作台只在 1200 以上出现；窄窗口继续单栏 + 原有详情弹层。
            final isLarge =
                WindowWidth.of(MediaQuery.sizeOf(context).width) ==
                WindowWidth.large;
            final agenda = AppScope.of(context).agenda;
            final start = viewModel.semesterStartDate;
            final trayWeekStart = start != null && !viewModel.showWholeSemester
                ? DateTime(
                    start.year,
                    start.month,
                    start.day,
                  ).add(Duration(days: (viewModel.selectedWeek - 1) * 7))
                : DateTime(
                    agenda.today.year,
                    agenda.today.month,
                    agenda.today.day,
                  ).subtract(Duration(days: agenda.today.weekday - 1));
            // 选中的课程可能是旧对象（切换周次/同步后列表已换了一批），按身份键
            // 在当前可见课程里重新解析；解析不到就退回今日概览。
            CourseBlockData? resolvedSelection;
            if (_selectedCourse != null) {
              final key = courseOrderIdentity(_selectedCourse!);
              for (final course in visibleCourses) {
                if (courseOrderIdentity(course) == key) {
                  resolvedSelection = course;
                  break;
                }
              }
            }

            final scheduleBody = Padding(
              padding: EdgeInsets.all(pagePadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 顶部 Hero 比课表网格再内收一点：课表网格需要尽量宽来放
                  // 七列，但顶部信息卡没必要贴着屏幕边。宽屏工具条已自带边距，
                  // 不再叠加。
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: useWideHeader || useMinimalHeader
                          ? 0
                          : (compact ? 4 : 8),
                    ),
                    child: KeyedSubtree(
                      key: _weekPickerAnchorKey,
                      child: useWideHeader
                          ? (useMinimalHeader
                                ? _buildMinimalWideHeader(
                                    context,
                                    showLoginHint: showLoginHint,
                                  )
                                : _buildWideToolbar(
                                    context,
                                    showLoginHint: showLoginHint,
                                    hasCachedOnlineSchedule:
                                        hasCachedOnlineSchedule,
                                  ))
                          : (useMinimalHeader
                                ? _buildMinimalCompactHeader(
                                    context,
                                    compact: compact,
                                    showLoginHint: showLoginHint,
                                  )
                                : _buildCompactHero(
                                    context,
                                    compact: compact,
                                    showLoginHint: showLoginHint,
                                    hasCachedOnlineSchedule:
                                        hasCachedOnlineSchedule,
                                  )),
                    ),
                  ),
                  if (!viewModel.hasSemesterStartDate)
                    Padding(
                      // 与顶部 Hero 同宽：Hero 在窄屏左右再内收 4/8，
                      // 提示条若贴满整行就会比它宽出一截。
                      padding: EdgeInsets.only(
                        top: 12,
                        left: useWideHeader ? 0 : (compact ? 4 : 8),
                        right: useWideHeader ? 0 : (compact ? 4 : 8),
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _openSemesterStartDateSettings,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.accentDeep(context),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const Icon(
                            Icons.event_available_rounded,
                            size: 18,
                          ),
                          label: const Text('设置开学日期'),
                        ),
                      ),
                    ),
                  const CourseWeekChangeCard(),
                  SizedBox(height: sectionGap),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(cardRadius),
                        // 宽屏用细描边定界，阴影只留一点点；窄屏保持原有的
                        // 悬浮卡片观感，避免手机端视觉回归。
                        border: useWideHeader
                            ? Border.all(
                                color: AppColors.divider(
                                  context,
                                ).withValues(alpha: 0.8),
                                width: 0.8,
                              )
                            : null,
                        boxShadow: useWideHeader
                            ? [
                                BoxShadow(
                                  color: AppColors.shadow(context),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : [
                                BoxShadow(
                                  color: AppColors.shadow(context),
                                  blurRadius: 20,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(cardRadius),
                        child: showSyncingHint
                            ? _ScheduleSyncingPlaceholder(
                                backgroundOverlay:
                                    scheduleBackgroundBytes != null,
                              )
                            : showLoginHint
                            ? _SchedulePlaceholder(
                                icon: Icons.lock_outline_rounded,
                                title: '请先登录教务系统',
                                message: '登录成功后显示当前周课表。',
                                backgroundOverlay:
                                    scheduleBackgroundBytes != null,
                                onRefresh: _handleRefresh,
                                actionLabel: '去登录',
                                actionIcon: Icons.login_rounded,
                                onAction: () =>
                                    unawaited(openAccountDestination(context)),
                              )
                            : showEmptyHint
                            ? _SchedulePlaceholder(
                                icon: Icons.calendar_month_outlined,
                                title: '暂无课表数据',
                                message: '当前账号还没有同步到课表内容，请稍后重新同步。',
                                backgroundOverlay:
                                    scheduleBackgroundBytes != null,
                                onRefresh: _handleRefresh,
                                actionLabel: '重新同步',
                                actionIcon: Icons.refresh_rounded,
                                onAction: () => unawaited(_handleRefresh()),
                              )
                            : _dayMode
                            ? GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragEnd: (details) {
                                  final velocity = details.primaryVelocity ?? 0;
                                  if (velocity.abs() < 250) {
                                    return;
                                  }
                                  AppScope.of(
                                    context,
                                  ).agenda.shiftDay(velocity < 0 ? 1 : -1);
                                },
                                child: _buildDayAgenda(context),
                              )
                            : viewModel.showWholeSemester
                            ? _buildWeekGrid(
                                courses: visibleCourses,
                                week: null,
                                resolvedSelection: resolvedSelection,
                                isLarge: isLarge,
                                bottomObstructed: bottomObstructed,
                                extraScrollFactor: extraScrollFactor,
                              )
                            // 周课表翻页与日程的周条 / 日页同一套 PageView：
                            // 手指拖到哪一页就停在哪一页，松手按平台手感回弹
                            // 或吸附，不再用「松手后整块淡入滑移」的假转场。
                            : PageView.builder(
                                key: const ValueKey('schedule-week-pager'),
                                controller: _weekPagerController,
                                allowImplicitScrolling: true,
                                onPageChanged: _onWeekPageChanged,
                                itemCount:
                                    ScheduleViewModel.maxWeek -
                                    ScheduleViewModel.minWeek +
                                    1,
                                itemBuilder: (context, page) {
                                  final week = ScheduleViewModel.minWeek + page;
                                  return _buildWeekGrid(
                                    courses: viewModel.visibleCoursesForWeek(
                                      allCourses,
                                      week,
                                    ),
                                    week: week,
                                    resolvedSelection:
                                        week == viewModel.selectedWeek
                                        ? resolvedSelection
                                        : null,
                                    isLarge: isLarge,
                                    bottomObstructed: bottomObstructed,
                                    extraScrollFactor: extraScrollFactor,
                                  );
                                },
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            );
            if (!isLarge) {
              final settings = AppScope.of(context).settings;
              final showAgendaButton =
                  !_dayMode && settings.scheduleAgendaButtonVisible;
              final approxSize = const Size(160, 44);
              final maxApproxRight = math.max(
                8.0,
                constraints.maxWidth - approxSize.width - 8,
              );
              final maxApproxBottom = math.max(
                8.0,
                constraints.maxHeight - approxSize.height - 8,
              );
              final minBottom = math.min(bottomObstructed + 8, maxApproxBottom);
              final right = _draggingAgendaButton && _agendaButtonRight != null
                  ? _agendaButtonRight!
                  : (settings.scheduleAgendaButtonRight ?? 16)
                        .clamp(8.0, maxApproxRight)
                        .toDouble();
              final bottom =
                  _draggingAgendaButton && _agendaButtonBottom != null
                  ? _agendaButtonBottom!
                  : (settings.scheduleAgendaButtonBottom ??
                            bottomObstructed + 10)
                        .clamp(minBottom, maxApproxBottom)
                        .toDouble();
              final today = AgendaEntry.dayOnly(agenda.today);
              final weekEnd = trayWeekStart.add(const Duration(days: 6));
              final todoDate =
                  !today.isBefore(trayWeekStart) && !today.isAfter(weekEnd)
                  ? today
                  : trayWeekStart;
              return Stack(
                children: [
                  Positioned.fill(child: scheduleBody),
                  if (showAgendaButton && _agendaButtonEditing)
                    Positioned.fill(
                      child: GestureDetector(
                        key: const ValueKey('schedule-agenda-dismiss-edit'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            setState(() => _agendaButtonEditing = false),
                      ),
                    ),
                  if (showAgendaButton)
                    Positioned(
                      right: right,
                      bottom: bottom,
                      child: GestureDetector(
                        key: _agendaButtonKey,
                        behavior: HitTestBehavior.opaque,
                        onLongPressStart: (_) =>
                            _startAgendaButtonDrag(right, bottom),
                        onLongPressMoveUpdate: (details) =>
                            _updateAgendaButtonDrag(
                              details,
                              constraints,
                              minBottom,
                            ),
                        onLongPressEnd: (_) => _endAgendaButtonDrag(),
                        child: ScheduleAgendaButton(
                          weekStart: trayWeekStart,
                          onDelete: _agendaButtonEditing
                              ? () {
                                  setState(() => _agendaButtonEditing = false);
                                  unawaited(
                                    _setAgendaButtonVisible(visible: false),
                                  );
                                }
                              : null,
                          onPressed: () {
                            if (_agendaButtonEditing) {
                              setState(() => _agendaButtonEditing = false);
                            }
                            unawaited(
                              showScheduleAgendaSheet(
                                context,
                                weekStart: trayWeekStart,
                                onOpenEntry: (entry) =>
                                    _openAgendaEditor(entry, allowDelete: true),
                                onToggleEntry: (entry) =>
                                    unawaited(agenda.toggleDone(entry.id)),
                                onAddTodo: () {
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted) {
                                      unawaited(
                                        _createAgendaTodoFromTray(todoDate),
                                      );
                                    }
                                  });
                                },
                                onOpenAgenda: () => unawaited(
                                  _openAgendaCalendar(
                                    initialMode: AgendaViewMode.grouped,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  if (_showAgendaGuide && showAgendaButton)
                    Positioned.fill(
                      child: FeatureGuideOverlay(
                        bottomObstruction: floatingNavBarCoverHeight(context),
                        steps: [
                          FeatureGuideStep(
                            targetKey: _agendaButtonKey,
                            title: '长按拖动待办按钮',
                            description: '按住可移动到其他位置；移出屏幕后在「更多」中恢复。',
                          ),
                        ],
                        onFinished: () => unawaited(_finishAgendaGuide()),
                      ),
                    ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: scheduleBody),
                if (_contextPanelVisible)
                  SizedBox(
                    width: LayoutMetrics.detailPanelWidth,
                    child: DesktopScheduleContextPanel(
                      course: resolvedSelection,
                      week: viewModel.showWholeSemester
                          ? null
                          : viewModel.selectedWeek,
                      onClearCourse: () =>
                          setState(() => _selectedCourse = null),
                      onCourseUpdated: (updated) =>
                          setState(() => _selectedCourse = updated),
                      onOpenDetails: resolvedSelection == null
                          ? null
                          : () {
                              final grid = viewModel.showWholeSemester
                                  ? _semesterGridKey
                                  : _gridKeyFor(viewModel.selectedWeek);
                              grid.currentState?.showCourseDetails(
                                resolvedSelection!,
                              );
                            },
                      onClose: () =>
                          setState(() => _contextPanelVisible = false),
                      peers: _peers,
                      visiblePeerIds: AppScope.of(
                        context,
                      ).settings.visiblePeerIds,
                      onPeersChanged: (ids) => unawaited(_setVisiblePeers(ids)),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  String _maskValue(String value) {
    if (value.isEmpty) {
      return '';
    }
    return List.filled(value.length, '*').join();
  }
}

/// 分享图的导出选项：这两样都由用户在弹窗里勾选，代码不预设立场。
class _ScheduleShareOptions {
  const _ScheduleShareOptions({
    required this.withBackground,
    required this.withIdentity,
  });

  /// 是否把用户的自定义背景（图片 / 视频）画进分享图。
  final bool withBackground;

  /// 是否在图上印姓名学号。
  final bool withIdentity;
}

/// 未登录且登录 / 同步正在跑、本地又没有任何课程时的课表占位。
///
/// 抬头已经写明「同步中…」，这里只放进度指示，不再重复一句说明；
/// 仍用撑满高度的可滚动容器占位，避免同步结束前后布局跳一下。
class _ScheduleSyncingPlaceholder extends StatelessWidget {
  const _ScheduleSyncingPlaceholder({required this.backgroundOverlay});

  final bool backgroundOverlay;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: backgroundOverlay ? AppColors.scheduleOverlay(context) : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Semantics(
                  liveRegion: true,
                  label: '正在同步课表',
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.8,
                      color: AppColors.accentDeep(context),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SchedulePlaceholder extends StatelessWidget {
  const _SchedulePlaceholder({
    required this.icon,
    required this.title,
    required this.message,
    required this.backgroundOverlay,
    required this.onRefresh,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool backgroundOverlay;
  final Future<void> Function() onRefresh;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: backgroundOverlay ? AppColors.scheduleOverlay(context) : null,
      // 占位内容本身不可滚动，这里补一层「只能下拉」的滚动视图：高度撑满卡片
      // 以便内容继续垂直居中，下拉产生的 overscroll 交给 RefreshIndicator。
      child: AppRefreshView(
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: AppEmptyState(
                  icon: icon,
                  title: title,
                  message: message,
                  variant: AppEmptyStateVariant.plain,
                  actions: [
                    if (actionLabel != null && onAction != null)
                      FilledButton.icon(
                        onPressed: onAction,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.accentButtonSurface(
                            context,
                          ),
                          foregroundColor: Colors.white,
                        ),
                        icon: Icon(
                          actionIcon ?? Icons.arrow_forward_rounded,
                          size: 18,
                        ),
                        label: Text(actionLabel!),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 姓名学号整块可点的身份标识：文字在左、眼睛在右。
///
/// 点击区域覆盖眼睛图标与整段姓名学号；眼睛放在文字右侧，姓名文字与上方
/// 学期文字共用同一个左边缘，不会因为图标占位而错开。
class _StudentIdentityButton extends StatelessWidget {
  const _StudentIdentityButton({
    required this.text,
    required this.color,
    required this.textColor,
    required this.compact,
    required this.fontSize,
    required this.hidden,
    required this.onTap,
  });

  final String text;
  final Color color;
  final Color textColor;
  final bool compact;
  final double fontSize;
  final bool hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = hidden ? '显示学号姓名' : '隐藏学号姓名';
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(compact ? 6 : 8),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 0 : 2,
                vertical: 5,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: fontSize,
                        height: 1.2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    hidden
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: color,
                    size: compact ? 14 : 16,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
