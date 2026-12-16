import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/a11y_announce.dart';
import '../app/account_navigation.dart';
import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/route_observer.dart';
import '../app/deferred_navigation.dart';
import '../app/window_size.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_schedule_link.dart';
import '../models/course_block_data.dart';
import '../models/course_overlap_order.dart';
import '../models/peer_overlay_course.dart';
import '../models/pomodoro.dart';
import '../models/schedule_row_height_mode.dart';
import '../models/schedule_snapshot.dart';
import '../services/peer_schedule_service.dart';
import '../services/screenshot_watch.dart';
import '../viewmodels/agenda_view_model.dart';
import '../viewmodels/schedule_view_model.dart';
import '../data/schedule_data.dart';
// 设置页与自定义课程编辑器都只在用户点开时才用得到，改成 deferred 导入：
// Web 端会被切到独立 chunk，首屏少下一块（自定义课程编辑器同时被课表网格引用，
// 见 lib/widgets/schedule_grid.dart）。
import 'custom_courses_page.dart' deferred as custom_courses_page;
import 'settings_page.dart' deferred as settings_page;
import 'schedule_fullscreen_page.dart';
import '../widgets/agenda_course_sheet.dart';
import '../widgets/agenda_editor_sheet.dart';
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
  final PeerScheduleService _peerService = PeerScheduleService();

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

  /// 当前选中的课程（右侧面板显示课程详情）；为空时显示今日概览。
  CourseBlockData? _selectedCourse;

  /// 右侧面板的「完整详情」按钮需要调用网格自己的详情入口。
  final GlobalKey<ScheduleGridState> _gridKey = GlobalKey<ScheduleGridState>();

  /// 专注模式当前锁定的课程；为空表示不在专注模式。
  CourseBlockData? _focusCourse;

  /// 专注模式自己的焦点节点：进入时主动抢焦点，Esc 才能稳定退出。
  final FocusNode _focusModeNode = FocusNode(debugLabel: 'schedule-focus-mode');

  @override
  void initState() {
    super.initState();
    unawaited(ScreenshotWatch.instance.add(_handleScreenshot));
    unawaited(_reloadPeers());
    widget.selectionRequest?.addListener(_consumeSelectionRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumeSelectionRequest();
    });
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
    final route = ModalRoute.of(context);
    if (route != null) appRouteObserver.subscribe(this, route);
  }

  /// 从别的页面（尤其是「课表协作」）返回时重读一次同学课表。
  @override
  void didPopNext() {
    unawaited(_reloadPeers());
  }

  Future<void> _reloadPeers() async {
    final peers = await _peerService.loadAll();
    if (!mounted) return;
    setState(() => _peers = peers);
  }

  /// 叠加层要画哪些课：只取当前勾选的同学、当前周有课的条目。
  List<PeerOverlayCourse> _overlayCourses() {
    final ids = AppScope.of(context).settings.visiblePeerIds;
    if (ids.isEmpty || _peers.isEmpty) return const [];
    final week = viewModel.selectedWeek;
    final whole = viewModel.showWholeSemester;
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
    widget.selectionRequest?.removeListener(_consumeSelectionRequest);
    _focusModeNode.dispose();
    ScreenshotWatch.instance.remove(_handleScreenshot);
    appRouteObserver.unsubscribe(this);
    super.dispose();
  }

  /// 截屏时提醒：只有这一页在最上层、且姓名 / 学号确实露着才提示。
  ///
  /// 用户点头像旁的「眼睛」隐藏之后就不再提示——那时截图里本来也没有能识别
  /// 身份的东西，再提醒只是噪音。
  void _handleScreenshot() {
    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final hasName = viewModel.studentName != null;
    final hidden = viewModel.hideStudentName;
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
            peerOverlayCourses: _overlayCourses(),
            onRefresh: _handleRefresh,
            onEmptySlotLongPress: _openCustomCourseEditorAtSlot,
          ),
        ),
      ),
    );
  }

  /// 分享前先问一句：这次带不带自定义背景、带不带学号姓名。
  ///
  /// 这两样都是「发出去就收不回」的东西，**不替用户做默认决定**。背景与身份
  /// 都没有可选项时不弹窗，直接出图。
  Future<void> _openShareOptions() async {
    if (_sharingSchedule || !mounted) return;
    final hasBackground =
        viewModel.scheduleBackgroundBytes != null ||
        (viewModel.scheduleBackgroundVideoPath?.isNotEmpty ?? false);
    // 顶部已经点了「隐藏姓名」就不提供这一项：那是用户对外的表态，分享图
    // 不该绕过它。
    final identity = viewModel.hideStudentName ? null : viewModel.studentName;
    final hasIdentity = identity != null && identity.trim().isNotEmpty;

    if (!hasBackground && !hasIdentity) {
      await _shareScheduleImage(
        const _ScheduleShareOptions(withBackground: false, withIdentity: false),
      );
      return;
    }

    var withBackground = hasBackground;
    var withIdentity = hasIdentity;
    final options = await showAppDialog<_ScheduleShareOptions>(
      context: context,
      icon: Icons.ios_share_rounded,
      title: '分享课表图片',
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
          label: '生成图片',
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
    await _shareScheduleImage(options);
  }

  /// 把当前课表截成一张图并交给系统分享。
  ///
  /// 和学期报告用的是同一套离屏渲染：把卡片插进 Overlay 再挪到屏幕外，既能被
  /// 完整布局绘制，用户又看不见；直接在页面里抓只能抓到一屏，滚出视口的部分
  /// 会被裁掉。分享图只含「学期 + 周次（+ 姓名学号）+ 课表 + 梨课程水印」，
  /// 不带顶部卡片与底部导航条。
  Future<void> _shareScheduleImage(_ScheduleShareOptions options) async {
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
      final box = context.findRenderObject() as RenderBox?;
      AppScope.of(context).diagnostics.addAction('分享课表图片');
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              data.buffer.asUint8List(),
              name: '梨课程课表.png',
              mimeType: 'image/png',
            ),
          ],
          subject: '${viewModel.semesterName ?? ''} 课表'.trim(),
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      // 分享失败（用户取消、系统没装分享面板）不打断浏览。
    } finally {
      entry.remove();
      _sharingSchedule = false;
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
    if (mode == _scheduleViewMode) return;
    final previous = _scheduleViewMode;
    final agenda = AppScope.of(context).agenda;
    setState(() {
      _dayMode = mode == ScheduleViewMode.day;
      viewModel.showWholeSemester = mode == ScheduleViewMode.semester;
      _selectedCourse = null;
    });
    if (mode == ScheduleViewMode.day) _alignAgendaDate(agenda);
    final action = switch (mode) {
      ScheduleViewMode.week => '切换到周课表',
      ScheduleViewMode.day => '切换到单日视图',
      ScheduleViewMode.semester => '切换为整学期课表',
    };
    AppScope.of(context).diagnostics.addAction(action);
    // 整学期与单周的差别不一定一眼能看出来（整学期视图要滚动才察觉），
    // 提示文案与诊断日志保持同口径；单日视图的变化足够明显，不再加提示。
    if (mode == ScheduleViewMode.semester ||
        previous == ScheduleViewMode.semester) {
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

  /// 周课表与单日视图的切换。
  ///
  /// 单日视图仍是课表页自己的一种看法，不新增导航项。进入时把日程模块的
  /// 选中日期对齐到「正在看的那一周」：看当前周取今天，看别的周取那一周的
  /// 周一，避免切过去先看到一片空白。
  void _toggleDayMode() {
    _setScheduleView(_dayMode ? ScheduleViewMode.week : ScheduleViewMode.day);
  }

  /// 回到今天：单日视图跳日期，周视图跳当前周，整学期不需要这个动作。
  void _jumpToToday() {
    final mode = _scheduleViewMode;
    if (mode == ScheduleViewMode.semester) return;
    final agenda = AppScope.of(context).agenda;
    _selectedCourse = null;
    if (mode == ScheduleViewMode.day) {
      viewModel.jumpToCurrentWeek();
      agenda.goToToday();
      AppScope.of(context).diagnostics.addAction('回到今天', detail: '单日视图');
      HapticFeedback.selectionClick();
      return;
    }
    HapticFeedback.selectionClick();
    viewModel.jumpToCurrentWeek();
    AppScope.of(context).diagnostics.addAction('回到本周');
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
    required bool showBackToCurrentWeek,
    required VoidCallback onBackToCurrentWeek,
  }) {
    final onHero = AppColors.heroOnSurface(context);
    final semesterLabel = viewModel.semesterName ?? '未知学期';
    final title = viewModel.isLoggedIn
        ? semesterLabel
        : hasCachedOnlineSchedule
        ? '$semesterLabel（缓存）'
        : '本地自定义课表';
    final studentName = viewModel.studentName;
    final String? subtitle = studentName != null
        ? (viewModel.hideStudentName ? _maskValue(studentName) : studentName)
        : showLoginHint
        ? '未登录'
        : hasCachedOnlineSchedule
        ? (viewModel.isSyncing ? '正在同步…' : '显示缓存')
        : null;
    final weekLocked = viewModel.showWholeSemester || _dayMode;
    final peersVisible = AppScope.of(
      context,
    ).settings.visiblePeerIds.isNotEmpty;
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
                Text(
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
                if (subtitle != null) ...[
                  const SizedBox(height: 1),
                  Row(
                    children: [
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
                      if (studentName != null)
                        _StudentNameVisibilityButton(
                          compact: compact,
                          color: onHero,
                          hidden: viewModel.hideStudentName,
                          onTap: _toggleStudentNameVisibility,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (showBackToCurrentWeek) ...[
            const SizedBox(width: 4),
            _BackToCurrentWeekChip(compact: true, onTap: onBackToCurrentWeek),
          ],
          const SizedBox(width: 4),
          Opacity(
            opacity: weekLocked ? 0.55 : 1,
            child: IgnorePointer(
              ignoring: weekLocked,
              child: WeekSelector(
                compact: true,
                value: viewModel.selectedWeek,
                minWeek: ScheduleViewModel.minWeek,
                maxWeek: ScheduleViewModel.maxWeek,
                onChanged: showLoginHint
                    ? null
                    : (week) => _changeWeek(week - viewModel.selectedWeek),
              ),
            ),
          ),
          const SizedBox(width: 2),
          ScheduleMoreMenuButton(
            compact: true,
            foreground: onHero,
            dayMode: _dayMode,
            wholeSemester: viewModel.showWholeSemester,
            canToggleStudentName: studentName != null,
            hideStudentName: viewModel.hideStudentName,
            canOverlayPeers: _peers.isNotEmpty,
            peersVisible: peersVisible,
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
    final semesterLabel = viewModel.semesterName ?? '未知学期';
    final title = viewModel.isLoggedIn
        ? semesterLabel
        : hasCachedOnlineSchedule
        ? '$semesterLabel（缓存）'
        : '本地自定义课表';
    final studentName = viewModel.studentName;
    final String? studentLine = studentName != null
        ? (viewModel.hideStudentName ? _maskValue(studentName) : studentName)
        : showLoginHint
        ? '未登录，可在应用中添加自定义课程'
        : hasCachedOnlineSchedule
        ? (viewModel.isSyncing ? '正在尝试从远程获取最新课表…' : '账号未登录，显示缓存内容')
        : null;
    final weekLocked = viewModel.showWholeSemester || _dayMode;
    return ScheduleTopToolbar(
      title: title,
      studentLine: studentLine,
      studentSuffix: viewModel.studentName == null
          ? null
          : _StudentNameVisibilityButton(
              compact: false,
              color: AppColors.textSecondary(context),
              hidden: viewModel.hideStudentName,
              onTap: _toggleStudentNameVisibility,
            ),
      weekSelector: Opacity(
        opacity: weekLocked ? 0.55 : 1,
        child: IgnorePointer(
          ignoring: weekLocked,
          child: WeekSelector(
            compact: true,
            // 工具条是普通浅色表面，不能沿用 Hero 的白字，否则白底白字。
            foreground: AppColors.textPrimary(context),
            value: viewModel.selectedWeek,
            minWeek: ScheduleViewModel.minWeek,
            maxWeek: ScheduleViewModel.maxWeek,
            onChanged: showLoginHint
                ? null
                : (week) => _changeWeek(week - viewModel.selectedWeek),
          ),
        ),
      ),
      todayButton: viewModel.showWholeSemester
          ? const SizedBox.shrink()
          : Tooltip(
              message: _dayMode ? '回到今天' : '回到本周',
              child: TextButton(
                onPressed: _jumpToToday,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accentDeep(context),
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('今天'),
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
        canToggleStudentName: viewModel.studentName != null,
        hideStudentName: viewModel.hideStudentName,
        canOverlayPeers: _peers.isNotEmpty,
        peersVisible: AppScope.of(context).settings.visiblePeerIds.isNotEmpty,
        onSelected: _handleMoreAction,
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

  /// 姓名旁的「小眼睛」与「更多」菜单共用同一个开关。
  void _toggleStudentNameVisibility() {
    setState(() => viewModel.hideStudentName = !viewModel.hideStudentName);
    AppScope.of(
      context,
    ).diagnostics.addAction(viewModel.hideStudentName ? '隐藏学号姓名' : '显示学号姓名');
  }

  /// 「更多」菜单的动作分发。
  ///
  /// 抬头卡与宽屏顶部工具条用的是同一个按钮，动作就在这一处接。
  void _handleMoreAction(ScheduleMoreAction action) {
    switch (action) {
      case ScheduleMoreAction.share:
        unawaited(_openShareOptions());
      case ScheduleMoreAction.fullscreen:
        _openFullscreen();
      case ScheduleMoreAction.wholeSemester:
        _toggleWholeSemester();
      case ScheduleMoreAction.dayMode:
        _toggleDayMode();
      case ScheduleMoreAction.createAgenda:
        unawaited(_createAgendaEntry());
      case ScheduleMoreAction.toggleStudentName:
        _toggleStudentNameVisibility();
      case ScheduleMoreAction.overlayPeers:
        unawaited(_pickOverlayPeers());
    }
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
                      onCourseTap: _showAgendaCourseSheet,
                      onEmptySlotTap: (minute) => _openAgendaEditor(
                        agenda.draftEvent(startMinute: minute),
                      ),
                      onEmptyAllDayTap: () => _openAgendaEditor(
                        agenda.draftEvent().copyWith(allDay: true),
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

  /// 直接从课表页新建一条日程（在编辑器里可以切成待办）。
  Future<void> _createAgendaEntry() async {
    final agenda = AppScope.of(context).agenda;
    // 新建条目的日期跟随正在看的那一周，避免默认落在今天、保存后却看不见。
    _alignAgendaDate(agenda);
    await _openAgendaEditor(agenda.draftEvent());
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
    final key = agendaCourseKeyOf(course);
    final draft = kind == AgendaEntryKind.event
        ? agenda.draftEvent(courseKey: key, courseTitle: course.title)
        : agenda.draftTodo(
            date: agenda.selectedDate,
            courseKey: key,
            courseTitle: course.title,
          );
    await _openAgendaEditor(draft);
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
    int startSection,
  ) async {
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
      initialWeeks: [viewModel.selectedWeek],
    );
  }

  /// 宽屏单击课程：右侧面板立即切到该课程，完整详情留给双击或面板按钮。
  void _handleCourseSelected(CourseBlockData course) {
    setState(() {
      _selectedCourse = course;
      _contextPanelVisible = true;
    });
  }

  /// 从课程详情进入专注模式：只保留课程标题与番茄钟倒计时，弱化整张周网格。
  ///
  /// 若番茄钟正在休息阶段，先重置回专注阶段再开始；如果已经在专注中则沿用
  /// 当前进度，避免从一门课切到另一门课时把计时清零。
  void _startFocusMode(CourseBlockData course) {
    final pomodoro = AppScope.of(context).pomodoro;
    if (pomodoro.phase != PomodoroPhase.focus) {
      pomodoro.reset();
    }
    if (pomodoro.status != PomodoroStatus.running) {
      pomodoro.start();
    }
    setState(() {
      _focusCourse = course;
      _selectedCourse = course;
      _contextPanelVisible = true;
    });
    // 进入专注模式后右侧面板的按钮被移除，焦点会回落到根节点；主动把焦点
    // 交给专注页，Esc 与后续键盘事件才会走这里的 CallbackShortcuts。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusCourse != null) _focusModeNode.requestFocus();
    });
  }

  void _exitFocusMode() {
    if (!mounted) return;
    setState(() => _focusCourse = null);
  }

  /// 专注模式：一张大标题 + 番茄钟。退出后回到原来的三栏工作台，计时不丢。
  Widget _buildFocusMode(BuildContext context, CourseBlockData course) {
    final pomodoro = AppScope.of(context).pomodoro;
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _exitFocusMode,
      },
      child: Focus(
        focusNode: _focusModeNode,
        autofocus: true,
        child: ListenableBuilder(
          listenable: pomodoro,
          builder: (context, _) {
            final running = pomodoro.status == PomodoroStatus.running;
            final idle = pomodoro.status == PomodoroStatus.idle;
            final detail = course.teacher.isNotEmpty
                ? course.teacher
                : course.location;
            final meta = [
              if (detail.isNotEmpty) detail,
              if (course.location.isNotEmpty && course.location != detail)
                course.location,
            ].join('  ·  ');
            return Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.accentTint(context).withValues(alpha: 0.55),
                    Theme.of(context).scaffoldBackgroundColor,
                  ],
                ),
              ),
              child: Stack(
                children: [
                  Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 28,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.card(context),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: AppColors.divider(
                                    context,
                                  ).withValues(alpha: 0.6),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.center_focus_strong_outlined,
                                    size: 14,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '专注模式',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 26),
                            Text(
                              course.title,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.textPrimary(context),
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              ),
                            ),
                            if (meta.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                meta,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: secondary,
                                  fontSize: 13,
                                  height: 1.5,
                                ),
                              ),
                            ],
                            const SizedBox(height: 36),
                            Text(
                              pomodoro.clockText,
                              style: TextStyle(
                                color: AppColors.textPrimary(context),
                                fontSize: 72,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                                height: 1,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              switch (pomodoro.status) {
                                PomodoroStatus.idle =>
                                  '准备开始${pomodoro.phase.label}',
                                PomodoroStatus.running =>
                                  '${pomodoro.phase.label}中',
                                PomodoroStatus.paused =>
                                  '${pomodoro.phase.label}已暂停',
                              },
                              style: TextStyle(
                                color: secondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 22),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: pomodoro.progress,
                                minHeight: 5,
                                borderRadius: BorderRadius.circular(99),
                                backgroundColor: AppColors.textSecondary(
                                  context,
                                ).withValues(alpha: 0.22),
                                color: accent,
                              ),
                            ),
                            const SizedBox(height: 26),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                FilledButton.icon(
                                  onPressed: running
                                      ? pomodoro.pause
                                      : pomodoro.start,
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        AppColors.accentButtonSurface(context),
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(132, 42),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                    ),
                                  ),
                                  icon: Icon(
                                    running
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    running ? '暂停' : (idle ? '开始专注' : '继续'),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _exitFocusMode,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: accent,
                                    minimumSize: const Size(112, 42),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.grid_view_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('返回课表'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            Text(
                              '按 Esc 或点「返回课表」退出专注；计时会在右侧面板的番茄钟里继续。',
                              textAlign: TextAlign.center,
                              style: AppType.caption.copyWith(
                                color: secondary,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    right: 16,
                    child: TextButton.icon(
                      onPressed: _exitFocusMode,
                      style: TextButton.styleFrom(foregroundColor: secondary),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('退出专注'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// 桌面端单击空白格：按当前周次与节次时间创建一条日程，直接打开编辑器。
  ///
  /// 没有开学日期或正在看整学期时无法确定具体日期，退回原有的「新建自定义课程」
  /// 入口，保证点击空白不会没有反应。
  Future<void> _createAgendaAtSlot(int dayIndex, int startSection) async {
    final startDate = viewModel.semesterStartDate;
    if (startDate == null ||
        viewModel.showWholeSemester ||
        startSection >= scheduleTimes.length ||
        startSection >= scheduleEndTimes.length) {
      await _openCustomCourseEditorAtSlot(dayIndex, startSection);
      return;
    }
    final agenda = AppScope.of(context).agenda;
    final weekStart = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
    ).add(Duration(days: (viewModel.selectedWeek - 1) * 7));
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
        final scheduleBackgroundVideoPath =
            viewModel.scheduleBackgroundVideoPath;
        final scheduleBackgroundOpacity = viewModel.scheduleBackgroundOpacity;
        final scheduleBackgroundTransform =
            viewModel.scheduleBackgroundTransform;
        final hasCachedOnlineSchedule =
            !viewModel.isLoggedIn && viewModel.hasLiveData;
        final showLoginHint = !viewModel.isLoggedIn && allCourses.isEmpty;
        final showEmptyHint = allCourses.isEmpty && !showLoginHint;
        final headerDates = viewModel.showWholeSemester
            ? null
            : viewModel.headerDates();
        final highlightedDayIndex = viewModel.showWholeSemester
            ? null
            : viewModel.highlightedDayIndex();
        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 420;
            final currentWeek = viewModel.currentWeek;
            final showBackToCurrentWeek =
                currentWeek != null &&
                !viewModel.showWholeSemester &&
                !_dayMode &&
                currentWeek != viewModel.selectedWeek;
            // 抬头卡片换工具条的判据用**窗口宽度**，不是本页可用宽度：本页宽度
            // 已经扣掉了侧边导航栏，840 的窗口在这里只剩 760，会把这一档判丢。
            // 断点口径统一在 window_size.dart，各页不要自己换算。
            final useWideHeader = WindowWidth.of(
              MediaQuery.sizeOf(context).width,
            ).replacesHeaderWithToolbar;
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

            if (_focusCourse != null) {
              return _buildFocusMode(context, _focusCourse!);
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
                      horizontal: useWideHeader ? 0 : (compact ? 4 : 8),
                    ),
                    child: useWideHeader
                        ? _buildWideToolbar(
                            context,
                            showLoginHint: showLoginHint,
                            hasCachedOnlineSchedule: hasCachedOnlineSchedule,
                          )
                        : _buildCompactHero(
                            context,
                            compact: compact,
                            showLoginHint: showLoginHint,
                            hasCachedOnlineSchedule: hasCachedOnlineSchedule,
                            showBackToCurrentWeek: showBackToCurrentWeek,
                            onBackToCurrentWeek: () {
                              HapticFeedback.selectionClick();
                              viewModel.jumpToCurrentWeek();
                              AppScope.of(context).diagnostics.addAction(
                                '回到本周',
                                detail: '第 ${viewModel.currentWeek} 周',
                              );
                            },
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
                        child: showLoginHint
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
                            : GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragEnd: (details) {
                                  if (viewModel.showWholeSemester) {
                                    return;
                                  }
                                  final velocity = details.primaryVelocity ?? 0;
                                  if (velocity.abs() < 250) {
                                    return;
                                  }
                                  _changeWeek(velocity < 0 ? 1 : -1);
                                },
                                child: ScheduleGrid(
                                  key: _gridKey,
                                  days: scheduleDays,
                                  headerDates: headerDates,
                                  highlightedDayIndex: highlightedDayIndex,
                                  times: scheduleTimes,
                                  endTimes: scheduleEndTimes,
                                  courses: visibleCourses,
                                  // 让出「被胶囊盖住」的那一段，往上滑就能看见。
                                  bottomObstruction: bottomObstructed,
                                  extraScrollFactor: extraScrollFactor,
                                  // 整学期视图没有单一周次，此时备注按“全部周次”处理。
                                  currentWeek: viewModel.showWholeSemester
                                      ? null
                                      : viewModel.selectedWeek,
                                  onEmptySlotLongPress:
                                      _openCustomCourseEditorAtSlot,
                                  onEmptySlotTap:
                                      isLarge && !viewModel.showWholeSemester
                                      ? _createAgendaAtSlot
                                      : null,
                                  onCourseTap: isLarge
                                      ? _handleCourseSelected
                                      : null,
                                  selectedCourseKey:
                                      isLarge && resolvedSelection != null
                                      ? courseOrderIdentity(resolvedSelection)
                                      : null,
                                  peerOverlayCourses: _overlayCourses(),
                                  backgroundImageBytes: scheduleBackgroundBytes,
                                  backgroundVideoPath:
                                      scheduleBackgroundVideoPath,
                                  backgroundImageOpacity:
                                      scheduleBackgroundOpacity,
                                  backgroundImageTransform:
                                      scheduleBackgroundTransform,
                                  onRefresh: _handleRefresh,
                                  transitionKey: viewModel.selectedWeek,
                                  transitionDirection:
                                      viewModel.weekTransitionDirection,
                                ),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            );
            if (!isLarge) return scheduleBody;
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
                          : () => _gridKey.currentState?.showCourseDetails(
                              resolvedSelection!,
                            ),
                      onStartFocus: resolvedSelection == null
                          ? null
                          : () => _startFocusMode(resolvedSelection!),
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

/// 非本周时出现在 Hero 上的「回到本周」胶囊。
///
/// 双击底部「课表」是快捷方式，但不能是唯一入口：用户翻到第 20 周后，
/// 界面上必须有一个看得见、点得到的回到本周按钮。视觉高度保持 28，
/// 外层用 40 的命中区保证手指点得中。
class _BackToCurrentWeekChip extends StatelessWidget {
  const _BackToCurrentWeekChip({required this.compact, required this.onTap});

  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.heroOnSurface(context);
    return Semantics(
      button: true,
      label: '回到当前周',
      child: Tooltip(
        message: '回到当前周',
        child: Material(
          color: Colors.black.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 28,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.today_rounded, size: 14, color: fg),
                    const SizedBox(width: 4),
                    Text(
                      '本周',
                      style: TextStyle(
                        color: fg,
                        fontSize: compact ? 11 : 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
      child: RefreshIndicator(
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

/// 姓名旁的小眼睛：只占一行文字的高度，不把顶部信息条重新撑高。
class _StudentNameVisibilityButton extends StatelessWidget {
  const _StudentNameVisibilityButton({
    required this.compact,
    required this.color,
    required this.hidden,
    required this.onTap,
  });

  final bool compact;
  final Color color;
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
        child: InkResponse(
          onTap: onTap,
          radius: compact ? 14 : 16,
          containedInkWell: false,
          highlightShape: BoxShape.circle,
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: Icon(
              hidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              color: color,
              size: compact ? 14 : 16,
            ),
          ),
        ),
      ),
    );
  }
}
