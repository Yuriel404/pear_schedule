import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'app_refresh_view.dart';

import 'app_sheet.dart';
import 'package:flutter/services.dart';

import '../app/app_scope.dart';
import '../viewmodels/agenda_view_model.dart';
import '../viewmodels/schedule_view_model.dart';
// 自定义课程编辑器只在用户编辑课程时才需要，改成 deferred 导入让 Web 端把它切出
// 主 chunk（课表网格本身在首屏）。调用前先 loadLibrary，见 _editCourse。
import '../views/custom_courses_page.dart' deferred as custom_courses_page;
import '../views/agenda_page.dart' deferred as agenda_page;
import '../app/app_colors.dart';
import '../app/course_color_shading.dart';
import '../app/motion_spec.dart';
import '../app/window_size.dart';
import '../data/course_abbreviations.dart';
import '../data/course_color_sets.dart';
import '../models/background_image_transform.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_schedule_link.dart';
import '../models/agenda_view_mode.dart';
import '../models/course_block_data.dart';
import '../models/course_color_override.dart';
import '../models/course_color_preference.dart';
import '../models/course_overlap_order.dart';
import '../models/peer_overlay_course.dart';
import '../models/schedule_row_height_mode.dart';
import 'agenda_editor_sheet.dart';
import 'agenda_quick_add_sheet.dart';
import 'app_confirm_dialog.dart';
import 'course_code_link.dart';
import 'course_detail_side_panel.dart';
import 'course_text_display.dart';
import 'detail_row.dart';
import 'app_color_picker.dart';
import 'schedule_row_height.dart';
import 'schedule_time_axis.dart';
import 'schedule_wide_layout.dart';
import 'text_fit.dart';
import 'transformed_background_image.dart';

/// 课程卡与详情弹层共用的 Hero 标识。
///
/// 同一门课在同一周可能被拆成多段，所以位置也要进 tag：只有「同一张卡」
/// 才应该从课表生长到详情，不能让另一段同标题课程误接动画。
String scheduleCourseHeroTag(CourseBlockData course) =>
    'schedule-course-${course.dayIndex}-${course.startSection}-'
    '${course.endSection}-${course.title}';

/// 课程卡右键菜单的入口。
enum _CourseCardAction { details, edit, delete }

class ScheduleGrid extends StatefulWidget {
  const ScheduleGrid({
    super.key,
    required this.days,
    this.headerDates,
    this.highlightedDayIndex,
    required this.times,
    required this.endTimes,
    required this.courses,
    this.currentWeek,
    this.backgroundImageBytes,
    this.backgroundVideoPath,
    this.backgroundImageOpacity = 0.32,
    this.backgroundImageTransform = BackgroundImageTransform.identity,
    this.transitionKey = 0,
    this.transitionDirection = 1,
    this.onEmptySlotLongPress,
    this.onEmptySlotTap,
    this.onCourseTap,
    this.selectedCourseKey,
    this.peerOverlayCourses = const [],
    this.bottomObstruction = 0,
    this.extraScrollFactor = 0,
    required this.onRefresh,
  });

  final List<String> days;
  final List<String>? headerDates;
  final int? highlightedDayIndex;
  final List<String> times;
  final List<String> endTimes;
  final List<CourseBlockData> courses;

  /// 当前显示的周次；为空表示整学期视图（此时用全部周次共用的备注）。
  final int? currentWeek;
  final Uint8List? backgroundImageBytes;
  final String? backgroundVideoPath;
  final double backgroundImageOpacity;
  final BackgroundImageTransform backgroundImageTransform;
  final int transitionKey;
  final int transitionDirection;
  final FutureOr<void> Function(int dayIndex, int startSection)?
  onEmptySlotLongPress;

  /// 桌面端单击空白格：在对应时段直接新建日程/待办。
  final FutureOr<void> Function(int dayIndex, int startSection)? onEmptySlotTap;

  /// 桌面端单击课程：由调用方把课程放进右侧上下文面板，而不是立刻打开详情。
  /// 为空时保持手机端原有行为——单击直接展示详情。
  final ValueChanged<CourseBlockData>? onCourseTap;

  /// 当前在右侧面板选中的课程身份键（见 courseOrderIdentity）。
  final String? selectedCourseKey;

  /// 叠加显示的「同学的课」。画在自己的课程下面，所以重叠处仍以我的课为准。
  final List<PeerOverlayCourse> peerOverlayCourses;

  /// 底部被挡住的高度：悬浮胶囊、三键导航的系统栏、全屏时的手势条。
  ///
  /// 课表照旧**铺满整个视口**（默认一屏看到最多内容），但内容末尾会额外垫上这段
  /// 高度：滚动区间因此永远覆盖得住遮挡，**滑到底时最后一节正好停在胶囊上沿**。
  /// 三键导航把这层抬高 40 多像素之后，「网课」那类高行也不至于被永久压住。
  ///
  /// 传 0（默认）时行为与以前完全一致：内容高度 = 视口高度、滚动范围为 0。
  final double bottomObstruction;

  /// 额外可滚动空间（视口高度的倍数，0 = 关）。
  ///
  /// 打开后内容末尾再垫上半屏，滑到底时最后一节能停在屏幕中部，而不是贴着
  /// 屏幕下沿。只在课表本身已经可以滚动时有意义（均分模式传 0）。
  final double extraScrollFactor;

  /// 下拉刷新回调：课表区域的下拉手势最终交给它处理。
  ///
  /// 内容高度 = 行高撑满的课表 + [bottomObstruction]（垫在末尾的那一段）。
  /// 垫底之后多出一段可滚动区间，但起点仍在顶部：滚动视图换成
  /// [AlwaysScrollableScrollPhysics] 时下拉先走 overscroll，正好由
  /// RefreshIndicator 接管。
  final Future<void> Function() onRefresh;

  @override
  State<ScheduleGrid> createState() => ScheduleGridState();
}

class ScheduleGridState extends State<ScheduleGrid> {
  late final ScheduleViewModel viewModel = AppScope.of(context).schedule;
  late final ScrollController _verticalController;
  DateTime _now = DateTime.now();
  Timer? _nowTicker;

  /// 设置对象（行高模式/倍率在设置页改，改完要立刻重建课表）。
  Listenable? _settings;

  /// 详情面板里当前展开调色区的那门课（按身份键，同一时刻只展开一张卡）。
  ///
  /// 以前调色盘是「再开一层底部弹层」，遮罩叠两层、卡片被盖住、退出要退两级。
  /// 现在改成在卡片内部就地展开，展开状态在这里按课程身份保存，切换课程时
  /// 自然收回去。
  String? _expandedColorIdentity;

  /// 桌面端单击选中 / 双击打开详情所用的最近一次点击。
  String? _lastTappedCourseKey;
  DateTime? _lastTapAt;

  /// 桌面端鼠标悬停的空闲格；不为空时在格子里浮出一个加号。
  ({int day, int section})? _hoverSlot;

  /// 供外部（右侧上下文面板的「完整详情」按钮）调用，打开与单击课程相同的详情。
  void showCourseDetails(CourseBlockData course) => _showCourseDetails(course);

  /// 课程卡单击：桌面端先选中进右侧面板，短时间内的第二次点击再打开完整详情；
  /// 手机端没有注入 [ScheduleGrid.onCourseTap] 时保持单击直接打开详情。
  void _handleCourseTap(CourseBlockData course) {
    final select = widget.onCourseTap;
    if (select == null) {
      _showCourseDetails(course);
      return;
    }
    final key = courseOrderIdentity(course);
    final now = DateTime.now();
    final lastAt = _lastTapAt;
    final isDouble =
        lastAt != null &&
        _lastTappedCourseKey == key &&
        now.difference(lastAt) < const Duration(milliseconds: 350);
    if (isDouble) {
      _lastTappedCourseKey = null;
      _lastTapAt = null;
      _showCourseDetails(course);
      return;
    }
    _lastTappedCourseKey = key;
    _lastTapAt = now;
    select(course);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 不监听的话，用户在设置页改完行高要退出课表页重进才看得到效果——
    // 那样根本没法"边拖滑杆边看"。
    final settings = AppScope.maybeOf(context)?.settings;
    if (!identical(settings, _settings)) {
      _settings?.removeListener(_onSettingsChanged);
      _settings = settings;
      settings?.addListener(_onSettingsChanged);
    }
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _verticalController = ScrollController();
    // 时间指示线每 30 秒刷新一次位置；开销极低，不做分钟级对齐。
    _nowTicker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _settings?.removeListener(_onSettingsChanged);
    _nowTicker?.cancel();
    _verticalController.dispose();
    super.dispose();
  }

  /// 计算当前时间在课表纵向上的位置（像素，含表头偏移）。
  ///
  /// 以每节「有真实时间」的起止点为锚点做线性插值；「网课」这类无时间的行
  /// 没有锚点，自然在其前后两节之间插值过去。当前时间早于第一节开始时压到
  /// 第一节顶部；晚于最后一节结束时返回 null（不画线）。
  double? _nowIndicatorTop({
    required List<String> times,
    required List<String> endTimes,
    required List<double> sectionUnits,
    required List<double> gapUnits,
    required double rowHeight,
    required double headerHeight,
    required DateTime now,
  }) {
    final axis = ScheduleTimeAxis.build(
      times: times,
      endTimes: endTimes,
      sectionUnits: sectionUnits,
      gapUnits: gapUnits,
      rowHeight: rowHeight,
      headerHeight: headerHeight,
    );
    if (!axis.isUsable) return null;

    final nowMinute = now.hour * 60 + now.minute;
    if (nowMinute <= axis.firstMinute) return axis.firstOffset;
    if (nowMinute >= axis.lastMinute) return null;
    return axis.yForMinute(nowMinute);
  }

  /// 今天列一侧的紫色描边。
  ///
  /// `follow` 模式（[followHeight] 非 null）下描边只在顶部到当前时刻之间显示，
  /// 并用垂直渐隐蒙版（dstIn）让它向进度线方向渐显——底部正好落在进度线上。
  Widget _buildTodayColumnEdge({
    required double? followHeight,
    required Color edgeColor,
    required bool gradientToRight,
  }) {
    final horizontal = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: gradientToRight
          ? [edgeColor, edgeColor.withValues(alpha: 0.18)]
          : [edgeColor.withValues(alpha: 0.18), edgeColor],
    );
    final box = DecoratedBox(decoration: BoxDecoration(gradient: horizontal));
    return IgnorePointer(
      child: followHeight == null
          ? box
          : ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.white],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: box,
            ),
    );
  }

  /// 课程卡的右键菜单。
  ///
  /// 只放三个入口：详情、编辑、删除（自定义课程才有）。自定义颜色不放进来：
  /// 那块面板展开在详情卡内部、还要滚动到可见位置，脱离详情面板单独叫出来
  /// 没有落点。
  Future<void> _showCourseContextMenu(
    CourseBlockData course,
    Offset globalPosition,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final isCustom = course.source == CourseDataSource.custom;
    final isExam = course.source == CourseDataSource.exam;
    final selected = await showMenu<_CourseCardAction>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(
          value: _CourseCardAction.details,
          child: Text('课程详情'),
        ),
        // 考试安排来自教务，没有可编辑的载体，不留一个点了没反应的入口。
        if (!isExam)
          const PopupMenuItem(
            value: _CourseCardAction.edit,
            child: Text('编辑课程'),
          ),
        if (isCustom)
          const PopupMenuItem(
            value: _CourseCardAction.delete,
            child: Text('删除课程'),
          ),
      ],
    );
    if (!mounted) return;
    switch (selected) {
      case null:
        return;
      case _CourseCardAction.details:
        _showCourseDetails(course);
      case _CourseCardAction.edit:
        final updated = await _editCourse(course);
        if (!mounted || updated == null) return;
        // 编辑器自己落盘，课表靠 viewModel 的通知重建；这里再刷一次是兜住
        // 「编辑器只把结果返回给调用方、不写存档」的情况。
        setState(() {});
      case _CourseCardAction.delete:
        await _deleteCustomCourse(course);
    }
  }

  void _showCourseDetails(CourseBlockData course) {
    final settings = AppScope.of(context).settings;
    // 每次打开详情都是新的上下文，别让上一次展开的调色区自己跳出来。
    _expandedColorIdentity = null;
    // 面板内容在键盘弹出时需要自己往上顶：调色区里的颜色代码输入框在列表底部，
    // 只靠 ListView 滚动的话，键盘一起来它就被盖住了。
    final scrollController = ScrollController();
    // 宽窗口改右侧滑出：底部弹层在平板横屏与桌面上会被拉成整屏宽，把课表整个
    // 盖住，用户读详情时看不到这门课在星期几的哪几节。判据见
    // course_detail_side_panel.dart。
    final presentation = courseDetailPresentationFor(
      WindowWidth.of(MediaQuery.sizeOf(context).width),
    );
    final isSidePanel = presentation == CourseDetailPresentation.sidePanel;

    Widget buildContent(BuildContext sheetContext) {
      // 默认顺序来自 _relatedCourses（时长 → 起始节 → 课程名），再套上用户
      // 拖过的顺序。存档按「组合指纹」记录，同一个重叠组合排过一次就一直
      // 生效，换周次/换学期（组合不同）互不影响。
      final related = _relatedCourses(course);
      final groupKey = courseOverlapGroupKey(related);
      var courses = applyCourseOverlapOrder(
        related,
        settings.courseOverlapOrders[groupKey],
      );
      return StatefulBuilder(
        builder: (context, setSheetState) {
          // 键盘高度：面板整体上移这么多，内容就不会被输入法压住。
          final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
          // 可用高度要扣掉键盘，否则「最多 88%」再加上键盘就会顶出屏幕。
          final available = MediaQuery.sizeOf(context).height - keyboardInset;
          // 底部弹层按内容自适应，最多占屏 88%，内容不多时不留大片空白；
          // 右侧面板贴满可用高度，否则内容少时会缩成一条，看着像没打开。
          final maxSheetHeight = isSidePanel ? available : available * 0.88;
          return Padding(
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: maxSheetHeight,
                minHeight: isSidePanel ? available : 0,
              ),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  // 右侧面板贴满高度，圆角只在左边，右边与窗口边缘齐平。
                  // 桌面改 16 圆角，并补一条细描边与朝左的浅阴影，明确它是
                  // 从窗口右侧滑出的抽屉，又不是一张挡住整页的弹窗。
                  borderRadius: isSidePanel
                      ? const BorderRadius.horizontal(left: Radius.circular(16))
                      : const BorderRadius.vertical(top: Radius.circular(32)),
                  border: isSidePanel
                      ? Border(
                          left: BorderSide(
                            color: AppColors.divider(
                              context,
                            ).withValues(alpha: 0.8),
                            width: 0.8,
                          ),
                        )
                      : null,
                  boxShadow: isSidePanel
                      ? [
                          BoxShadow(
                            color: AppColors.shadow(context),
                            blurRadius: 28,
                            offset: const Offset(-8, 0),
                          ),
                        ]
                      : null,
                ),
                child: SafeArea(
                  top: false,
                  child: ListView(
                    controller: scrollController,
                    shrinkWrap: true,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      isSidePanel ? 8 : 12,
                      isSidePanel ? 12 : 20,
                      20,
                    ),
                    children: [
                      // 拖拽条只在底部弹层上有意义：右侧面板没有下拉手势，
                      // 换成右上角的关闭按钮。
                      if (!isSidePanel) ...[
                        Center(
                          child: Container(
                            width: 44,
                            height: 5,
                            decoration: BoxDecoration(
                              color: AppColors.divider(context),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ] else
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: '关闭',
                            onPressed: () => Navigator.of(context).pop(),
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.close_rounded,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ),
                      if (courses.length == 1) ...[
                        Text(
                          '课程详情',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: AppColors.textPrimary(context),
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 10),
                      ] else ...[
                        // 多门重叠课程时才提示可拖动：这个交互没有别的入口，
                        // 不告诉用户就只能靠长按碰运气。
                        Row(
                          children: [
                            Icon(
                              Icons.drag_indicator_rounded,
                              size: 16,
                              color: AppColors.textSecondary(context),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '长按卡片可调整上下顺序',
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                      _buildRelatedCourseList(
                        courses: courses,
                        refresh: setSheetState,
                        scrollController: scrollController,
                        onReorder: (oldIndex, newIndex) {
                          // 回调接的是 onReorderItem：newIndex 已经是"取出旧项
                          // 之后"的最终插入位置，直接用，不用手动 ±1。
                          final reordered = [...courses];
                          reordered.insert(
                            newIndex,
                            reordered.removeAt(oldIndex),
                          );
                          setSheetState(() => courses = reordered);
                          // 拖完立刻落盘：不依赖关闭面板的时机，中途去编辑某门课
                          // 也不会把刚排好的顺序弄丢。
                          settings.saveCourseOverlapOrder(
                            groupKey,
                            courseOverlapOrderOf(reordered),
                          );
                        },
                        onCourseUpdated: (target, updatedCourse) {
                          setSheetState(() {
                            courses = [
                              for (final current in courses)
                                _sameCourseIdentity(current, target)
                                    ? viewModel.effectiveCourse(
                                        updatedCourse,
                                        week: widget.currentWeek,
                                      )
                                    : current,
                            ];
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      _CourseAgendaSection(course: course),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    final route = isSidePanel
        ? showCourseDetailSidePanel(context, builder: buildContent)
        : showAppSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: false,
            backgroundColor: Colors.transparent,
            builder: buildContent,
          );
    route.whenComplete(scrollController.dispose);
  }

  /// 详情面板里的重叠课程列表：多门课时可以长按拖动改变上下顺序。
  ///
  /// 滚动由面板外层那个 ListView 负责，这里只负责排列；拖动过程不需要自动
  /// 滚动——时间重叠的课程通常只有两三门，一屏放得下。
  Widget _buildRelatedCourseList({
    required List<CourseBlockData> courses,
    required StateSetter refresh,
    required ScrollController scrollController,
    required void Function(int oldIndex, int newIndex) onReorder,
    required void Function(CourseBlockData target, CourseBlockData updated)
    onCourseUpdated,
  }) {
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: courses.length,
      // 用 onReorderItem 而不是已废弃的 onReorder：前者的 newIndex 会自动为
      // "被移走的旧项"做偏移（就是最终插入位置），调用方不用再手动减一。
      onReorderItem: onReorder,
      // 拖动中的卡片"提起来"：默认代理会套一层方角阴影，与卡片本身的圆角
      // 对不上，这里换成圆角阴影 + 轻微放大。
      proxyDecorator: (child, index, animation) => AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final progress = Curves.easeInOut.transform(animation.value);
          return Transform.scale(
            scale: 1 + 0.02 * progress,
            child: Material(
              color: Colors.transparent,
              elevation: 8 * progress,
              shadowColor: AppColors.shadow(context),
              borderRadius: BorderRadius.circular(22),
              child: child,
            ),
          );
        },
        child: child,
      ),
      itemBuilder: (context, index) {
        final item = courses[index];
        // 长按才进入拖动：单击保留给卡片里的编辑 / 还原按钮，不会被拖动抢走。
        return ReorderableDelayedDragStartListener(
          // 同一门课可能有多段周次，课程标识相同；列表键要带上周次才唯一。
          key: ValueKey(
            '${courseOrderIdentity(item)}|${item.activeWeeks.join(",")}',
          ),
          index: index,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: index == courses.length - 1 ? 0 : 10,
            ),
            child: _buildCourseDetailCard(
              context,
              item: item,
              refresh: refresh,
              scrollController: scrollController,
              onCourseUpdated: (updatedCourse) =>
                  onCourseUpdated(item, updatedCourse),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCourseDetailCard(
    BuildContext context, {
    required CourseBlockData item,
    required StateSetter refresh,
    required ScrollController scrollController,
    required ValueChanged<CourseBlockData> onCourseUpdated,
  }) {
    final isExamItem = item.source == CourseDataSource.exam;
    // 详情页展示的是「有效形态」（已套用本地调整），这里取对照信息。
    final appliedAdjustment = viewModel.appliedAdjustment(item);
    final originalCourse = viewModel.originalCourseOf(item);
    final settings = AppScope.of(context).settings;
    final colorIdentity = courseColorIdentity(item);
    // 卡片上显示「此刻真正生效」的颜色：这一次 > 这一周 > 这门课。
    final customColorValue = resolveCourseColorOverrideValue(
      settings.courseColorOverrides,
      colorIdentity,
      week: widget.currentWeek,
      dayIndex: item.dayIndex,
      startSection: item.startSection,
    );
    // 详情页不删「江阴」，只按需在地址后补注教学楼。
    final locationText = _detailLocation(
      item.location,
      annotateBuilding: AppScope.of(context).settings.showBuildingHintInDetail,
    );
    return Hero(
      tag: scheduleCourseHeroTag(item),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // 这块自己监听设置：改色后只刷新这一个小方块，不必让整个
                // 详情面板（含重叠课程列表）跟着重建一遍。
                ListenableBuilder(
                  listenable: settings,
                  builder: (context, child) => Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: AppColors.courseCardColor(
                        context,
                        item.color,
                        colorSet: settings.activeCourseColorSet,
                        customColorValue: resolveCourseColorOverrideValue(
                          settings.courseColorOverrides,
                          colorIdentity,
                          week: widget.currentWeek,
                          dayIndex: item.dayIndex,
                          startSection: item.startSection,
                        ),
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.textPrimary(context),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (item.sourceLabel.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      item.sourceLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accentDeep(context),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (item.courseCode.isNotEmpty)
              DetailRow(
                label: '课程编号',
                valueWidget: CourseCodeLink(
                  courseCode: item.courseCode,
                  courseName: item.title,
                  showLabel: false,
                ),
              ),
            if (item.credit.isNotEmpty)
              DetailRow(label: '学分', value: item.credit),
            DetailRow(label: isExamItem ? '考试地点' : '上课地点', value: locationText),
            DetailRow(label: isExamItem ? '安排类型' : '上课老师', value: item.teacher),
            if (item.hasNoteForWeek(widget.currentWeek))
              DetailRow(
                label: widget.currentWeek == null
                    ? '备注'
                    : '第 ${widget.currentWeek} 周备注',
                value: item.noteForWeek(widget.currentWeek),
              ),
            if (appliedAdjustment != null)
              DetailRow(
                label: '本地调整',
                value: appliedAdjustment.describe(original: originalCourse),
              ),
            if (viewModel.courseOverrideOf(item) != null)
              const DetailRow(label: '本地编辑', value: '已整体修改课程信息（「还原」可恢复教务原值）'),
            DetailRow(
              label: isExamItem ? '考试时间' : '上课时间',
              // 考试：直接给教务原文，与「考试安排」页、提醒弹窗里的那串字完全
              // 一致。按节次反算出来的 14:00-15:35 只是画格子用的近似（13:30
              // 的考试只能落在第 6 节上），拿它当考试时间显示就会和备注对不上。
              value: isExamItem && item.examTimeText.isNotEmpty
                  ? item.examTimeText
                  // 带钟点锚点的自定义课程按真实起止显示：它可能落在节次中间，
                  // 写成「第 3-5 节」会与卡片上画的位置对不上。
                  : item.hasClockAnchor
                  ? '${widget.days[item.dayIndex]}  '
                        '${formatClockRange(item.clockStartMinute!, item.clockEndMinute!)}'
                  : '${widget.days[item.dayIndex]}  ${_formatSectionRange(item)}\n'
                        '${_formatClockRange(item)}',
            ),
            DetailRow(
              label: isExamItem ? '考试周次' : '上课周次',
              value: _formatWeeks(item.activeWeeks),
            ),
            // 教务网格里没有这个时段，是从课程明细列表补出来的：周次无从得知，
            // 现在按「每周都有」显示。这里明确告诉用户以教务为准。
            if (item.weeksUnconfirmed)
              const DetailRow(
                label: '周次待确认',
                value: '教务课表里没有该时段，周次无法确定，已按每周显示；请以教务系统为准。',
              ),
            // 打印导出只按大节给格子：拿不到精确小节时整块按大节起点显示，
            // 起止时间会偏早（08:50 的课显示成 08:00）。不能让用户误以为
            // 这就是教务给的时间。
            if (item.sectionRangeUnconfirmed)
              const DetailRow(
                label: '节次待确认',
                value:
                    '教务只给出了大节，具体小节范围查不到，已按大节起点显示；'
                    '上课时间请以教务系统为准。',
              ),
            if (!isExamItem) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  if (viewModel.adjustmentsFor(item).isNotEmpty ||
                      viewModel.courseOverrideOf(item) != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: AppColors.textSecondary(context),
                      ),
                      onPressed: () => _resetCourse(item, onCourseUpdated),
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text('还原'),
                    ),
                  if (item.source == CourseDataSource.custom)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: AppColors.accentDeep(context),
                      ),
                      onPressed: () => _deleteCustomCourse(item),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('删除'),
                    ),
                  const Spacer(),
                  IconButton(
                    tooltip: _expandedColorIdentity == colorIdentity
                        ? '收起颜色设置'
                        : (customColorValue == null ? '自定义课程颜色' : '修改课程颜色'),
                    onPressed: () {
                      refresh(() {
                        _expandedColorIdentity =
                            _expandedColorIdentity == colorIdentity
                            ? null
                            : colorIdentity;
                      });
                    },
                    constraints: const BoxConstraints.tightFor(
                      width: 36,
                      height: 36,
                    ),
                    padding: const EdgeInsets.all(6),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.palette_outlined,
                      size: 19,
                      color: customColorValue == null
                          ? AppColors.textSecondary(context)
                          : AppColors.accentDeep(context),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () async {
                      final updatedCourse = await _editCourse(item);
                      if (!mounted || updatedCourse == null) {
                        return;
                      }
                      onCourseUpdated(updatedCourse);
                    },
                    icon: Icon(
                      Icons.edit_rounded,
                      color: AppColors.accentDeep(context),
                    ),
                    label: const Text('编辑'),
                  ),
                ],
              ),
              // 调色区就展开在按钮行下方，不再开第二层弹层：不叠遮罩、不盖住
              // 卡片，改完抬头就能看到标题旁那块颜色已经变了。
              AnimatedSize(
                duration: MotionSpec.durationOf(context, MotionSpec.state),
                curve: MotionSpec.decelerate,
                alignment: Alignment.topCenter,
                child: _expandedColorIdentity == colorIdentity
                    ? _CourseColorPanel(
                        course: item,
                        currentWeek: widget.currentWeek,
                        scrollController: scrollController,
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 编辑课程：统一走自定义课程编辑器。
  ///
  /// 自定义课程直接改写本体；教务课程按**周次段**保存修改记录：同一门课在同一
  /// 大节可能被教务拆成多段（前后半学期、单周调课），只按课程标识存一份会把
  /// 修改套到别的段上，那些段原本的周次就再没有课。按周备注与本地调整原样保留。
  Future<CourseBlockData?> _editCourse(CourseBlockData course) async {
    // 教务课程的基准 = 教务原值套用已有修改记录，不含本地调整：编辑保存不该把
    // 临时的调课/调教室固化进课程本身。
    final baseCourse = course.source == CourseDataSource.custom
        ? course
        : (viewModel.editableBaseOf(course) ?? course);
    // 编辑器所在的库是延迟加载的（Web 端独立 chunk），先把 chunk 拉下来再打开。
    await custom_courses_page.loadLibrary();
    if (!mounted) return null;
    final updated = await custom_courses_page.openCustomCourseEditor(
      context,
      initialCourse: baseCourse,
    );
    if (updated == null) {
      return null;
    }
    // 编辑器返回的是「自定义课程」形态；教务课程要还原来源标记，否则详情面板会
    // 显示成自定义课程、多出删除按钮，再次编辑也会走错分支。
    return viewModel.effectiveCourse(
      updated.copyWith(source: course.source),
      week: widget.currentWeek,
    );
  }

  /// 从课表详情里删除自定义课程（与自定义课程页共用同一条数据通路）。
  Future<void> _deleteCustomCourse(CourseBlockData course) async {
    // 跨异步使用前先捕获，避免 async gap 后持有 BuildContext。
    final dependencies = AppScope.of(context);
    final navigator = Navigator.of(context);
    final confirmed = await showAppConfirmDialog(
      context,
      title: '删除课程',
      message: '确定删除“${course.title}”吗？删除后不可恢复。',
      confirmLabel: '删除',
    );
    if (!confirmed) {
      return;
    }
    await dependencies.customCourses.deleteCustomCourse(course.id);
    if (mounted) {
      // 该课程已不存在，关闭课程详情面板。
      navigator.pop();
    }
  }

  /// 清空该课程的全部本地调整，恢复为教务原值（备注不受影响）。
  Future<void> _resetCourse(
    CourseBlockData course,
    ValueChanged<CourseBlockData> onCourseUpdated,
  ) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '重置本地调整',
      message:
          '将清除「${course.title}」的全部本地修改（整体编辑、时间、地点），'
          '恢复为教务系统原值。备注会保留。',
      confirmLabel: '重置',
    );
    if (!confirmed || !mounted) return;
    AppScope.of(context).diagnostics.addAction('重置本地调整', detail: course.title);
    await viewModel.clearAdjustments(course);
    await viewModel.removeCourseOverride(course);
    if (!mounted) return;
    onCourseUpdated(viewModel.originalCourseOf(course) ?? course);
  }

  List<CourseBlockData> _relatedCourses(CourseBlockData target) {
    final items = widget.courses
        .where((course) => course.overlapsWith(target))
        .toList();
    items.sort((left, right) {
      final durationCompare = left.sectionCount.compareTo(right.sectionCount);
      if (durationCompare != 0) {
        return durationCompare;
      }
      final startCompare = left.startSection.compareTo(right.startSection);
      if (startCompare != 0) {
        return startCompare;
      }
      return left.title.compareTo(right.title);
    });
    return items;
  }

  String _formatSectionRange(CourseBlockData course) {
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    return '第 $start-$end 节';
  }

  String _formatCardSectionRange(CourseBlockData course) {
    // 带钟点锚定的块（考试）不属于某一节：卡片上反而要写真实起止时刻，
    // 写「6-7节」既和它的实际位置不符，也会让人以为那是课程。
    if (course.hasClockAnchor) {
      return formatClockRange(course.clockStartMinute!, course.clockEndMinute!);
    }
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    return '$start-$end节';
  }

  String _formatClockRange(CourseBlockData course) {
    final startIndex = course.startSection
        .clamp(0, widget.times.length - 1)
        .toInt();
    final endIndex = (course.startSection + course.sectionCount - 1)
        .clamp(0, widget.endTimes.length - 1)
        .toInt();
    return '${widget.times[startIndex]} - ${widget.endTimes[endIndex]}';
  }

  /// 卡片底部信息行（教室 / 节次）。
  ///
  /// 刻意不用 `FittedBox` 缩字号：长教室名被压到 7、8px 就没法读了。
  /// 现在的规则是三级让步：
  /// 1. 字号永远与「1-2节」一致，不因为内容长而变小；
  /// 2. 卡片有富余高度时折行显示（最多 [maxLines] 行，由调用方按可用高度算）；
  /// 3. 折行后仍放不下就用省略号截断。
  Widget _buildMetaLine({
    required String text,
    required double fontSize,
    required Color color,
    FontWeight fontWeight = FontWeight.w500,
    int maxLines = 1,
  }) {
    return Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        color: color,
        fontWeight: fontWeight,
        height: 1.25,
      ),
    );
  }

  /// 为每个课程计算重叠层号：与它重叠且在它之前的课程数量。
  ///
  /// 互相重叠的课程一定拿到不同层号，逐层错开后下层卡片不会被完全盖住。
  List<int> _overlapLayers() {
    final layers = List<int>.filled(widget.courses.length, 0);
    for (var index = 0; index < widget.courses.length; index++) {
      final course = widget.courses[index];
      var layer = 0;
      for (var previous = 0; previous < index; previous++) {
        if (widget.courses[previous].overlapsWith(course)) {
          layer++;
        }
      }
      layers[index] = layer;
    }
    return layers;
  }

  bool _hasOverlappingCourse(CourseBlockData target) {
    return widget.courses.any(
      (course) =>
          !_sameCourseIdentity(course, target) && course.overlapsWith(target),
    );
  }

  /// 卡片标题：放得下就排成一行（`高数（Ⅰ）-B`），放不下就把分组名整体挪到
  /// 下一行，从标题的可用行数里借一行给它。
  ///
  /// 原来是硬截断（clip），裁断点落在分组名中间，于是「橄榄球」只剩「橄」。
  /// 字符层插 WORD JOINER 禁止断行的办法实测无效（中文可以在任意两字间断，
  /// Skia 不认 U+2060），只能在布局上给分组名单独一行。总行数不变，所以
  /// 卡片高度与自适应行高的计算结果也都不变。
  ///
  /// 只剩一行时挪不了，改在同一行里取舍：**分组名完整、课程名让位**——分组名
  /// 是「哪个班」的唯一线索，裁掉就认不出来了；课程名省几个字仍然认得出。
  /// 具体排布在 [ScheduleCardTitle] 里，那边可以用组件测试直接验证不被裁。
  Widget _buildTitleText({
    required String displayTitle,
    required String groupName,
    required int maxLines,
    required int neededLines,
    required TextStyle style,
  }) {
    return ScheduleCardTitle(
      title: displayTitle,
      groupName: groupName,
      maxLines: maxLines,
      neededLines: neededLines,
      style: style,
    );
  }

  /// 当前展示这一周里带真实钟点的条目（考试等）占用的时间区间。
  ///
  /// 空档留白只对它们让步：别的周有考试不该把这一周压矮。
  List<({int start, int end})> _anchoredSpans() {
    return [
      for (final course in widget.courses)
        if (course.hasClockAnchor)
          (start: course.clockStartMinute!, end: course.clockEndMinute!),
    ];
  }

  /// 长空档（午休 / 晚休）的留白节高，与 [widget.times] 等长。
  ///
  /// 没安排时按设置决定留一条细条还是完全不留；有安排时按半格数长高。
  List<double> _gapUnits() {
    final units = List<double>.filled(widget.times.length, 0);
    final settings = AppScope.of(context).settings;
    final bands = breakBandsBetweenSections(widget.times, widget.endTimes);
    final bandUnits = breakBandUnits(
      bands,
      display: settings.scheduleBreakBandDisplay,
      emptyUnits: settings.scheduleBreakBandHeight,
      anchoredSpans: _anchoredSpans(),
    );
    for (var index = 0; index < bands.length; index++) {
      units[bands[index].afterSection] = bandUnits[index];
    }
    return units;
  }

  /// 这门课落在哪个长空档格子里；不在格子里返回 null。
  ScheduleBreakBandLayout? _bandLayoutOf(
    CourseBlockData course,
    List<ScheduleBreakBandLayout> layouts,
  ) {
    if (!course.hasClockAnchor) {
      return null;
    }
    final start = course.clockStartMinute!;
    final end = course.clockEndMinute!;
    for (final layout in layouts) {
      if (layout.isEmpty) continue;
      if (layout.band.intersects(start, end)) {
        return layout;
      }
    }
    return null;
  }

  /// 空档格子里那张卡片的高度。
  ///
  /// 结束时刻还在格子里时占满分到的半格；结束时刻在格子之外（13:30-15:30 的
  /// 考试）底边照真实时间轴走——起始位置收进午休，时长不撒谎。
  double _bandCardHeight(
    ScheduleBreakBandLayout layout,
    ScheduleBandSlot slot,
    CourseBlockData course, {
    required ScheduleTimeAxis axis,
    required double rowHeight,
    double? bottomLimit,
  }) {
    var height = slot.height;
    if (course.clockEndMinute! > layout.band.endMinute && axis.isUsable) {
      height = math.max(
        axis.yForMinute(course.clockEndMinute!) - slot.top,
        rowHeight * 0.8,
      );
    }
    if (bottomLimit != null) {
      height = math.min(
        height,
        math.max(bottomLimit - slot.top, rowHeight * 0.8),
      );
    }
    return height;
  }

  /// 一门课占多少个「节高单位」（连堂按实际跨度累加，"网课"行算 1.8）。
  ///
  /// 带真实钟点的条目（考试）按时间轴量：它的位置已经不由节次决定，用节次
  /// 跨度算出来的高度会和实际画出来的卡片对不上，自适应行高就会算错。
  double _unitsOf(
    List<double> sectionUnits,
    CourseBlockData course, {
    ScheduleTimeAxis? axis,
    double rowHeight = 0,
  }) {
    if (axis != null && axis.isUsable && course.hasClockAnchor) {
      // 落在午休 / 晚休格子里的条目，高度由格子而不是时间轴决定（起始位置
      // 被吸附到上半 / 下半格），这里必须跟 `courseHeight` 用同一口径。
      if (rowHeight > 0) {
        final layouts = buildBreakBandLayouts(
          times: widget.times,
          endTimes: widget.endTimes,
          sectionUnits: sectionUnits,
          gapUnits: _gapUnits(),
          anchoredSpans: _anchoredSpans(),
          rowHeight: rowHeight,
          headerHeight: 0,
        );
        final layout = _bandLayoutOf(course, layouts);
        if (layout != null) {
          final assignment = layout.assign(
            course.clockStartMinute!,
            course.clockEndMinute!,
          );
          final slot = layout.slot(assignment.row, span: assignment.span);
          return _bandCardHeight(
                layout,
                slot,
                course,
                axis: axis,
                rowHeight: rowHeight,
              ) /
              rowHeight;
        }
      }
      return axis.unitsBetween(
        course.clockStartMinute!,
        course.clockEndMinute!,
        rowHeight,
      );
    }
    var units = 0.0;
    final end = (course.startSection + course.sectionCount).clamp(
      0,
      sectionUnits.length,
    );
    for (var index = course.startSection; index < end; index++) {
      if (index < 0) continue;
      units += sectionUnits[index];
    }
    return units;
  }

  /// 自适应行高的输入：每张卡片「完整显示」需要多少高度。
  ///
  /// 文本取的是**显示层最终文案**（去掉「江阴」、全角括号转半角）——按原始
  /// 数据去量会与卡片上真正画出来的字不一致，行数算多算少都会让自适应失效。
  List<ScheduleCardFitRequest> _fitRequests(
    List<double> sectionUnits, {
    required bool compactMode,
    required double baseRowHeight,
  }) {
    // 自适应行高还没算出来，先用基准行高建时间轴：这里只要「占多少节」这个
    // 比值，而比值与行高无关（跨度与行高等比缩放），换行高不影响结论。
    final axis = ScheduleTimeAxis.build(
      times: widget.times,
      endTimes: widget.endTimes,
      sectionUnits: sectionUnits,
      gapUnits: _gapUnits(),
      rowHeight: baseRowHeight,
      headerHeight: 0,
    );
    final settings = AppScope.of(context).settings;
    final halfWidth = settings.halfWidthBracketsInSchedule;
    final hideJiangyin = settings.hideJiangyinInSchedule;
    final useAbbreviations = settings.useCourseAbbreviations;
    return [
      for (final course in widget.courses)
        if (_unitsOf(
              sectionUnits,
              course,
              axis: axis,
              rowHeight: baseRowHeight,
            ) >
            0)
          ScheduleCardFitRequest(
            title: scheduleCardText(
              courseDisplayName(
                course.title,
                useAbbreviations: useAbbreviations,
              ),
              halfWidthBrackets: halfWidth,
            ),
            location: scheduleCardText(
              _scheduleCardLocation(
                course.location,
                hideJiangyin: hideJiangyin,
              ),
              halfWidthBrackets: halfWidth,
            ),
            units: _unitsOf(
              sectionUnits,
              course,
              axis: axis,
              rowHeight: baseRowHeight,
            ),
            hasOverlap: _hasOverlappingCourse(course),
            // 备注行只在非紧凑模式下显示（与卡片渲染的判断保持一致）。
            hasNote: !compactMode && course.hasNoteForWeek(widget.currentWeek),
            // 节次行允许换行，行高计算要按它的实际文本量行数。
            sectionLabel: _formatCardSectionRange(course),
          ),
    ];
  }

  bool _sameCourseIdentity(CourseBlockData left, CourseBlockData right) {
    if (left.id.isNotEmpty && right.id.isNotEmpty) {
      return left.id == right.id;
    }
    return left.source == right.source &&
        left.title == right.title &&
        left.location == right.location &&
        left.teacher == right.teacher &&
        left.dayIndex == right.dayIndex &&
        left.startSection == right.startSection &&
        left.sectionCount == right.sectionCount &&
        listEquals(left.activeWeeks, right.activeWeeks);
  }

  bool _hasCourseAtSlot(int dayIndex, int sectionIndex) {
    return widget.courses.any(
      (course) =>
          course.dayIndex == dayIndex &&
          course.startSection <= sectionIndex &&
          sectionIndex < course.endSection,
    );
  }

  int? _sectionIndexForOffset(
    double dy, {
    required double headerHeight,
    required List<double> sectionUnits,
    required List<double> gapUnits,
    required double rowHeight,
  }) {
    if (dy < headerHeight) {
      return null;
    }
    final relativeY = dy - headerHeight;
    var accumulatedHeight = 0.0;
    for (var index = 0; index < sectionUnits.length; index++) {
      accumulatedHeight += sectionUnits[index] * rowHeight;
      if (relativeY < accumulatedHeight) {
        return index;
      }
      final gap = (index < gapUnits.length ? gapUnits[index] : 0) * rowHeight;
      if (gap <= 0) {
        continue;
      }
      accumulatedHeight += gap;
      if (relativeY < accumulatedHeight) {
        // 长按落在午休那段留白里：算作下一节的开头，否则会在下午的空档上
        // 建出一节上午的课。
        return index + 1 < sectionUnits.length ? index + 1 : index;
      }
    }
    return null;
  }

  void _handleEmptySlotAtPosition(
    Offset localPosition, {
    required FutureOr<void> Function(int dayIndex, int startSection)? callback,
    required double timeColumnWidth,
    required double dayColumnWidth,
    required double headerHeight,
    required List<double> sectionUnits,
    required List<double> gapUnits,
    required double rowHeight,
  }) {
    if (callback == null) {
      return;
    }
    if (localPosition.dx < timeColumnWidth || localPosition.dy < headerHeight) {
      return;
    }
    final dayIndex = ((localPosition.dx - timeColumnWidth) / dayColumnWidth)
        .floor();
    if (dayIndex < 0 || dayIndex >= widget.days.length) {
      return;
    }
    final sectionIndex = _sectionIndexForOffset(
      localPosition.dy,
      headerHeight: headerHeight,
      sectionUnits: sectionUnits,
      gapUnits: gapUnits,
      rowHeight: rowHeight,
    );
    if (sectionIndex == null || _hasCourseAtSlot(dayIndex, sectionIndex)) {
      return;
    }
    callback(dayIndex, sectionIndex);
  }

  /// 桌面端悬停：把鼠标所在空闲格记下来，用来浮出「+」提示。
  void _handleHoverAtPosition(
    Offset localPosition, {
    required double timeColumnWidth,
    required double dayColumnWidth,
    required double headerHeight,
    required List<double> sectionUnits,
    required List<double> gapUnits,
    required double rowHeight,
  }) {
    if (widget.onEmptySlotTap == null) {
      _clearHoverSlot();
      return;
    }
    ({int day, int section})? next;
    if (localPosition.dx >= timeColumnWidth &&
        localPosition.dy >= headerHeight) {
      final dayIndex = ((localPosition.dx - timeColumnWidth) / dayColumnWidth)
          .floor();
      if (dayIndex >= 0 && dayIndex < widget.days.length) {
        final sectionIndex = _sectionIndexForOffset(
          localPosition.dy,
          headerHeight: headerHeight,
          sectionUnits: sectionUnits,
          gapUnits: gapUnits,
          rowHeight: rowHeight,
        );
        if (sectionIndex != null && !_hasCourseAtSlot(dayIndex, sectionIndex)) {
          next = (day: dayIndex, section: sectionIndex);
        }
      }
    }
    if (next != _hoverSlot) {
      setState(() => _hoverSlot = next);
    }
  }

  void _clearHoverSlot() {
    if (_hoverSlot != null) {
      setState(() => _hoverSlot = null);
    }
  }

  String _formatWeeks(List<int> weeks) {
    if (weeks.isEmpty) {
      return '暂无周次信息';
    }
    final sorted = [...weeks]..sort();
    final ranges = <String>[];
    var rangeStart = sorted.first;
    var previous = sorted.first;
    for (var index = 1; index < sorted.length; index++) {
      final current = sorted[index];
      if (current == previous + 1) {
        previous = current;
      } else {
        ranges.add(
          rangeStart == previous ? '$rangeStart' : '$rangeStart-$previous',
        );
        rangeStart = current;
        previous = current;
      }
    }
    ranges.add(
      rangeStart == previous ? '$rangeStart' : '$rangeStart-$previous',
    );
    return '第 ${ranges.join('、')} 周';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 848.0;
        final viewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 940.0;
        // 视口底部有一段是被挡住的（悬浮胶囊、三键导航的系统栏、全屏时的手势条）。
        // 做法：课表**照旧铺满整个视口**（一屏能看到最多内容），但内容末尾额外垫上
        // 这段遮挡高度——于是滚动区间永远覆盖得住它，滑到底时最后一节正好停在胶囊
        // 上沿，不会被永久压住。
        //
        // 上限 45%：分屏/超小窗里被挡住的高度可能大得离谱，封顶避免垫得过分。
        final obstruction = math.min(
          widget.bottomObstruction,
          viewportHeight * 0.45,
        );
        // 时间栏按视口比例收窄（28~34），把省下的宽度让给课程列；
        // 列内文字用 FittedBox 缩放，窄一点也不会被截断。
        // 宽屏放宽到 40（见 ScheduleWideLayout.timeAxisMaxWidth）。
        final widthClass = WindowWidth.of(viewportWidth);
        final heightClass = WindowHeight.of(viewportHeight);
        final timeColumnWidth = math.min(
          viewportWidth,
          (viewportWidth * 0.08).clamp(
            28.0,
            ScheduleWideLayout.timeAxisMaxWidth(widthClass),
          ),
        );
        final dayColumnWidth =
            (viewportWidth - timeColumnWidth) / widget.days.length;
        // Keep the whole week visible; adapt text to its actual column width
        // instead of enforcing a minimum width that requires horizontal scroll.
        // 字号与「是否紧凑档」出自同一个实例：自适应行高按这套字号反推卡片高度，
        // 分开算会让「算出来放得下」与「画出来挤」对不上。
        final typography = ScheduleGridTypography.of(
          dayColumnWidth: dayColumnWidth,
          width: widthClass,
        );
        final compactMode = typography.compact;
        final hasHeaderDates =
            widget.headerDates != null &&
            widget.headerDates!.length == widget.days.length;
        final sectionUnits = [
          for (final time in widget.times) time == '网课' ? 1.8 : 1.0,
        ];
        // 空档留白也占高度，所以要一起进总高度与行位置。行高按总高度反推，
        // 因此每节会被等比压掉一点点——这是留白方案必然的代价，不看这一项
        // 就会把课表撑出视口。
        final gapUnits = _gapUnits();
        final totalSectionUnits =
            sectionUnits.fold<double>(0, (sum, value) => sum + value) +
            gapUnits.fold<double>(0, (sum, value) => sum + value);
        final headerHeight =
            (viewportHeight *
                    (hasHeaderDates
                        ? (compactMode ? 0.068 : 0.082)
                        : (compactMode ? 0.05 : 0.062)))
                .clamp(
                  hasHeaderDates
                      ? (compactMode ? 38.0 : 46.0)
                      : (compactMode ? 28.0 : 36.0),
                  hasHeaderDates
                      ? (compactMode ? 50.0 : 66.0)
                      : (compactMode ? 38.0 : 50.0),
                )
                .toDouble();
        // —— 字号只取决于列宽，与行高无关，先定下来：自适应模式算行高时要用到。
        final titleFontSize = typography.title;
        final bodyFontSize = typography.body;
        final metaFontSize = typography.meta;
        // —— 行高：基准是「课表刚好铺满一屏」，再按设置决定要不要拉长。
        //    拉长后 totalHeight 超过视口，由外层的 SingleChildScrollView 接管滚动。
        //
        //    默认的「一屏显示」在侧边导航的矮窗口里允许均分到 32（否则 12 节
        //    在 700 高的窗口里放不进一屏）；自适应/自定义仍守 48 下限，超出
        //    视口的部分由外层滚动。
        final settings = AppScope.of(context).settings;
        final rowHeightMode = settings.scheduleRowHeightMode;
        final fitRowHeight =
            (viewportHeight - headerHeight) / totalSectionUnits;
        final baseRowHeight = math.max(
          fitRowHeight,
          rowHeightMode == ScheduleRowHeightMode.even
              ? ScheduleWideLayout.minRowHeightForOneScreen(
                  widthClass,
                  heightClass,
                )
              : ScheduleWideLayout.minRowHeight(widthClass, heightClass),
        );
        final rowHeight = switch (rowHeightMode) {
          // 用户自己定倍率：想看多大就多大，与内容无关。
          ScheduleRowHeightMode.custom =>
            baseRowHeight * settings.scheduleRowHeightScale,
          // 一屏显示：一律不拉长，尽量让全部节次落在一屏。
          ScheduleRowHeightMode.even => baseRowHeight,
          // 自适应：内容放得下就完全不动，放不下才等比拉长。
          ScheduleRowHeightMode.adaptive => requiredRowHeightForFullContent(
            cards: _fitRequests(
              sectionUnits,
              compactMode: compactMode,
              baseRowHeight: baseRowHeight,
            ),
            baseRowHeight: baseRowHeight,
            dayColumnWidth: dayColumnWidth,
            titleFontSize: titleFontSize,
            metaFontSize: metaFontSize,
            bodyFontSize: bodyFontSize,
            compactMode: compactMode,
            showCardSectionRange: viewModel.showCardSectionRange,
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
            // 封顶在 1.7 屏：反推用的「内容高度 ÷ 节数」对 1 节的卡特别敏感
            // （同一份内容占 2 节只要一半行高），自定义课程几乎都是 1 节，
            // 不封顶加一门课就能把课表拉成三屏。超出部分由卡片内部按优先级
            // 让步（课程名优先，教室、节次行依次压缩）。
            maxRowHeight: baseRowHeight * adaptiveMaxRowHeightScale,
          ),
        };
        final totalWidth = viewportWidth;
        final totalHeight = headerHeight + totalSectionUnits * rowHeight;
        // 内容比课表本身多出来的那一段：被胶囊/系统栏挡住的高度 + 用户要求的
        // 「多滑半屏」，都由背景铺满。
        final extraScroll = widget.extraScrollFactor <= 0
            ? 0.0
            : viewportHeight * widget.extraScrollFactor;
        final contentHeight = totalHeight + obstruction + extraScroll;
        double sectionTop(int sectionIndex) {
          var unitsBefore = 0.0;
          for (
            var index = 0;
            index < sectionIndex && index < sectionUnits.length;
            index++
          ) {
            unitsBefore += sectionUnits[index];
            if (index < gapUnits.length) {
              unitsBefore += gapUnits[index];
            }
          }
          return headerHeight + unitsBefore * rowHeight;
        }

        double sectionHeight(int sectionIndex, int sectionCount) {
          var units = 0.0;
          final end = (sectionIndex + sectionCount).clamp(
            0,
            sectionUnits.length,
          );
          for (var index = sectionIndex; index < end; index++) {
            units += sectionUnits[index];
            // 连堂跨过空档（罕见）时把留白算进来，块才盖得住；末节之后的
            // 空档不属于这一块。
            if (index + 1 < end && index < gapUnits.length) {
              units += gapUnits[index];
            }
          }
          return units * rowHeight;
        }

        // 真实钟点 → 像素。考试这类不落在整节上的块靠它定位：13:30 的考试
        // 画在 13:30 该在的高度，而不是被折进第 6 节（14:00）的格子。
        final timeAxis = ScheduleTimeAxis.build(
          times: widget.times,
          endTimes: widget.endTimes,
          sectionUnits: sectionUnits,
          gapUnits: gapUnits,
          rowHeight: rowHeight,
          headerHeight: headerHeight,
        );

        // 午休 / 晚休格子：由留白节高还原成像素几何。落到格子里的安排不再
        // 按时间轴等比摆放，而是吸附到上半 / 下半格。
        final bandLayouts = buildBreakBandLayouts(
          times: widget.times,
          endTimes: widget.endTimes,
          sectionUnits: sectionUnits,
          gapUnits: gapUnits,
          anchoredSpans: _anchoredSpans(),
          rowHeight: rowHeight,
          headerHeight: headerHeight,
        );

        double courseTop(CourseBlockData course) {
          final layout = _bandLayoutOf(course, bandLayouts);
          if (layout != null) {
            final assignment = layout.assign(
              course.clockStartMinute!,
              course.clockEndMinute!,
            );
            return layout.slot(assignment.row, span: assignment.span).top;
          }
          final start = course.clockStartMinute;
          if (start != null && timeAxis.isUsable) {
            return timeAxis.yForMinute(start);
          }
          return sectionTop(course.startSection);
        }

        double courseHeight(CourseBlockData course) {
          final layout = _bandLayoutOf(course, bandLayouts);
          if (layout != null) {
            final assignment = layout.assign(
              course.clockStartMinute!,
              course.clockEndMinute!,
            );
            return _bandCardHeight(
              layout,
              layout.slot(assignment.row, span: assignment.span),
              course,
              axis: timeAxis,
              rowHeight: rowHeight,
              bottomLimit: totalHeight,
            );
          }
          final start = course.clockStartMinute;
          final end = course.clockEndMinute;
          if (start != null && end != null && timeAxis.isUsable) {
            final span = timeAxis.yForMinute(end) - timeAxis.yForMinute(start);
            // 落在没有格子的空档里时（比如自定义时间表的短空档），至少留出
            // 能看清标题的一格高；同时不许顶出课表底部。
            final top = courseTop(course);
            return math.min(
              math.max(span, rowHeight * 0.8),
              math.max(totalHeight - top, rowHeight * 0.8),
            );
          }
          return sectionHeight(course.startSection, course.sectionCount);
        }

        final courseInset = (math.min(dayColumnWidth, rowHeight) * 0.06).clamp(
          4.0,
          8.0,
        );
        final courseRadius = (math.min(dayColumnWidth, rowHeight) * 0.18).clamp(
          6.0,
          8.0,
        );
        final overlapIndicatorColor = AppColors.isDark(context)
            ? const Color(0xFFFFFFFF)
            : const Color(0xFFFFFFFF);
        final primaryTextColor = AppColors.textPrimary(context);
        final secondaryTextColor = AppColors.textSecondary(context);
        final dividerColor = AppColors.divider(context);
        final accent = AppColors.accentDeep(context);
        final highlightColor = accent.withValues(
          alpha: AppColors.isDark(context) ? 0.13 : 0.44,
        );
        final highlightEdgeColor = accent.withValues(
          alpha: AppColors.isDark(context) ? 0.67 : 0.56,
        );
        // 重叠课程逐层错开几像素，保证下层卡片始终露出一角可点可见。
        // 设置里关掉后回到原始的完全重叠排布。
        final overlapLayers = _overlapLayers();
        // 落在午休 / 晚休格子里的卡片按半格摆位置，不再沿用按节次算的重叠层：
        // 错开几像素会让它偏离上半 / 下半格。同半格里挤了多张时才按先后错位，
        // 否则后画的会把先画的完全盖住。
        final bandRowCounts = <String, int>{};
        for (var index = 0; index < widget.courses.length; index++) {
          final course = widget.courses[index];
          final layout = _bandLayoutOf(course, bandLayouts);
          if (layout == null) continue;
          final assignment = layout.assign(
            course.clockStartMinute!,
            course.clockEndMinute!,
          );
          final key = '${layout.gapIndex}|${assignment.row}';
          final seat = bandRowCounts[key] ?? 0;
          bandRowCounts[key] = seat + 1;
          overlapLayers[index] = seat;
        }
        final overlapStep = viewModel.overlapOffsetEnabled
            ? (compactMode ? 4.0 : 6.0)
            : 0.0;
        final showStartTime = viewModel.showSectionStartTime;
        final showEndTime = viewModel.showSectionEndTime;
        // 午休 / 晚休格子是否铺一层与课表不同的底色；关掉后只剩标题与分隔线。
        final showBreakBandTint = AppScope.of(
          context,
        ).settings.scheduleBreakBandTint;
        final bandLabelFontSize = (rowHeight * (compactMode ? 0.16 : 0.2))
            .clamp(compactMode ? 8.0 : 9.5, compactMode ? 11.0 : 12.0)
            .toDouble();
        // 课程卡片底部是否显示节次行（如「1-2节」）；关闭后这一行的高度让给课程名。
        final showCardSectionRange = viewModel.showCardSectionRange;
        // 网格分隔线：竖线/横线可在设置里分别关闭（设置 → 课表显示）。
        final showGridVertical = AppScope.of(
          context,
        ).settings.showGridVerticalLines;
        final showGridHorizontal = AppScope.of(
          context,
        ).settings.showGridHorizontalLines;
        // 当前时间指示线：只在开启设置、且正在查看「今天」所在列（当前周）时出现。
        final nowIndicatorTop =
            (viewModel.showNowIndicator && widget.highlightedDayIndex != null)
            ? _nowIndicatorTop(
                times: widget.times,
                endTimes: widget.endTimes,
                sectionUnits: sectionUnits,
                gapUnits: gapUnits,
                rowHeight: rowHeight,
                headerHeight: headerHeight,
                now: _now,
              )
            : null;
        final todayTint = viewModel.todayColumnTint;
        final progressFill = viewModel.progressFillStyle;
        // 列描边：on=全高显示；off=隐藏；follow=只在顶部到当前时刻之间，
        // 且向进度线方向垂直渐显（课后无进度位置时不显示）。
        final todayEdge = viewModel.todayColumnEdge;
        final edgeFollowHeight = todayEdge == 'follow' ? nowIndicatorTop : null;
        final showEdge =
            widget.highlightedDayIndex != null &&
            todayEdge != 'off' &&
            (todayEdge != 'follow' || nowIndicatorTop != null);
        final edgeHeight = edgeFollowHeight ?? totalHeight;

        return Scrollbar(
          controller: _verticalController,
          thumbVisibility: true,
          child: AppRefreshView(
            onRefresh: widget.onRefresh,
            child: SingleChildScrollView(
              controller: _verticalController,
              primary: false,
              // 课表内容高度恒等于视口高度（没有可滚动区间），换成
              // AlwaysScrollable 后下拉只产生 overscroll，供 RefreshIndicator 判定。
              physics: const AlwaysScrollableScrollPhysics(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: (details) {
                  _handleEmptySlotAtPosition(
                    details.localPosition,
                    callback: widget.onEmptySlotLongPress,
                    timeColumnWidth: timeColumnWidth,
                    dayColumnWidth: dayColumnWidth,
                    headerHeight: headerHeight,
                    sectionUnits: sectionUnits,
                    gapUnits: gapUnits,
                    rowHeight: rowHeight,
                  );
                },
                onTapUp: (details) {
                  _handleEmptySlotAtPosition(
                    details.localPosition,
                    callback: widget.onEmptySlotTap,
                    timeColumnWidth: timeColumnWidth,
                    dayColumnWidth: dayColumnWidth,
                    headerHeight: headerHeight,
                    sectionUnits: sectionUnits,
                    gapUnits: gapUnits,
                    rowHeight: rowHeight,
                  );
                },
                child: MouseRegion(
                  onHover: (event) => _handleHoverAtPosition(
                    event.localPosition,
                    timeColumnWidth: timeColumnWidth,
                    dayColumnWidth: dayColumnWidth,
                    headerHeight: headerHeight,
                    sectionUnits: sectionUnits,
                    gapUnits: gapUnits,
                    rowHeight: rowHeight,
                  ),
                  onExit: (_) => _clearHoverSlot(),
                  child: SizedBox(
                    width: totalWidth,
                    height: contentHeight,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ColoredBox(
                            color: AppColors.scheduleGridBackground(context),
                            child:
                                widget.backgroundImageBytes == null &&
                                    (widget.backgroundVideoPath?.isEmpty ??
                                        true)
                                ? const SizedBox.expand()
                                : TransformedBackgroundImage(
                                    bytes: widget.backgroundImageBytes,
                                    videoPath: widget.backgroundVideoPath,
                                    transform: widget.backgroundImageTransform,
                                    opacity: widget.backgroundImageOpacity,
                                  ),
                          ),
                        ),
                        if (showGridVertical)
                          for (
                            var index = 0;
                            index <= widget.days.length;
                            index++
                          )
                            Positioned(
                              left: timeColumnWidth + index * dayColumnWidth,
                              top: 0,
                              // 列描边到课表真实底边为止，不跟着滚动垫底往下延伸。
                              bottom: obstruction,
                              child: Container(width: 0.5, color: dividerColor),
                            ),
                        if (showGridHorizontal)
                          for (
                            var index = 0;
                            index <= widget.times.length;
                            index++
                          )
                            Positioned(
                              left: 0,
                              right: 0,
                              top: index == widget.times.length
                                  ? totalHeight
                                  : sectionTop(index),
                              child: Container(
                                height: 0.5,
                                color: dividerColor,
                              ),
                            ),
                        // 空档格子的上边界：下边界就是下一节的顶边，上面那圈
                        // 横线已经画过了。格子有高度之后，12:15 这条线不再和
                        // 14:00 重合，必须单独补一根。
                        if (showGridHorizontal)
                          for (final layout in bandLayouts)
                            Positioned(
                              left: 0,
                              right: 0,
                              top: layout.top,
                              child: Container(
                                height: 0.5,
                                color: dividerColor,
                              ),
                            ),
                        // Positioned(
                        //   left: 0,
                        //   top: 0,
                        //   width: timeColumnWidth,
                        //   height: headerHeight,
                        //   child: Center(
                        //     child: Text(
                        //       '三月',
                        //       style: TextStyle(
                        //         color: const Color(0xFF48606E),
                        //         fontWeight: FontWeight.w700,
                        //         fontSize: (dayColumnWidth * (compactMode ? 0.24 : 0.13))
                        //             .clamp(compactMode ? 10.0 : 12.0, compactMode ? 13.0 : 16.0)
                        //             .toDouble(),
                        //       ),
                        //     ),
                        //   ),
                        // ),
                        for (
                          var index = 0;
                          index < widget.times.length;
                          index++
                        )
                          Positioned(
                            left: 0,
                            top: sectionTop(index),
                            width: timeColumnWidth,
                            height: sectionHeight(index, 1),
                            key: ValueKey('schedule-time-slot-$index'),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final indexFontSize =
                                    (rowHeight * (compactMode ? 0.18 : 0.22))
                                        .clamp(
                                          compactMode ? 11.0 : 13.0,
                                          compactMode ? 14.0 : 16.0,
                                        )
                                        .toDouble();
                                final timeFontSize =
                                    (rowHeight * (compactMode ? 0.11 : 0.14))
                                        .clamp(
                                          compactMode ? 8.0 : 10.0,
                                          compactMode ? 10.0 : 12.0,
                                        )
                                        .toDouble();

                                // Scale the complete label to the available slot,
                                // keeping both the section number and start time.
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                    vertical: 1,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        // 开始时间放在小节号上方，结束时间放在下方，
                                        // 两者都可在设置里单独关掉。
                                        if (showStartTime) ...[
                                          Text(
                                            widget.times[index],
                                            maxLines: 1,
                                            softWrap: false,
                                            style: TextStyle(
                                              fontSize: timeFontSize,
                                              color: secondaryTextColor,
                                              height: 1,
                                            ),
                                          ),
                                          SizedBox(height: rowHeight * 0.03),
                                        ],
                                        Text(
                                          '${index + 1}',
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: primaryTextColor,
                                            fontSize: indexFontSize,
                                            height: 1,
                                          ),
                                        ),
                                        // 本节结束时间（开始时间 + 45 分钟）；
                                        // 「网课」这类无区间的行不显示。
                                        if (showEndTime &&
                                            index < widget.endTimes.length &&
                                            widget.endTimes[index].isNotEmpty &&
                                            widget.endTimes[index] !=
                                                widget.times[index]) ...[
                                          SizedBox(height: rowHeight * 0.03),
                                          Text(
                                            widget.endTimes[index],
                                            maxLines: 1,
                                            softWrap: false,
                                            style: TextStyle(
                                              fontSize: timeFontSize,
                                              color: secondaryTextColor
                                                  .withValues(alpha: 0.72),
                                              height: 1,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        // 午休 / 晚休格子：默认铺一层极淡的底（比课程卡弱得多，
                        // 不抢注意力），时间栏只写标题。上沿时间就是上一节的末尾、
                        // 下沿时间就是下一节的开始，那两条时间本来就标在相邻节次
                        // 上——挪到格子里只是同一时刻换个位置，所以留在这里写反而
                        // 等于让一套时间标注拆成两种排法。卡片层在格子之上，
                        // 落进来的考试正好压在格子里。
                        for (final layout in bandLayouts) ...[
                          if (showBreakBandTint)
                            Positioned(
                              left: 0,
                              top: layout.top,
                              width: totalWidth,
                              height: layout.height,
                              child: IgnorePointer(
                                child: ColoredBox(
                                  // 极淡一层就够：这里只用来区分「这不是课」，压得
                                  // 越重越像一块挡板。深色主题不叠加亮色，改用
                                  // 极低 alpha 的中性浅色，避免出现一大块灰紫。
                                  color: secondaryTextColor.withValues(
                                    alpha: AppColors.isDark(context)
                                        ? 0.045
                                        : 0.035,
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            left: 0,
                            top: layout.top,
                            width: timeColumnWidth,
                            height: layout.height,
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 1,
                                    vertical: 1,
                                  ),
                                  child: Text(
                                    layout.band.label,
                                    key: ValueKey(
                                      'schedule-band-label-${layout.gapIndex}',
                                    ),
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: bandLabelFontSize,
                                      height: 1,
                                      fontWeight: FontWeight.w600,
                                      color: secondaryTextColor.withValues(
                                        alpha: 0.86,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                        // 进度底色（纯色 / 渐变）：今天列自顶部到当前时间铺底色，
                        // 底缘即进度边界，线下保持裸背景。放在课程卡层之下，
                        // 只染色空白格，不给已上过的课程卡蒙色调。
                        if (nowIndicatorTop != null && progressFill != 'none')
                          Positioned(
                            left:
                                timeColumnWidth +
                                widget.highlightedDayIndex! * dayColumnWidth,
                            top: 0,
                            width: dayColumnWidth,
                            height: nowIndicatorTop,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: progressFill == 'gradient'
                                      ? LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            highlightEdgeColor.withValues(
                                              alpha: 0.0,
                                            ),
                                            highlightEdgeColor.withValues(
                                              alpha: 0.45,
                                            ),
                                          ],
                                        )
                                      : null,
                                  color: progressFill == 'solid'
                                      ? highlightColor
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        Positioned.fill(
                          child: AnimatedSwitcher(
                            duration: MotionSpec.durationOf(
                              context,
                              MotionSpec.state,
                            ),
                            switchInCurve: MotionSpec.decelerate,
                            switchOutCurve: MotionSpec.accelerate,
                            layoutBuilder: (currentChild, previousChildren) {
                              return Stack(
                                fit: StackFit.expand,
                                children: [...previousChildren, ?currentChild],
                              );
                            },
                            transitionBuilder: (child, animation) {
                              final isIncoming =
                                  child.key ==
                                  ValueKey<int>(widget.transitionKey);
                              final beginOffset = isIncoming
                                  ? Offset(widget.transitionDirection * 0.16, 0)
                                  : Offset(
                                      widget.transitionDirection * -0.16,
                                      0,
                                    );
                              final endOffset = isIncoming
                                  ? Offset.zero
                                  : Offset(
                                      widget.transitionDirection * -0.08,
                                      0,
                                    );

                              return SlideTransition(
                                position: Tween<Offset>(
                                  begin: beginOffset,
                                  end: endOffset,
                                ).animate(animation),
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              );
                            },
                            child: KeyedSubtree(
                              key: ValueKey<int>(widget.transitionKey),
                              child: Stack(
                                children: [
                                  // 全列底色为独立开关；进度底色（线下裸色）由
                                  // 下方纯色/渐变区域负责，两者可叠加也可各自关闭。
                                  if (widget.highlightedDayIndex != null &&
                                      todayTint)
                                    Positioned(
                                      left:
                                          timeColumnWidth +
                                          widget.highlightedDayIndex! *
                                              dayColumnWidth,
                                      top: 0,
                                      width: dayColumnWidth,
                                      height: totalHeight,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: highlightColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (showEdge)
                                    Positioned(
                                      left:
                                          timeColumnWidth +
                                          widget.highlightedDayIndex! *
                                              dayColumnWidth,
                                      top: 0,
                                      width: 2,
                                      height: edgeHeight,
                                      child: _buildTodayColumnEdge(
                                        followHeight: edgeFollowHeight,
                                        edgeColor: highlightEdgeColor,
                                        gradientToRight: true,
                                      ),
                                    ),
                                  if (showEdge)
                                    Positioned(
                                      left:
                                          timeColumnWidth +
                                          (widget.highlightedDayIndex! + 1) *
                                              dayColumnWidth -
                                          2,
                                      top: 0,
                                      width: 2,
                                      height: edgeHeight,
                                      child: _buildTodayColumnEdge(
                                        followHeight: edgeFollowHeight,
                                        edgeColor: highlightEdgeColor,
                                        gradientToRight: false,
                                      ),
                                    ),
                                  for (
                                    var index = 0;
                                    index < widget.days.length;
                                    index++
                                  )
                                    Positioned(
                                      left:
                                          timeColumnWidth +
                                          index * dayColumnWidth,
                                      top: 0,
                                      width: dayColumnWidth,
                                      height: headerHeight,
                                      child: Center(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              compactMode
                                                  ? widget.days[index]
                                                        .replaceFirst('周', '')
                                                  : widget.days[index],
                                              style: TextStyle(
                                                color:
                                                    widget.highlightedDayIndex ==
                                                        index
                                                    ? primaryTextColor
                                                    : secondaryTextColor,
                                                fontWeight: FontWeight.w700,
                                                fontSize:
                                                    (dayColumnWidth *
                                                            (compactMode
                                                                ? 0.24
                                                                : 0.13))
                                                        .clamp(
                                                          compactMode
                                                              ? 10.0
                                                              : 12.0,
                                                          compactMode
                                                              ? 13.0
                                                              : 16.0,
                                                        )
                                                        .toDouble(),
                                              ),
                                            ),
                                            if (hasHeaderDates) ...[
                                              SizedBox(
                                                height: compactMode ? 2 : 4,
                                              ),
                                              Text(
                                                widget.headerDates![index],
                                                style: TextStyle(
                                                  color:
                                                      (widget.highlightedDayIndex ==
                                                                  index
                                                              ? primaryTextColor
                                                              : secondaryTextColor)
                                                          .withValues(
                                                            alpha: 0.88,
                                                          ),
                                                  fontWeight: FontWeight.w600,
                                                  fontSize:
                                                      (dayColumnWidth *
                                                              (compactMode
                                                                  ? 0.16
                                                                  : 0.1))
                                                          .clamp(
                                                            compactMode
                                                                ? 8.0
                                                                : 10.0,
                                                            compactMode
                                                                ? 10.0
                                                                : 12.0,
                                                          )
                                                          .toDouble(),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  for (final peer in widget.peerOverlayCourses)
                                    Positioned(
                                      left:
                                          timeColumnWidth +
                                          peer.dayIndex * dayColumnWidth +
                                          courseInset,
                                      top:
                                          sectionTop(peer.startSection) +
                                          courseInset,
                                      width: dayColumnWidth - courseInset * 2,
                                      height:
                                          sectionHeight(
                                            peer.startSection,
                                            peer.sectionCount,
                                          ) -
                                          courseInset * 2,
                                      child: _PeerOverlayCard(peer: peer),
                                    ),
                                  for (
                                    var courseIndex = 0;
                                    courseIndex < widget.courses.length;
                                    courseIndex++
                                  )
                                    Positioned(
                                      left:
                                          timeColumnWidth +
                                          widget.courses[courseIndex].dayIndex *
                                              dayColumnWidth +
                                          courseInset +
                                          math.min(
                                                overlapLayers[courseIndex],
                                                3,
                                              ) *
                                              overlapStep,
                                      top:
                                          courseTop(
                                            widget.courses[courseIndex],
                                          ) +
                                          courseInset +
                                          math.min(
                                                overlapLayers[courseIndex],
                                                3,
                                              ) *
                                              overlapStep,
                                      width: dayColumnWidth - courseInset * 2,
                                      height:
                                          courseHeight(
                                            widget.courses[courseIndex],
                                          ) -
                                          courseInset * 2,
                                      child: Builder(
                                        builder: (context) {
                                          final course =
                                              widget.courses[courseIndex];
                                          final hasOverlap =
                                              _hasOverlappingCourse(course);
                                          // 课表卡片按设置移除冗余的「江阴」、并把全角括号
                                          // 换成半角；详情页、编辑器与存档都不受影响。
                                          final halfWidthBrackets =
                                              AppScope.of(context)
                                                  .settings
                                                  .halfWidthBracketsInSchedule;
                                          final useAbbreviations = AppScope.of(
                                            context,
                                          ).settings.useCourseAbbreviations;
                                          final displayTitle = scheduleCardText(
                                            courseDisplayName(
                                              course.title,
                                              useAbbreviations:
                                                  useAbbreviations,
                                            ),
                                            halfWidthBrackets:
                                                halfWidthBrackets,
                                          );
                                          final displayNote = scheduleCardText(
                                            course.noteForWeek(
                                              widget.currentWeek,
                                            ),
                                            halfWidthBrackets:
                                                halfWidthBrackets,
                                          );
                                          final displayLocation =
                                              scheduleCardText(
                                                _scheduleCardLocation(
                                                  course.location,
                                                  hideJiangyin:
                                                      AppScope.of(context)
                                                          .settings
                                                          .hideJiangyinInSchedule,
                                                ),
                                                halfWidthBrackets:
                                                    halfWidthBrackets,
                                              );
                                          // 卡片实际底色（配色集 / 单课覆盖 / 深浅色换算之后的
                                          // 那一版）：正文与副行墨色按它的亮度逐卡选取，用户自选
                                          // 任意课程色时也不会出现白字压浅底。
                                          final baseCardSurface =
                                              AppColors.courseCardColor(
                                                context,
                                                course.color,
                                                colorSet: AppScope.of(
                                                  context,
                                                ).settings.activeCourseColorSet,
                                                customColorValue:
                                                    resolveCourseColorOverrideValue(
                                                      AppScope.of(context)
                                                          .settings
                                                          .courseColorOverrides,
                                                      courseColorIdentity(
                                                        course,
                                                      ),
                                                      week: widget.currentWeek,
                                                      dayIndex: course.dayIndex,
                                                      startSection:
                                                          course.startSection,
                                                    ),
                                              );
                                          // 桌面宽屏：低饱和底色 + 左侧 3px 指示条 +
                                          // 选中描边。手机端保持原有高亮卡片与交互。
                                          final desktopCards = WindowWidth.of(
                                            MediaQuery.sizeOf(context).width,
                                          ).replacesHeaderWithToolbar;
                                          final cardSurface = desktopCards
                                              ? desktopCourseSurface(
                                                  baseCardSurface,
                                                  dark: AppColors.isDark(
                                                    context,
                                                  ),
                                                )
                                              : baseCardSurface;
                                          final selected =
                                              desktopCards &&
                                              widget.selectedCourseKey !=
                                                  null &&
                                              widget.selectedCourseKey ==
                                                  courseOrderIdentity(course);
                                          final hoverText = [
                                            course.title,
                                            if (course.teacher.isNotEmpty)
                                              '教师：${course.teacher}',
                                            if (displayLocation.isNotEmpty)
                                              '教室：$displayLocation',
                                            _formatWeeks(course.activeWeeks),
                                          ].join('\n');
                                          return Tooltip(
                                            message: hoverText,
                                            waitDuration: const Duration(
                                              milliseconds: 300,
                                            ),
                                            preferBelow: false,
                                            child: Semantics(
                                              button: true,
                                              label:
                                                  '${course.title}，星期${course.dayIndex + 1}，'
                                                  '第${course.startSection + 1}-${course.endSection}节'
                                                  '${course.location.isEmpty ? '' : '，${course.location}'}',
                                              child: Hero(
                                                tag: scheduleCourseHeroTag(
                                                  course,
                                                ),
                                                child: Material(
                                                  color: Colors.transparent,
                                                  child: InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          courseRadius,
                                                        ),
                                                    onTap: () =>
                                                        _handleCourseTap(
                                                          course,
                                                        ),
                                                    onSecondaryTapUp: (details) =>
                                                        _showCourseContextMenu(
                                                          course,
                                                          details
                                                              .globalPosition,
                                                        ),
                                                    child: Ink(
                                                      decoration: BoxDecoration(
                                                        color: cardSurface,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              courseRadius,
                                                            ),
                                                        border: Border.all(
                                                          color: selected
                                                              ? AppColors.accentDeep(
                                                                  context,
                                                                )
                                                              : AppColors.isDark(
                                                                  context,
                                                                )
                                                              ? const Color(
                                                                  0x3AFFFFFF,
                                                                )
                                                              : const Color(
                                                                  0x220F172A,
                                                                ),
                                                          width: selected
                                                              ? 2
                                                              : 0.8,
                                                        ),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: selected
                                                                ? AppColors.accentDeep(
                                                                    context,
                                                                  ).withValues(
                                                                    alpha: 0.20,
                                                                  )
                                                                : const Color(
                                                                    0x16000000,
                                                                  ),
                                                            blurRadius: selected
                                                                ? 16
                                                                : 12,
                                                            offset:
                                                                const Offset(
                                                                  0,
                                                                  6,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      child: LayoutBuilder(
                                                        builder:
                                                            (
                                                              context,
                                                              cardConstraints,
                                                            ) {
                                                              // 左右内边距压到与行高计算共用的下限
                                                              // [minScheduleCardPadding]：卡片里能放字的宽度
                                                              // 尽可能大，断行更少；并且仍只由列宽决定，
                                                              // 不按单张卡片的内容二次收缩（否则同一门课在
                                                              // 不同天会断在不同位置）。
                                                              final cardPadding =
                                                                  minScheduleCardPadding;
                                                              // 节次行与地点行同一字号（metaFontSize）：
                                                              // 两者在卡片里是同一层信息，字号必须一致；
                                                              // 宽度不足时换行，不再缩小或裁剪。
                                                              final cardSectionStyle = TextStyle(
                                                                fontSize:
                                                                    metaFontSize,
                                                                color:
                                                                    courseCardMutedInk(
                                                                      cardSurface,
                                                                    ),
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w500,
                                                                height: 1.25,
                                                              );
                                                              final cardSectionText =
                                                                  _formatCardSectionRange(
                                                                    course,
                                                                  );
                                                              // —— 样式与缩放信息提到这里定义（原本在
                                                              // Padding 内部的 LayoutBuilder 里）。因为
                                                              // 接下来要按「课程名差多少」决定左右内边距，
                                                              // 而内边距必须在 Padding 那一层就定好。
                                                              // 样式只有这一份：量宽度与画文字共用。
                                                              final scaler =
                                                                  MediaQuery.textScalerOf(
                                                                    context,
                                                                  );
                                                              final textDirection =
                                                                  Directionality.of(
                                                                    context,
                                                                  );
                                                              // 课程名比基准字号大 1：
                                                              // schedule_row_height.dart 里的同名
                                                              // 样式要同步，否则"算"与"画"不一致。
                                                              final titleSize =
                                                                  (compactMode
                                                                      ? titleFontSize -
                                                                            0.4
                                                                      : titleFontSize) +
                                                                  1.0;
                                                              final titleStyle = TextStyle(
                                                                color:
                                                                    courseCardInk(
                                                                      cardSurface,
                                                                    ),
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                fontSize:
                                                                    titleSize,
                                                                // 行距比原来宽一半：课程名折成
                                                                // 两三行时，行与行贴在一起很难
                                                                // 扫读（空白是 行高-1，即
                                                                // 0.28→0.42、紧凑 0.08→0.12）。
                                                                // 改这里必须同步改
                                                                // schedule_row_height.dart 里
                                                                // 同一份样式，否则"算出来放得下、
                                                                // 画出来却挤"。
                                                                height:
                                                                    compactMode
                                                                    ? 1.12
                                                                    : 1.42,
                                                              );
                                                              final metaStyle = TextStyle(
                                                                fontSize:
                                                                    metaFontSize,
                                                                color:
                                                                    courseCardMutedInk(
                                                                      cardSurface,
                                                                    ),
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w500,
                                                                height: 1.25,
                                                              );
                                                              // 内边距已在上面按列宽定好并固定下来：这里不再
                                                              // 按「课程名差多少字」逐张收紧，保证同一列里
                                                              // 所有卡片的文本可用宽度一致、断行位置一致。
                                                              final indicatorSize = math.min(
                                                                10.0,
                                                                math.max(
                                                                  6.0,
                                                                  math.min(
                                                                        cardConstraints
                                                                            .maxWidth,
                                                                        cardConstraints
                                                                            .maxHeight,
                                                                      ) *
                                                                      0.12,
                                                                ),
                                                              );
                                                              final indicatorInset =
                                                                  math.min(
                                                                    6.0,
                                                                    math.max(
                                                                      courseInset *
                                                                          0.65,
                                                                      3.0,
                                                                    ),
                                                                  );
                                                              final indicatorWidth =
                                                                  math.min(
                                                                    16.0,
                                                                    math.max(
                                                                      indicatorSize *
                                                                          1.55,
                                                                      10.0,
                                                                    ),
                                                                  );
                                                              final indicatorHeight =
                                                                  math.min(
                                                                    7.0,
                                                                    math.max(
                                                                      indicatorSize *
                                                                          0.6,
                                                                      4.0,
                                                                    ),
                                                                  );

                                                              return Stack(
                                                                clipBehavior:
                                                                    Clip.none,
                                                                children: [
                                                                  Padding(
                                                                    // 上下内边距同样压到最小值，把高度尽量
                                                                    // 让给课程名，多出来的几像素常常正好够一行。
                                                                    padding: EdgeInsets.fromLTRB(
                                                                      cardPadding,
                                                                      minScheduleCardPadding +
                                                                          (hasOverlap
                                                                              ? indicatorHeight +
                                                                                    indicatorInset
                                                                              : 0),
                                                                      cardPadding,
                                                                      minScheduleCardPadding,
                                                                    ),
                                                                    child: LayoutBuilder(
                                                                      builder:
                                                                          (
                                                                            context,
                                                                            textConstraints,
                                                                          ) {
                                                                            // 标题样式、缩放信息、
                                                                            // metaStyle 都在 Padding
                                                                            // 外层定义好了（那里要先按
                                                                            // 「课程名差多少」决定左右
                                                                            // 内边距，见 textFit）：
                                                                            // 这里直接复用，量行高与画
                                                                            // 文字共用同一份，不会两处
                                                                            // 不一致。
                                                                            // Account for the actual font and accessibility scale.
                                                                            final painter = TextPainter(
                                                                              text: TextSpan(
                                                                                text: '课',
                                                                                style: titleStyle,
                                                                              ),
                                                                              textDirection: textDirection,
                                                                              textScaler: scaler,
                                                                            )..layout();
                                                                            final lineHeight =
                                                                                painter.height;
                                                                            painter.dispose();
                                                                            // —— 先量后画：底部必显示区（节次行 / 教室行 / 备注行）
                                                                            // 先预留，剩下的高度全部按「实际能装几行」分给标题。
                                                                            final metaLineHeight = measureLineHeight(
                                                                              style: metaStyle,
                                                                              textScaler: scaler,
                                                                              textDirection: textDirection,
                                                                            );
                                                                            final sectionGap =
                                                                                courseInset *
                                                                                (compactMode
                                                                                    ? 0.2
                                                                                    : 0.4);
                                                                            final locationGap =
                                                                                courseInset *
                                                                                (compactMode
                                                                                    ? 0.2
                                                                                    : 0.35);
                                                                            final hasLocation =
                                                                                course.location.isNotEmpty;
                                                                            final showNoteLine =
                                                                                !compactMode &&
                                                                                course.hasNoteForWeek(
                                                                                  widget.currentWeek,
                                                                                );
                                                                            // 备注行固定一行，优先于标题预留（与渲染顺序一致）。
                                                                            final noteReserve =
                                                                                showNoteLine
                                                                                ? bodyFontSize *
                                                                                          1.25 +
                                                                                      courseInset *
                                                                                          0.28
                                                                                : 0.0;
                                                                            // —— 空间分配：节次行固定，标题与教室「按需求比例」共享剩余高度。
                                                                            // 关键：不再给任何一方设人为上限（过去的 3 行 / 1 行上限
                                                                            // 就是「空间够也省略」的根源），只在真的不够时按比例压缩，
                                                                            // 并各自保证至少一行、整行省略。
                                                                            final neededTitleLines = measureNeededLines(
                                                                              text: displayTitle,
                                                                              style: titleStyle,
                                                                              maxWidth: textConstraints.maxWidth,
                                                                              textScaler: scaler,
                                                                              textDirection: textDirection,
                                                                            );
                                                                            final neededLocationLines =
                                                                                hasLocation
                                                                                ? measureNeededLines(
                                                                                    text: displayLocation,
                                                                                    style: metaStyle,
                                                                                    maxWidth: textConstraints.maxWidth,
                                                                                    textScaler: scaler,
                                                                                    textDirection: textDirection,
                                                                                  )
                                                                                : 0;
                                                                            // 节次行（固定）+ 备注行（固定）之外的可用高度。
                                                                            // 节次行关掉后不再预留，这段高度留给课程名与教室。
                                                                            // 节次行允许换行，所以按它实际需要的行数（1~2）
                                                                            // 预留，避免换行时把标题挤到溢出的同时，
                                                                            // 也不需要所有卡片都多留一行。
                                                                            final neededSectionLines =
                                                                                showCardSectionRange
                                                                                ? measureNeededLines(
                                                                                    text: cardSectionText,
                                                                                    style: cardSectionStyle,
                                                                                    maxWidth: textConstraints.maxWidth,
                                                                                    textScaler: scaler,
                                                                                    textDirection: textDirection,
                                                                                  ).clamp(
                                                                                    1,
                                                                                    2,
                                                                                  )
                                                                                : 0;
                                                                            final sectionReserve =
                                                                                neededSectionLines >
                                                                                    0
                                                                                ? metaLineHeight *
                                                                                          neededSectionLines +
                                                                                      sectionGap
                                                                                : 0.0;
                                                                            final roomForMeta =
                                                                                textConstraints.maxHeight >=
                                                                                sectionReserve +
                                                                                    lineHeight;
                                                                            final sharedHeight =
                                                                                textConstraints.maxHeight -
                                                                                (roomForMeta
                                                                                    ? sectionReserve
                                                                                    : 0.0) -
                                                                                (roomForMeta
                                                                                    ? noteReserve
                                                                                    : 0.0);
                                                                            // 教室优先：先扣掉课程名保底 1 行，剩余高度优先给教室，最后才回填课程名；
                                                                            // 连两行都放不下时教室整行隐藏（subLines = 0）。
                                                                            // 详见 allocateLines 的说明表。
                                                                            final allocation = allocateLines(
                                                                              availableHeight: sharedHeight,
                                                                              titleLineHeight: lineHeight,
                                                                              subLineHeight: metaLineHeight,
                                                                              neededTitleLines: neededTitleLines,
                                                                              neededSubLines: neededLocationLines,
                                                                              gap: locationGap,
                                                                              hasSub: hasLocation,
                                                                              // 课程名优先：放不下时先把课程名要的行数给足，
                                                                              // 教室行退到剩余空间，而不是把课程名压成一行截断。
                                                                              titleFirst: true,
                                                                            );
                                                                            final titleLines =
                                                                                allocation.titleLines;
                                                                            final locationMaxLines =
                                                                                allocation.subLines;
                                                                            if (!roomForMeta) {
                                                                              // ClipRect 只是极端兜底（可用高度不足一行时），
                                                                              // 正常情况 titleLines × lineHeight 恰好放得下。
                                                                              return ClipRect(
                                                                                child: Text(
                                                                                  displayTitle,
                                                                                  maxLines: titleLines,
                                                                                  overflow: TextOverflow.clip,
                                                                                  style: titleStyle,
                                                                                ),
                                                                              );
                                                                            }
                                                                            return Column(
                                                                              crossAxisAlignment: CrossAxisAlignment.start,
                                                                              children: [
                                                                                Expanded(
                                                                                  child: Column(
                                                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                                                    children: [
                                                                                      Flexible(
                                                                                        child: _buildTitleText(
                                                                                          displayTitle: displayTitle,
                                                                                          // 分组名要和标题走同一套显示处理（半角括号、罗马数字），
                                                                                          // 否则标题里已是半角、分组名还是全角，尾部匹配不上就拆不开。
                                                                                          groupName: scheduleCardText(
                                                                                            course.groupName,
                                                                                            halfWidthBrackets: halfWidthBrackets,
                                                                                          ),
                                                                                          maxLines: titleLines,
                                                                                          neededLines: neededTitleLines,
                                                                                          style: titleStyle,
                                                                                        ),
                                                                                      ),
                                                                                      if (!compactMode &&
                                                                                          course.hasNoteForWeek(
                                                                                            widget.currentWeek,
                                                                                          )) ...[
                                                                                        SizedBox(
                                                                                          height:
                                                                                              courseInset *
                                                                                              0.28,
                                                                                        ),
                                                                                        Flexible(
                                                                                          child: Text(
                                                                                            displayNote,
                                                                                            maxLines: 1,
                                                                                            overflow: TextOverflow.ellipsis,
                                                                                            style: TextStyle(
                                                                                              fontSize: bodyFontSize,
                                                                                              color: secondaryTextColor,
                                                                                            ),
                                                                                          ),
                                                                                        ),
                                                                                      ],
                                                                                    ],
                                                                                  ),
                                                                                ),
                                                                                // 教室固定单行，紧贴「1-2节」上方，
                                                                                // 中间腾出的高度全部留给课程名。
                                                                                if (course.location.isNotEmpty &&
                                                                                    locationMaxLines >
                                                                                        0) ...[
                                                                                  SizedBox(
                                                                                    height:
                                                                                        courseInset *
                                                                                        (compactMode
                                                                                            ? 0.2
                                                                                            : 0.35),
                                                                                  ),
                                                                                  _buildMetaLine(
                                                                                    text: displayLocation,
                                                                                    fontSize: metaFontSize,
                                                                                    color: secondaryTextColor,
                                                                                    maxLines: locationMaxLines,
                                                                                  ),
                                                                                ],
                                                                                if (showCardSectionRange) ...[
                                                                                  SizedBox(
                                                                                    height:
                                                                                        courseInset *
                                                                                        (compactMode
                                                                                            ? 0.2
                                                                                            : 0.4),
                                                                                  ),
                                                                                  // 节次行固定贴在卡片最底部（前面的 Expanded
                                                                                  // 占满剩余高度），与地点行同字号、允许换行，
                                                                                  // 不缩小也不裁剪。
                                                                                  Text(
                                                                                    cardSectionText,
                                                                                    maxLines: 2,
                                                                                    softWrap: true,
                                                                                    overflow: TextOverflow.clip,
                                                                                    style: cardSectionStyle,
                                                                                  ),
                                                                                ],
                                                                              ],
                                                                            );
                                                                          },
                                                                    ),
                                                                  ),
                                                                  if (hasOverlap)
                                                                    Positioned(
                                                                      top:
                                                                          indicatorInset,
                                                                      left:
                                                                          indicatorInset,
                                                                      child: IgnorePointer(
                                                                        child: Container(
                                                                          width:
                                                                              indicatorWidth,
                                                                          height:
                                                                              indicatorHeight,
                                                                          decoration: BoxDecoration(
                                                                            color:
                                                                                overlapIndicatorColor,
                                                                            borderRadius: BorderRadius.circular(
                                                                              indicatorHeight /
                                                                                  2,
                                                                            ),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  if (course.hasNoteForWeek(
                                                                        widget
                                                                            .currentWeek,
                                                                      ) &&
                                                                      AppScope.of(
                                                                        context,
                                                                      ).settings.showNoteStar)
                                                                    Positioned(
                                                                      top:
                                                                          compactMode
                                                                          ? -7.5
                                                                          : -9,
                                                                      right:
                                                                          compactMode
                                                                          ? -7.5
                                                                          : -9,
                                                                      child: IgnorePointer(
                                                                        child: Container(
                                                                          padding:
                                                                              const EdgeInsets.all(
                                                                                2,
                                                                              ),
                                                                          decoration: BoxDecoration(
                                                                            color: AppColors.card(
                                                                              context,
                                                                            ),
                                                                            shape:
                                                                                BoxShape.circle,
                                                                          ),
                                                                          child: Icon(
                                                                            Icons.star_rounded,
                                                                            size:
                                                                                compactMode
                                                                                ? 11
                                                                                : 14,
                                                                            color:
                                                                                AppColors.primaryDeep,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  Positioned(
                                                                    right: 4,
                                                                    bottom: 4,
                                                                    child: _CourseTodoDot(
                                                                      courseKey:
                                                                          agendaCourseKeyOf(
                                                                            course,
                                                                          ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              );
                                                            },
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (_hoverSlot != null &&
                            widget.onEmptySlotTap != null &&
                            _hoverSlot!.day >= 0 &&
                            _hoverSlot!.day < widget.days.length &&
                            _hoverSlot!.section >= 0 &&
                            _hoverSlot!.section < sectionUnits.length)
                          Positioned(
                            left:
                                timeColumnWidth +
                                _hoverSlot!.day * dayColumnWidth +
                                (dayColumnWidth - 26) / 2,
                            top:
                                sectionTop(_hoverSlot!.section) +
                                (sectionHeight(_hoverSlot!.section, 1) - 26) /
                                    2,
                            width: 26,
                            height: 26,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppColors.accentTint(context),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.accent(
                                      context,
                                    ).withValues(alpha: 0.5),
                                    width: 1,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.shadow(context),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  Icons.add_rounded,
                                  size: 18,
                                  color: AppColors.accentDeep(context),
                                ),
                              ),
                            ),
                          ),
                        if (nowIndicatorTop != null)
                          Positioned(
                            left:
                                timeColumnWidth +
                                widget.highlightedDayIndex! * dayColumnWidth,
                            top: nowIndicatorTop,
                            width: dayColumnWidth,
                            height: 0,
                            child: Semantics(
                              label:
                                  '当前时间 ${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}',
                              child: IgnorePointer(
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned(
                                      top: -1,
                                      left: 3,
                                      right: 0,
                                      child: Container(
                                        height: 2,
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              highlightEdgeColor.withValues(
                                                alpha: 0.95,
                                              ),
                                              highlightEdgeColor.withValues(
                                                alpha: 0.35,
                                              ),
                                            ],
                                          ),
                                          borderRadius: const BorderRadius.all(
                                            Radius.circular(999),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      top: -3.5,
                                      left: 0,
                                      child: Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: highlightEdgeColor,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 1.2,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Color(0x40000000),
                                              blurRadius: 3,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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
      },
    );
  }
}

/// 课表卡片上的地点：按设置移除冗余的「江阴」。
///
/// 只在开启设置、且地点确实含「江阴」时处理；清理后若为空（例如原文只有「江阴」）
/// 则退回原文，避免卡片上什么都不显示。
String _scheduleCardLocation(String location, {required bool hideJiangyin}) {
  if (!hideJiangyin || !location.contains('江阴')) return location;
  final stripped = location
      .replaceAll('江阴', '')
      .replaceAll(RegExp(r'^[\s\-—–、,，/]+'), '')
      .replaceAll(RegExp(r'[\s\-—–、,，/]+$'), '')
      .trim();
  return stripped.isEmpty ? location : stripped;
}

/// 详情页地点：保留原文，必要时在末尾补注教学楼。
///
/// 江阴校区的楼栋不用「I/II/III/IV」命名，因此含「江阴」时不补南京教学楼说明。
String _detailLocation(String location, {required bool annotateBuilding}) {
  if (!annotateBuilding || location.contains('江阴')) return location;
  final building = _buildingForRomanNumeral(location);
  if (building == null) return location;
  return '$location（南京 $building）';
}

/// 从地点里识别 I / II / III / IV（含 Ⅰ / Ⅱ / Ⅲ / Ⅳ）对应的教学楼。
///
/// 字母形式要求两侧不是英文字母，避免把单词里的 `I` 误当成楼栋编号；
/// 交替顺序按长到短，保证 `IV` 不会被当成 `I`。
String? _buildingForRomanNumeral(String location) {
  if (location.contains('Ⅳ')) return '第四教学楼';
  if (location.contains('Ⅲ')) return '第三教学楼';
  if (location.contains('Ⅱ')) return '第二教学楼';
  if (location.contains('Ⅰ')) return '第一教学楼';
  final match = RegExp(
    r'(?:^|[^A-Za-z])(IV|III|II|I)(?![A-Za-z])',
  ).firstMatch(location);
  switch (match?.group(1)) {
    case 'IV':
      return '第四教学楼';
    case 'III':
      return '第三教学楼';
    case 'II':
      return '第二教学楼';
    case 'I':
      return '第一教学楼';
  }
  return null;
}

/// 课程详情里的行内颜色设置。
///
/// 入口只有一个：颜色代码。要么直接填 `RRGGBB`，要么点右侧取色器挑一个。
/// 之前那版一展开就铺满当前配色集的几十个色块、下面还挂着「其它配色集」，
/// 一屏颜色比课表本身还密：人得先在几十个近似色里找一个，找到的还未必是想要的，
/// 而真正想做的往往只是「把这门课换成我知道的那个色值」。
///
/// 作用域仍然是三级（这门课 / 这一周 / 这一次）：「把这门课改个色」和
/// 「就这一周临时区分一下」是两种真实需求，只有前者的话用完还得记得改回来。
class _CourseColorPanel extends StatefulWidget {
  const _CourseColorPanel({
    required this.course,
    required this.currentWeek,
    required this.scrollController,
  });

  final CourseBlockData course;
  final int? currentWeek;

  /// 详情面板的外层滚动控制器：输入框获得焦点、键盘顶起来之后，
  /// 用它把输入框滚到键盘上方。
  final ScrollController scrollController;

  @override
  State<_CourseColorPanel> createState() => _CourseColorPanelState();
}

class _CourseColorPanelState extends State<_CourseColorPanel> {
  CourseColorScope _scope = CourseColorScope.course;

  /// 自定义颜色代码默认收起：它是「知道确切色值」时的进阶入口，
  /// 大多数人只是想在配色集里点一个顺眼的，不该一上来就对着输入框。
  bool _showHex = false;

  /// 当前展开着看颜色的那套配色。
  ///
  /// 同时只展开一套：四套配色各摊一行色块的话，光挑颜色就要占掉小半屏。
  /// 允许跨配色集取色 —— 用户想要的往往是「海盐那套里的某个青」，而不是
  /// 「必须先把整套课表换过去」。
  String? _expandedSetId;

  final TextEditingController _hex = TextEditingController();
  final FocusNode _hexFocus = FocusNode();
  final GlobalKey _hexKey = GlobalKey();
  bool _seeded = false;

  /// 刚刚应用成功的提示语，几百毫秒内替换掉底部的配色集选择器。
  ///
  /// 不用 SnackBar：详情面板本身就是一层路由，贴底提示会被它整个盖住，
  /// 用户点完色块什么反馈都看不到，才会觉得「点了没反应」。
  String? _flash;
  Timer? _flashTimer;

  @override
  void initState() {
    super.initState();
    _hexFocus.addListener(_onFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 预填当前生效色：输入框是「微调」用的，从空白开始还得先去别处查色值。
    if (_seeded) return;
    _seeded = true;
    _setHexSilently(formatHexColor(_effectiveColor()));
    // 默认展开当前在用的那套，其余收成一行标题。
    _expandedSetId = AppScope.of(context).settings.activeCourseColorSet.id;
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _hexFocus.removeListener(_onFocusChanged);
    _hexFocus.dispose();
    _hex.dispose();
    super.dispose();
  }

  void _showFlash(String message) {
    if (!mounted) return;
    _flashTimer?.cancel();
    setState(() => _flash = message);
    _flashTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  void _onFocusChanged() {
    if (!_hexFocus.hasFocus) return;
    // 键盘高度要等系统 inset 更新之后才准，所以先滚一次、再补一次。
    _ensureHexVisible();
    Future<void>.delayed(const Duration(milliseconds: 320), () {
      if (mounted && _hexFocus.hasFocus) _ensureHexVisible();
    });
  }

  /// 把颜色代码输入框顶到键盘上方。
  ///
  /// 只靠 bottom sheet 的整体上浮还不够：面板内容高过可用高度时，输入框仍会
  /// 留在列表底部被挡住，这里按它在屏幕上的实际位置补一次滚动。
  void _ensureHexVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _hexKey.currentContext;
      if (target == null) return;
      final box = target.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final controller = widget.scrollController;
      if (!controller.hasClients) return;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final visibleBottom = MediaQuery.sizeOf(context).height - keyboard - 20;
      if (bottom <= visibleBottom) return;
      final next = (controller.offset + (bottom - visibleBottom) + 16).clamp(
        controller.position.minScrollExtent,
        controller.position.maxScrollExtent,
      );
      controller.animateTo(
        next,
        duration: MotionSpec.durationOf(context, MotionSpec.state),
        curve: MotionSpec.decelerate,
      );
    });
  }

  /// 改写输入框内容。输入区自己监听 controller，这里不需要重建整个面板 ——
  /// 每敲一个字就把几十个色块重建一遍，正是之前输入时卡顿的来源。
  void _setHexSilently(String value) {
    _hex.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  String get _identity => courseColorIdentity(widget.course);

  bool get _hasWeek => widget.currentWeek != null;

  /// 此刻卡片上真正显示的颜色：有覆盖用覆盖，否则走当前配色集的槽位映射。
  Color _effectiveColor() {
    final settings = AppScope.of(context).settings;
    final override = resolveCourseColorOverrideValue(
      settings.courseColorOverrides,
      _identity,
      week: widget.currentWeek,
      dayIndex: widget.course.dayIndex,
      startSection: widget.course.startSection,
    );
    if (override != null) return Color(override);
    return courseColorInSet(widget.course.color, settings.activeCourseColorSet);
  }

  Future<void> _apply(Color color) async {
    final settings = AppScope.of(context).settings;
    // 触感反馈先给："已经生效了"这件事必须在手指离开的瞬间就有回应，
    // 等落盘回来再提示会有明显延迟。
    HapticFeedback.selectionClick();
    await settings.setCourseColorOverrideAt(
      identity: _identity,
      scope: _scope,
      colorValue: color.toARGB32(),
      week: widget.currentWeek,
      dayIndex: widget.course.dayIndex,
      startSection: widget.course.startSection,
    );
    _setHexSilently(formatHexColor(color));
    _showFlash('已应用到「${_scope.label}」');
  }

  Future<void> _clear() async {
    final settings = AppScope.of(context).settings;
    await settings.setCourseColorOverrideAt(
      identity: _identity,
      scope: _scope,
      week: widget.currentWeek,
      dayIndex: widget.course.dayIndex,
      startSection: widget.course.startSection,
    );
    _setHexSilently(formatHexColor(_effectiveColor()));
    _showFlash('已恢复配色集默认');
  }

  Future<void> _openPicker(Color initial) async {
    final picked = await showAppColorPicker(
      context,
      initial: initial,
      title: '选择课程颜色',
    );
    if (picked == null || !mounted) return;
    _setHexSilently(formatHexColor(picked));
    await _apply(picked);
  }

  void _toggleHex() {
    final next = !_showHex;
    setState(() => _showHex = next);
    if (!next) {
      _hexFocus.unfocus();
      return;
    }
    // 展开即聚焦：点「自定义」就是想输色值，再让用户点一次输入框是多余动作。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _hexFocus.requestFocus();
      _ensureHexVisible();
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final sets = settings.courseColorSets;
        final activeSetId = settings.activeCourseColorSet.id;
        final overrides = settings.courseColorOverrides;
        final savedHere = scopedCourseColorOverrideValue(
          overrides,
          _identity,
          scope: _scope,
          week: widget.currentWeek,
          dayIndex: widget.course.dayIndex,
          startSection: widget.course.startSection,
        );
        final effective = resolveCourseColorOverrideValue(
          overrides,
          _identity,
          week: widget.currentWeek,
          dayIndex: widget.course.dayIndex,
          startSection: widget.course.startSection,
        );
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _scopeChips(context),
              const SizedBox(height: 6),
              // 配色集列表：每套一行标题，只有展开的那套在下方铺一行色块。
              for (final set in sets)
                _colorSetSection(
                  context,
                  set: set,
                  activeSetId: activeSetId,
                  savedHere: savedHere,
                  effective: effective,
                ),
              const SizedBox(height: 2),
              Row(
                children: [
                  // 应用后短暂显示结果，代替会详情弹层盖住的 SnackBar。
                  if (_flash != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          size: 15,
                          color: AppColors.success(context),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _flash!,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.success(context),
                          ),
                        ),
                      ],
                    ),
                  const Spacer(),
                  if (savedHere != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: AppColors.textSecondary(context),
                      ),
                      onPressed: _clear,
                      child: const Text('恢复默认'),
                    ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: _showHex
                          ? AppColors.accentDeep(context)
                          : AppColors.textSecondary(context),
                    ),
                    onPressed: _toggleHex,
                    icon: Icon(
                      _showHex
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 17,
                    ),
                    label: const Text('自定义', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (_showHex) _hexEditor(context, savedHere, effective),
            ],
          ),
        );
      },
    );
  }

  /// 一套配色的折叠行：标题一行，展开时下方铺一行色块。
  Widget _colorSetSection(
    BuildContext context, {
    required CourseColorSet set,
    required String activeSetId,
    required int? savedHere,
    required int? effective,
  }) {
    final expanded = _expandedSetId == set.id;
    final isActive = set.id == activeSetId;
    // 同一套配色里可能有重复色值，展示时去重，免得一行里出现两个一样的块。
    final swatches = <Color>{...set.colors}.toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(
              () => _expandedSetId = _expandedSetId == set.id ? null : set.id,
            ),
            borderRadius: BorderRadius.circular(7),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: Row(
                children: [
                  Text(
                    set.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive
                          ? AppColors.accentDeep(context)
                          : AppColors.textSecondary(context),
                    ),
                  ),
                  if (isActive) ...[
                    const SizedBox(width: 6),
                    Text(
                      '当前',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accentDeep(
                          context,
                        ).withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    size: 18,
                    color: AppColors.textSecondary(context),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 0, 6),
            child: SizedBox(
              height: 34,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                itemCount: swatches.length,
                // 定宽 + itemExtent：只构建可见的几个，滚动不重建整排。
                itemExtent: 42,
                itemBuilder: (context, index) {
                  final color = swatches[index];
                  return RepaintBoundary(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _CourseColorSwatch(
                        color: color,
                        selected: savedHere == color.toARGB32(),
                        inherited:
                            savedHere == null && effective == color.toARGB32(),
                        onTap: () => _apply(color),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  /// 颜色代码编辑区。
  ///
  /// 单独挂在 controller 上：输入时只重建这一小块，不再顺带把上面那排色块
  /// 重建一遍 —— 那是之前打字发卡的主要原因。
  Widget _hexEditor(BuildContext context, int? savedHere, int? effective) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _hex,
      builder: (context, value, child) =>
          _buildHexEditor(context, savedHere, effective, value.text),
    );
  }

  Widget _buildHexEditor(
    BuildContext context,
    int? savedHere,
    int? effective,
    String text,
  ) {
    final typed = parseHexColor(text);
    final hasInput = text.trim().isNotEmpty;
    final preview = typed ?? _effectiveColor();
    final status = !hasInput
        ? '填 6 位十六进制，或点右侧取色器'
        : typed == null
        ? '格式不对：需要 6 位十六进制，如 A8DADC'
        : savedHere != null
        ? '已按「${_scope.label}」指定'
        : effective != null
        ? '当前沿用上一级指定的颜色'
        : '跟随配色集「${AppScope.of(context).settings.activeCourseColorSet.label}」';

    return Padding(
      // key 挂在这里而不是输入框上：滚动时要的是「预览块 + 输入框 + 提示」
      // 整块都在键盘上方，只抬起输入框的话提示还是会被切掉。
      key: _hexKey,
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 预览块显示的就是「卡片会变成的样子」，深色模式下也是加深后的
              // 那一版，不会选的时候一个色、贴到卡片上又是另一个色。
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.courseCardColor(
                    context,
                    preview,
                    customColorValue: preview.toARGB32(),
                  ),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.divider(context)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _hex,
                  focusNode: _hexFocus,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.4,
                  ),
                  decoration: InputDecoration(
                    labelText: '颜色代码',
                    hintText: 'A8DADC',
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    suffixIcon: IconButton(
                      tooltip: '取色器',
                      onPressed: () => _openPicker(preview),
                      icon: const Icon(Icons.colorize_rounded, size: 18),
                    ),
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F#]')),
                    LengthLimitingTextInputFormatter(7),
                  ],
                  onSubmitted: (_) {
                    if (typed != null) _apply(typed);
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  textStyle: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(fontSize: 13),
                ),
                onPressed: typed == null ? null : () => _apply(typed),
                child: const Text('应用'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            status,
            style: TextStyle(
              fontSize: 11.5,
              color: hasInput && typed == null
                  ? Theme.of(context).colorScheme.error
                  : AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  /// 作用域选择。
  ///
  /// 不用 ChoiceChip：它自带 32 的触控高度、上下各一圈留白，三个摆下来要吃掉
  /// 一整行还多。这里用自绘的小胶囊（约 24 高），把空间留给色块。
  Widget _scopeChips(BuildContext context) {
    final options = <CourseColorScope>[
      CourseColorScope.course,
      if (_hasWeek) CourseColorScope.week,
      if (_hasWeek) CourseColorScope.instance,
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [for (final scope in options) _scopeChip(context, scope)],
    );
  }

  Widget _scopeChip(BuildContext context, CourseColorScope scope) {
    final selected = _scope == scope;
    // 写具体周次和节次，用户能确认自己改的到底是哪一周、哪一节。
    final label = scope == CourseColorScope.week
        ? '第 ${widget.currentWeek} 周'
        : scope == CourseColorScope.course
        ? '这门课'
        : '这一次 §${widget.course.startSection + 1}';
    return Material(
      color: selected
          ? AppColors.accentDeep(context).withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: () {
          setState(() => _scope = scope);
          _setHexSilently(formatHexColor(_effectiveColor()));
        },
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected
                  ? AppColors.accentDeep(context).withValues(alpha: 0.55)
                  : AppColors.divider(context),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.2,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? AppColors.accentDeep(context)
                  : AppColors.textSecondary(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// 快速选色用的方形色块。
class _CourseColorSwatch extends StatelessWidget {
  const _CourseColorSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
    this.inherited = false,
  });

  final Color color;
  final bool selected;

  /// 这一级没设过色，但显示的是上一级（或配色集）给的颜色。
  final bool inherited;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 色块渲染的是「卡片实际会变成的颜色」：深色主题下就是加深后的那一版。
    final surface = AppColors.courseCardColor(
      context,
      color,
      customColorValue: color.toARGB32(),
    );
    final foreground = courseCardInk(surface);
    final hex = formatHexColor(color);
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? '当前颜色 #$hex' : '颜色 #$hex',
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: selected
                    ? AppColors.accentDeep(context)
                    : inherited
                    ? AppColors.accentDeep(context).withValues(alpha: 0.45)
                    : const Color(0x22000000),
                width: selected ? 2.2 : (inherited ? 1.6 : 0.8),
              ),
            ),
            child: selected
                ? Icon(Icons.check_rounded, size: 21, color: foreground)
                : null,
          ),
        ),
      ),
    );
  }
}

/// 叠加在课表上的「同学的课」。
///
/// 刻意做得比自己的课轻：半透明填充 + 细描边 + 昵称角标，一眼能分出
/// 「这是我的课」和「这是他这节有课」。用 [IgnorePointer] 包住，不抢点击和
/// 长按手势——空白处仍然是添加课程的入口。
class _PeerOverlayCard extends StatelessWidget {
  const _PeerOverlayCard({required this.peer});

  final PeerOverlayCourse peer;

  @override
  Widget build(BuildContext context) {
    final accent = HSLColor.fromAHSL(1, peer.hue, 0.55, 0.55).toColor();
    final dark = AppColors.isDark(context);
    final fill = accent.withValues(alpha: dark ? 0.26 : 0.16);
    final textColor = dark
        ? Color.lerp(accent, Colors.white, 0.72)!
        : Color.lerp(accent, const Color(0xFF20182E), 0.58)!;
    return IgnorePointer(
      child: CustomPaint(
        foregroundPainter: _PeerOverlayStripePainter(
          color: accent.withValues(alpha: dark ? 0.16 : 0.10),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: accent.withValues(alpha: 0.75),
              width: 1.2,
            ),
          ),
          child: ClipRect(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    peer.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ),
                Text(
                  peer.owner,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 8.5,
                    height: 1.1,
                    color: textColor.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 同学课表的斜纹叠加层：和我的实心课程卡区分开，重叠时一眼能看出是谁的。
class _PeerOverlayStripePainter extends CustomPainter {
  const _PeerOverlayStripePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final clip = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.save();
    canvas.clipRRect(clip);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    for (var x = -size.height; x < size.width; x += 9) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PeerOverlayStripePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 课表卡片右下角的状态点。
///
/// 实心点表示这门课有未完成待办，空心点表示有未过期的日程。两者都有时并排
/// 显示，间距 2 像素。不写数字：卡片高度常常只有 40 像素，数字会压住课名。
class _CourseTodoDot extends StatelessWidget {
  const _CourseTodoDot({required this.courseKey});

  final String courseKey;

  @override
  Widget build(BuildContext context) {
    final agenda = AppScope.of(context).agenda;
    return ListenableBuilder(
      listenable: agenda,
      builder: (context, child) {
        final todoEntries = [
          for (final entry in agenda.entries)
            if (entry.isTodo && entry.courseKey == courseKey) entry,
        ];
        final totalTodos = todoEntries.length;
        final doneTodos = todoEntries.where((entry) => entry.done).length;
        final pendingTodos = totalTodos - doneTodos;
        final events = agenda.upcomingEventCountForCourse(courseKey);
        if (totalTodos <= 0 && events <= 0) return const SizedBox.shrink();
        // 有逾期未完成待办时，实心点用警示色，优先于普通主题色。
        final accent = agenda.hasOverdueTodoForCourse(courseKey)
            ? Theme.of(context).colorScheme.error
            : AppColors.accentDeep(context);
        final badgeColor = pendingTodos > 0
            ? accent
            : AppColors.textSecondary(context);
        final semanticLabel = [
          if (totalTodos > 0) '待办 $doneTodos/$totalTodos，已完成 $doneTodos 项',
          if (events > 0) '$events 项未过期日程',
        ].join('，');
        return Semantics(
          label: semanticLabel,
          child: IgnorePointer(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (totalTodos > 0)
                  Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$doneTodos/$totalTodos',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 8,
                        height: 1,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                if (totalTodos > 0 && events > 0) const SizedBox(width: 2),
                if (events > 0) _dot(filled: false, accent: accent),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _dot({required bool filled, required Color accent}) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: filled ? accent : Colors.transparent,
        shape: BoxShape.circle,
        border: filled ? null : Border.all(color: accent, width: 1.2),
      ),
    );
  }
}

/// 课程详情里的「本课条目」：归属这门课的待办与日程分区显示。
///
/// 待办在上（可勾选），日程在下（只读，带时间）。分区而不是混排，是因为两者
/// 的可操作性不同：待办要打钩，日程只要看得见。
class _CourseAgendaSection extends StatelessWidget {
  const _CourseAgendaSection({required this.course});

  final CourseBlockData course;

  @override
  Widget build(BuildContext context) {
    final agenda = AppScope.of(context).agenda;
    final key = agendaCourseKeyOf(course);
    return ListenableBuilder(
      listenable: agenda,
      builder: (context, child) {
        final todos = [
          for (final entry in agenda.entries)
            if (entry.isTodo && entry.courseKey == key) entry,
        ];
        final pending = [
          for (final e in todos)
            if (!e.done) e,
        ];
        final done = [
          for (final e in todos)
            if (e.done) e,
        ];
        final events = [
          for (final entry in agenda.entries)
            if (entry.isEvent && entry.courseKey == key) entry,
        ]..sort(AgendaEntry.compareEntries);
        final accent = AppColors.accentDeep(context);
        final secondary = AppColors.textSecondary(context);
        final defaultDate = _defaultDate(context);
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: AppColors.cardSoft(context),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '待办',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  if (pending.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${pending.length} 项未完成',
                      style: TextStyle(fontSize: 12, color: secondary),
                    ),
                  ],
                  const Spacer(),
                  TextButton(
                    key: const ValueKey('course-open-agenda'),
                    onPressed: () => _openAgenda(context, defaultDate),
                    style: TextButton.styleFrom(
                      foregroundColor: secondary,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('查看', style: TextStyle(fontSize: 12.5)),
                  ),
                  TextButton.icon(
                    onPressed: () => _add(context, key, defaultDate),
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('添加', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              if (todos.isEmpty && events.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 2, 8, 4),
                  child: Text(
                    '这门课还没有待办和日程',
                    style: TextStyle(fontSize: 12.5, color: secondary),
                  ),
                )
              else if (todos.isNotEmpty)
                for (final entry in [...pending, ...done])
                  _todoRow(context, entry, agenda)
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 2, 8, 2),
                  child: Text(
                    '没有待办',
                    style: TextStyle(fontSize: 12.5, color: secondary),
                  ),
                ),
              if (events.isNotEmpty) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 6, 8, 2),
                  child: Text(
                    '日程',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
                for (final entry in events) _eventRow(context, entry),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _todoRow(
    BuildContext context,
    AgendaEntry entry,
    AgendaViewModel agenda,
  ) {
    final accent = AppColors.accentDeep(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _edit(context, entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            IconButton(
              tooltip: entry.done ? '标记为未完成' : '标记为已完成',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              iconSize: 19,
              onPressed: () => agenda.toggleDone(entry.id),
              icon: Icon(
                entry.done
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: entry.done ? accent.withValues(alpha: 0.55) : accent,
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Text(
                entry.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: entry.done
                      ? AppColors.textSecondary(context)
                      : AppColors.textPrimary(context),
                  decoration: entry.done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              _dateLabel(entry),
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }

  Widget _eventRow(BuildContext context, AgendaEntry entry) {
    final accent = AppColors.accentDeep(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _edit(context, entry),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 26,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    [
                      _dateLabel(entry),
                      entry.timeLabel,
                      if (entry.location.isNotEmpty) entry.location,
                    ].join('  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _dateLabel(AgendaEntry entry) {
    final date = entry.date;
    if (date == null) return '未安排';
    return '${date.month}/${date.day}';
  }

  DateTime _defaultDate(BuildContext context) {
    final schedule = AppScope.of(context).schedule;
    final agenda = AppScope.of(context).agenda;
    return agendaCourseDateInWeek(
      semesterStartDate: schedule.semesterStartDate,
      selectedWeek: schedule.selectedWeek,
      dayIndex: course.dayIndex,
      wholeSemester: schedule.showWholeSemester,
      today: agenda.today,
    );
  }

  Future<void> _openAgenda(BuildContext context, DateTime date) async {
    final agenda = AppScope.of(context).agenda;
    agenda.selectDate(date);
    await agenda.setViewMode(AgendaViewMode.timeline);
    await agenda_page.loadLibrary();
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => agenda_page.AgendaPage()),
    );
  }

  Future<void> _add(
    BuildContext context,
    String courseKey,
    DateTime defaultDate,
  ) async {
    final agenda = AppScope.of(context).agenda;
    final entry = await pickAgendaCreationEntry(
      context,
      initialKind: AgendaEntryKind.todo,
      defaultDate: defaultDate,
      courseKey: courseKey,
      courseTitle: course.title,
    );
    if (entry == null || !context.mounted) return;
    try {
      await agenda.save(entry);
    } on FormatException {
      // 编辑弹层已经做过校验，这里只兜底，不打断详情面板。
    }
  }

  Future<void> _edit(BuildContext context, AgendaEntry entry) async {
    final agenda = AppScope.of(context).agenda;
    final result = await showAgendaEditor(
      context,
      initial: entry,
      allowDelete: true,
    );
    if (result == null) return;
    if (result.deleted) {
      await agenda.remove(entry.id);
      return;
    }
    final updated = result.entry;
    if (updated == null) return;
    try {
      await agenda.save(updated);
    } on FormatException {
      // 同上。
    }
  }
}
