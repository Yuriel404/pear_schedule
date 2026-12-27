import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/feature_entries.dart';
import '../app/feature_launcher.dart';
import '../app/window_size.dart';
import '../models/app_center_layout.dart';
import '../models/exam_score_carousel_item.dart';
import '../repositories/feature_guide_store.dart';
import '../repositories/jwc_notices_repository.dart';
import '../repositories/settings_repository.dart';
import '../viewmodels/apps_view_model.dart';
import '../widgets/app_field.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_toast.dart';
import '../widgets/build_info_dialog.dart';
import '../widgets/desktop/desktop_panel.dart';
import '../widgets/desktop/desktop_shortcuts_dialog.dart';
import '../widgets/desktop/sidebar_app_picker.dart';
import '../widgets/exam_score_carousel.dart';
import '../widgets/exam_score_notice_dialog.dart';
import '../widgets/feature_guide_overlay.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/text_fit.dart';

class AppsPage extends StatefulWidget {
  const AppsPage({super.key});
  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  late final AppsViewModel viewModel = AppScope.of(context).apps;
  late final JwcNoticesRepository _jwcNotices = AppScope.of(context).jwcNotices;

  /// 是否处于「编辑」态：显示星标与布局切换，点入口不再跳转而是切换常用。
  bool _editing = false;

  /// 功能搜索关键词。24 个入口平铺时，搜索比“记住第几行”快得多。
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// 轮播里的新增考试 / 新增成绩。为空时整条不显示。
  List<ExamScoreCarouselItem> _carouselItems = const [];

  /// 最近一次算出轮播条目时所属学号，用来把「已展示」登记到同一学号下。
  String _carouselOwner = '';

  /// 第几次求值请求：只接受最新一次的结果，避免并发写入互相覆盖。
  int _carouselRequest = 0;

  /// 用户点过某条后，这一轮先把它留在轮播里（弱化显示）；只有明确点
  /// 「关闭」或离开页面后才完全消失。记录的是已经点过、但还没移除的 key。
  final Set<String> _carouselVisitedKeys = <String>{};

  /// 轮播的「关闭」按钮写入偏好后，本地立即隐藏，不等偏好回读。
  bool _carouselHiddenLocally = false;

  /// 用户主动要求显示提醒条后，这一轮锁定常驻：主题切换、页面返回、数据
  /// 重算时都不能把提醒条再收起来。离开应用中心页面（dispose）才失效。
  /// 这样「显示提醒条」是一次明确、可预期的动作，而不是依赖内存态碰运气。
  bool _carouselPinned = false;

  /// 缓存的依赖作用域：dispose 时不能再通过 context 查找祖先。
  AppDependencies? _cachedScope;

  /// 首次引导：`null` 未检查，`true` 正在展示。
  bool? _showLongPressGuide;
  final GlobalKey _firstEntryGuideKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // 进入应用中心时后台检查一次教务通知，让“教务通知”入口在用户打开页面前
    // 也能显示新通知角标；检查失败静默，不影响应用中心其他功能。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_jwcNotices.checkForNewIfStale());
      unawaited(_loadCarousel());
      unawaited(_maybeShowLongPressGuide());
    });
    // 后台同步、手动刷新或登录态变化都会让考试 / 成绩数据更新，轮播跟着重算。
    final scope = AppScope.of(context);
    _cachedScope = scope;
    scope.exams.addListener(_handleCarouselDataChanged);
    scope.scores.addListener(_handleCarouselDataChanged);
    scope.account.addListener(_handleCarouselDataChanged);
    scope.settings.addListener(_handleCarouselDataChanged);
  }

  Future<void> _maybeShowLongPressGuide() async {
    if (!mounted) return;
    final guides = AppScope.of(context).featureGuides;
    final seen = await guides.hasSeen(FeatureGuideStore.appsLongPress);
    if (!mounted) return;
    if (seen) {
      if (_showLongPressGuide != false) {
        setState(() => _showLongPressGuide = false);
      }
      return;
    }
    setState(() => _showLongPressGuide = true);
  }

  Future<void> _finishLongPressGuide() async {
    final guides = AppScope.of(context).featureGuides;
    await guides.markSeen(FeatureGuideStore.appsLongPress);
    if (!mounted) return;
    setState(() => _showLongPressGuide = false);
  }

  void _handleCarouselDataChanged() {
    unawaited(_loadCarousel());
  }

  /// 计算应用中心顶部轮播：本次同步相对上次新增的考试安排与成绩。
  ///
  /// 与弹窗提醒各存各的「已展示」记录（见 [ExamScoreAlertService]），弹窗关掉
  /// 不会吞掉轮播内容。首次进入只建立基线，不把历史数据整包当新增。
  Future<void> _loadCarousel() async {
    if (!mounted) return;
    final request = ++_carouselRequest;
    final scope = AppScope.of(context);
    if (!viewModel.isLoggedIn) {
      if (_carouselItems.isNotEmpty) {
        setState(() => _carouselItems = const []);
      }
      return;
    }
    final studentId = scope.account.lastLoginStudentId ?? '';
    final items = <ExamScoreCarouselItem>[];
    try {
      final newExams = await scope.alerts.newExamsForCarousel(
        scope.exams.exams,
        studentId: studentId,
      );
      for (final exam in newExams) {
        items.add(ExamScoreCarouselItem.fromExam(exam));
      }
      final newScores = await scope.alerts.newScoresForCarousel(
        scope.scores.scores,
        studentId: studentId,
      );
      for (final score in newScores) {
        items.add(ExamScoreCarouselItem.fromScore(score));
      }
    } catch (_) {
      // 轮播只是锦上添花，读存档失败时保持安静。
      return;
    }
    if (!mounted || request != _carouselRequest) return;
    if (items.isEmpty) {
      // 没有待展示的新增（可能刚被点开登记过，或弹窗已消费）：清掉轮播条，
      // 不留下已读内容。例外：用户刚点过「显示提醒条」，本地有置顶的已读
      // 条目，重算不能把它们吞掉，否则一换主题/一刷新就消失。
      if (!_carouselPinned && _carouselItems.isNotEmpty) {
        setState(() => _carouselItems = const []);
      }
      return;
    }
    // 换号时清掉上一个账号的本地状态：新账号的关闭偏好是独立存的，
    // 不能因为上一个账号点过关掉就不给新账号看；置顶状态也只属于旧账号。
    final accountChanged = _carouselOwner != studentId;
    if (accountChanged) {
      _carouselVisitedKeys.clear();
      _carouselHiddenLocally = false;
      _carouselPinned = false;
    }
    _carouselOwner = studentId;
    setState(() {
      // 展示新内容时，之前点过的条目已经由存档记录为已展示，不再重复标记。
      _carouselVisitedKeys.removeWhere(
        (key) => !items.any((item) => item.key == key),
      );
      _carouselItems = items;
    });
  }

  /// 轮播里某条已经完整展示过：登记为已展示，但先留在当前轮播队列里，
  /// 这一轮翻看完再离开页面时就不会再出现。
  Future<void> _handleCarouselShown(ExamScoreCarouselItem item) async {
    if (!mounted) return;
    final scope = AppScope.of(context);
    if (item.isExam) {
      await scope.alerts.markCarouselExamsShown(
        item.exams,
        studentId: _carouselOwner,
      );
    } else {
      await scope.alerts.markCarouselScoresShown(
        item.scores,
        studentId: _carouselOwner,
      );
    }
  }

  /// 点了轮播里的某条：弹出完整信息（考试时间地点座位 / 成绩全部字段），
  /// 看完可在弹窗里选择进入对应列表页。仍登记为已展示并弱化保留这一条。
  Future<void> _handleCarouselTap(ExamScoreCarouselItem item) async {
    final scope = AppScope.of(context);
    if (item.isExam) {
      await scope.alerts.markCarouselExamsShown(
        item.exams,
        studentId: _carouselOwner,
      );
    } else {
      await scope.alerts.markCarouselScoresShown(
        item.scores,
        studentId: _carouselOwner,
      );
    }
    if (!mounted) return;
    setState(() => _carouselVisitedKeys.add(item.key));
    await _showCarouselItemDetail(item);
  }

  /// 弹出单条提醒的完整详情；弹窗里可继续跳转考试安排 / 成绩学分页。
  Future<void> _showCarouselItemDetail(ExamScoreCarouselItem item) async {
    final scope = AppScope.of(context);
    final target = featureEntries
        .where((entry) => entry.id == (item.isExam ? 'exams' : 'scores'))
        .firstOrNull;
    final teacher = item.isExam && item.exams.isNotEmpty
        ? scope.exams.teacherOf(item.exams.first)
        : null;
    await showExamScoreNoticeDetail(
      context,
      item,
      teacher: teacher,
      targetLabel: item.isExam ? '查看考试安排' : '查看成绩',
      onOpenTarget: target == null
          ? null
          : () {
              if (!mounted) return;
              openFeatureEntry(context, target);
            },
    );
  }

  /// 计算「已读」提醒：轮播里展示过、后来被登记为已展示的考试与成绩。
  Future<List<ExamScoreCarouselItem>> _loadReviewedCarouselItems() async {
    if (!mounted) return const [];
    final scope = AppScope.of(context);
    if (!viewModel.isLoggedIn) return const [];
    final studentId = scope.account.lastLoginStudentId ?? '';
    try {
      final reviewed = await scope.alerts.reviewedForCarousel(
        scope.exams.exams,
        scope.scores.scores,
        studentId: studentId,
      );
      final items = <ExamScoreCarouselItem>[];
      for (final exam in reviewed.exams) {
        items.add(ExamScoreCarouselItem.fromExam(exam));
      }
      for (final score in reviewed.scores) {
        items.add(ExamScoreCarouselItem.fromScore(score));
      }
      return items;
    } catch (_) {
      return const [];
    }
  }

  /// 打开「考试与成绩提醒」面板：未读 + 已读都在这里，可手动刷新。
  Future<void> _openNoticePanel() async {
    final reviewed = await _loadReviewedCarouselItems();
    if (!mounted) return;
    final settings = AppScope.of(context).settings;
    await showExamScoreNoticePanel(
      context,
      unread: _carouselItems,
      reviewed: reviewed,
      carouselDismissed: settings.examScoreCarouselDismissed,
      onRefresh: _refreshCarouselFromServer,
      onOpenItem: (item) => unawaited(_showCarouselItemDetail(item)),
      onShowCarousel: () => unawaited(_showCarouselAgain()),
    );
  }

  /// 主动刷新：重新拉取考试与成绩，再重算轮播。
  Future<void> _refreshCarouselFromServer() async {
    final scope = AppScope.of(context);
    await scope.session.refreshExamsAndScoresQuietly();
    if (!mounted) return;
    await _loadCarousel();
  }

  /// 轮播被关闭后，允许用户再次主动显示提醒条。
  ///
  /// 恢复时把「已读」条目也一起放进轮播：它们不再算新增（不会再自动出现），
  /// 但既然用户主动要求重新显示，就该能看到之前提醒过的内容。
  Future<void> _showCarouselAgain() async {
    final settings = AppScope.of(context).settings;
    await settings.setExamScoreCarouselDismissed(false);
    final reviewed = await _loadReviewedCarouselItems();
    if (!mounted) return;
    final merged = <ExamScoreCarouselItem>[..._carouselItems];
    final keys = {for (final item in merged) item.key};
    for (final item in reviewed) {
      if (keys.add(item.key)) merged.add(item);
    }
    setState(() {
      _carouselHiddenLocally = false;
      _carouselPinned = true;
      if (merged.isNotEmpty) _carouselItems = merged;
      _carouselVisitedKeys.addAll([for (final item in reviewed) item.key]);
    });
    if (merged.isEmpty) await _loadCarousel();
  }

  /// 点轮播右侧的关闭按钮：整条收起，并写入偏好，之后不再出现。
  Future<void> _dismissCarousel() async {
    final settings = AppScope.of(context).settings;
    setState(() {
      _carouselHiddenLocally = true;
      _carouselPinned = false;
    });
    await settings.setExamScoreCarouselDismissed(true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    final scope = _cachedScope;
    scope?.exams.removeListener(_handleCarouselDataChanged);
    scope?.scores.removeListener(_handleCarouselDataChanged);
    scope?.account.removeListener(_handleCarouselDataChanged);
    scope?.settings.removeListener(_handleCarouselDataChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([viewModel, _jwcNotices]),
      builder: (context, child) {
        // 功能清单在 feature_entries.dart 里维护：加功能不用改这个文件。
        final visibleEntries = [
          for (final entry in featureEntries)
            if (isFeatureVisible(
              entry,
              isGraduate: viewModel.isGraduateAccount,
            ))
              entry,
        ];
        final query = _query.trim();
        final filteredEntries = query.isEmpty
            ? visibleEntries
            : [
                for (final entry in visibleEntries)
                  if (entry.data.label.contains(query)) entry,
              ];
        // 「常用」按存档顺序排在前面，其余保持清单里的固有顺序。
        // 存档里认不出的 id（功能被删掉、研究生账号看不到的入口）直接跳过。
        final favorites = <FeatureEntry>[];
        final favoriteIds = <String>{};
        for (final id in viewModel.appCenterFavorites) {
          for (final entry in filteredEntries) {
            if (entry.id == id) {
              favorites.add(entry);
              favoriteIds.add(id);
              break;
            }
          }
        }
        final others = [
          for (final entry in filteredEntries)
            if (!favoriteIds.contains(entry.id)) entry,
        ];

        // 桌面宽窗：搜索收进标题行，页面加宽到 1120，标题旁补一句这一页
        // 是做什么的。窄窗口仍保持原来的单列标题 + 搜索框，不对移动端做改动。
        final wide = WindowWidth.of(
          MediaQuery.sizeOf(context).width,
        ).replacesHeaderWithToolbar;
        final settings = AppScope.of(context).settings;
        final showDesktopGuide =
            wide && !_editing && !settings.desktopGuideDismissed;
        // 轮播是否显示：有内容、用户没点关闭、也没在本地先隐藏。
        // 用户主动置顶提醒条后，只受本地关闭与内容是否存在约束。
        final showCarousel = _carouselItems.isNotEmpty &&
            !_carouselHiddenLocally &&
            (_carouselPinned || !settings.examScoreCarouselDismissed);
        return Stack(
          children: [
            AppPageBody(
              maxWidth: wide ? 1120 : 920,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? 28 : 20,
                  wide ? 22 : 20,
                  wide ? 28 : 20,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(context, wide: wide),
                    if (_editing) _buildEditToolbar(context),
                    if (!wide && !_editing) _buildSearchField(context),
                    if (showDesktopGuide) ...[
                      const SizedBox(height: 12),
                      _buildDesktopGuide(context),
                    ],
                    if (showCarousel) ...[
                      SizedBox(height: wide ? 14 : 10),
                      ExamScoreCarousel(
                        items: _carouselItems,
                        visitedKeys: _carouselVisitedKeys,
                        onTapItem: (item) =>
                            unawaited(_handleCarouselTap(item)),
                        onShown: (item) =>
                            unawaited(_handleCarouselShown(item)),
                        onDismiss: () => unawaited(_dismissCarousel()),
                      ),
                    ],
                    SizedBox(height: wide ? 14 : 10),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return CustomScrollView(
                            slivers: [
                              if (filteredEntries.isEmpty)
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 48),
                                    child: Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            '没有匹配「${_query.trim()}」的功能',
                                            style: AppType.secondary.copyWith(
                                              color: AppColors.textSecondary(
                                                context,
                                              ),
                                            ),
                                          ),
                                          if (query.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            TextButton.icon(
                                              onPressed: _clearSearch,
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                size: 16,
                                              ),
                                              label: const Text('清除搜索'),
                                              style: TextButton.styleFrom(
                                                foregroundColor:
                                                    AppColors.accentDeep(
                                                      context,
                                                    ),
                                                minimumSize: const Size(0, 36),
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (favorites.isNotEmpty) ...[
                                _buildSectionHeader(context, '常用'),
                                _buildLayoutSliver(
                                  context,
                                  constraints,
                                  favorites,
                                  attachGuideKey: true,
                                ),
                                if (others.isNotEmpty)
                                  _buildSectionHeader(context, '全部'),
                              ],
                              if (others.isNotEmpty)
                                _buildLayoutSliver(
                                  context,
                                  constraints,
                                  others,
                                  attachGuideKey: favorites.isEmpty,
                                ),
                              SliverToBoxAdapter(
                                child: SizedBox(
                                  height: floatingNavBarInset(context) + 16,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showLongPressGuide == true)
              Positioned.fill(
                child: FeatureGuideOverlay(
                  // 根页面打开了 extendBody，底部胶囊导航条浮在内容之上；
                  // 卡片底部按导航条遮挡高度抬高，避免被自己的 navbar 盖住。
                  bottomObstruction: floatingNavBarCoverHeight(context),
                  steps: [
                    FeatureGuideStep(
                      targetKey: _firstEntryGuideKey,
                      title: '长按功能卡片',
                      description: '进入编辑模式，可给常用功能点星标，或切换应用中心的显示方式。',
                    ),
                  ],
                  onFinished: () => unawaited(_finishLongPressGuide()),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, {bool wide = false}) {
    if (wide) {
      return DesktopPageHeader(
        title: '应用中心',
        subtitle: '常用服务与全部校园入口',
        trailing: [
          if (!_editing)
            SizedBox(
              width: 260,
              child: _buildSearchField(context, topPadding: 0),
            ),
          _buildNoticeButton(context),
          _buildEditButton(context),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            '应用中心',
            style: AppType.display.copyWith(
              color: AppColors.textPrimary(context),
            ),
          ),
        ),
        _buildNoticeButton(context),
        _buildEditButton(context),
      ],
    );
  }

  /// 「提醒」入口：轮播被关闭或已读之后，仍能从这里主动查看全部提醒。
  Widget _buildNoticeButton(BuildContext context) {
    if (_editing) return const SizedBox(width: 4);
    return IconButton(
      tooltip: '考试与成绩提醒',
      onPressed: () => unawaited(_openNoticePanel()),
      icon: Icon(
        Icons.notifications_none_rounded,
        color: AppColors.textSecondary(context),
      ),
      visualDensity: VisualDensity.compact,
    );
  }

  /// 桌面端非阻塞引导：用一张可收起的卡片教三个最常用的桌面操作。
  ///
  /// 不在首次启动时强行弹教程：调研里多数主动打开教程的用户会直接跳过，
  /// 反而拉长进入应用的路径。这里采用「用户可控的小清单」：贴在使用场景
  /// （应用中心）里，不遮挡任何入口，看过可收起并永久记住。
  Widget _buildDesktopGuide(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    return DesktopPanel(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.accentTint(context),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.keyboard_alt_outlined, size: 18, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '桌面快捷操作',
                  style: TextStyle(
                    color: primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    style: TextStyle(color: secondary, fontSize: 11.5),
                    children: [
                      TextSpan(
                        text: 'Ctrl K',
                        style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(text: ' 搜索与命令  ·  '),
                      TextSpan(
                        text: '1-4',
                        style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(text: ' 切换模块  ·  '),
                      TextSpan(
                        text: '双击课程',
                        style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(text: ' 看详情  ·  右键课程打开菜单'),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => unawaited(showDesktopShortcutsDialog(context)),
            style: TextButton.styleFrom(
              foregroundColor: accent,
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('查看快捷键'),
          ),
          IconButton(
            tooltip: '收起，不再显示',
            onPressed: _dismissDesktopGuide,
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            color: secondary,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Future<void> _dismissDesktopGuide() async {
    final settings = AppScope.of(context).settings;
    await settings.setDesktopGuideDismissed(true);
    if (!mounted) return;
    setState(() {});
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  Widget _buildEditButton(BuildContext context) {
    return TextButton(
      onPressed: () => setState(() => _editing = !_editing),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.accentDeep(context),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        _editing ? '完成' : '编辑',
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    );
  }

  /// 功能搜索：24 个入口平铺时，按名称过滤比让用户记行号更可靠。
  ///
  /// 编辑态不显示：编辑时每张卡右上角多出星标，搜索框会和星标抢注意力，
  /// 也容易误触；退出编辑再搜。桌面宽窗把它收进标题行，不再另占一行高度。
  Widget _buildSearchField(BuildContext context, {double topPadding = 8}) {
    return Padding(
      padding: EdgeInsets.only(top: topPadding),
      child: AppTextField(
        controller: _searchController,
        hintText: '搜索功能',
        prefixIcon: Icons.search_rounded,
        textInputAction: TextInputAction.search,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        onChanged: (value) => setState(() => _query = value),
      ),
    );
  }

  /// 编辑态的工具条：布局三选一 + 星标说明。
  ///
  /// 布局切换放在这里而不是只放设置里：不设强制默认的话，大多数人根本不会
  /// 去设置里翻，入口要在页面上摸得到才算「可选」。
  Widget _buildEditToolbar(BuildContext context) {
    final layout = viewModel.appCenterLayout;
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('布局', style: TextStyle(fontSize: 13, color: secondary)),
              for (final option in AppCenterLayout.values)
                ChoiceChip(
                  label: Text(option.label),
                  selected: option == layout,
                  onSelected: (_) => viewModel.setAppCenterLayout(option),
                  selectedColor: AppColors.accent(
                    context,
                  ).withValues(alpha: 0.18),
                  labelStyle: TextStyle(
                    fontSize: 13,
                    color: AppColors.textPrimary(context),
                  ),
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '点星标加入常用，最多 ${SettingsRepository.maxAppCenterFavorites} 个',
                style: TextStyle(fontSize: 12, color: secondary),
              ),
              if (WindowWidth.of(
                MediaQuery.sizeOf(context).width,
              ).usesSideNavigation)
                TextButton.icon(
                  onPressed: () => unawaited(showSidebarAppPicker(context)),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accentDeep(context),
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.widgets_outlined, size: 16),
                  label: const Text('侧边栏应用'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 10),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }

  Widget _buildLayoutSliver(
    BuildContext context,
    BoxConstraints constraints,
    List<FeatureEntry> entries, {
    bool attachGuideKey = false,
  }) {
    if (entries.isEmpty) return const SliverToBoxAdapter(child: SizedBox());

    return switch (viewModel.appCenterLayout) {
      AppCenterLayout.card => _buildCardSliver(
        context,
        constraints,
        entries,
        attachGuideKey: attachGuideKey,
      ),
      AppCenterLayout.grid => _buildGridSliver(
        context,
        constraints,
        entries,
        attachGuideKey: attachGuideKey,
      ),
      AppCenterLayout.list => _buildListSliver(
        context,
        entries,
        attachGuideKey: attachGuideKey,
      ),
    };
  }

  /// 两列大卡片（升级前的原始观感）。
  Widget _buildCardSliver(
    BuildContext context,
    BoxConstraints constraints,
    List<FeatureEntry> entries, {
    bool attachGuideKey = false,
  }) {
    final maxExtent = constraints.maxWidth >= 1100
        ? 250.0
        : constraints.maxWidth >= 760
        ? 230.0
        : 220.0;
    final estimatedCount = constraints.maxWidth < 520
        ? 2
        : math.max(2, ((constraints.maxWidth + 16) / (maxExtent + 16)).floor());
    // 卡片观感上按固定比例长；但文字需要更多高度时必须让位给文字。
    // 手机档从 1.04 收到 1.12：实测一屏只能看到 8 个入口，而内容只占卡片高度的
    // 四成，收一点比例能让首屏多露出半排卡片。
    final preferredAspectRatio = constraints.maxWidth >= 760 ? 1.4 : 1.12;
    const crossAxisSpacing = 16.0;
    final tileWidth =
        (constraints.maxWidth - crossAxisSpacing * (estimatedCount - 1)) /
        estimatedCount;
    final tileHeight = math.max(
      tileWidth / preferredAspectRatio,
      _cardContentMinHeight(context, cards: entries, tileWidth: tileWidth),
    );

    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: estimatedCount,
        mainAxisSpacing: 16,
        crossAxisSpacing: crossAxisSpacing,
        mainAxisExtent: tileHeight,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final tile = _buildCardTile(context, entries[index]);
          return attachGuideKey && index == 0
              ? KeyedSubtree(key: _firstEntryGuideKey, child: tile)
              : tile;
        },
        childCount: entries.length,
      ),
    );
  }

  /// 图标网格：一屏能看完所有入口，代价是没有副标题。
  Widget _buildGridSliver(
    BuildContext context,
    BoxConstraints constraints,
    List<FeatureEntry> entries, {
    bool attachGuideKey = false,
  }) {
    final columnCount = constraints.maxWidth >= 1000
        ? 7
        : constraints.maxWidth >= 760
        ? 6
        : constraints.maxWidth >= 520
        ? 5
        : 4;
    final cellWidth = constraints.maxWidth / columnCount;
    final labelStyle = _gridLabelStyle(context);
    final scaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final lineHeight = measureLineHeight(
      style: labelStyle,
      textScaler: scaler,
      textDirection: textDirection,
    );
    var labelHeight = lineHeight;
    for (final entry in entries) {
      final lines = measureNeededLines(
        text: entry.data.label,
        style: labelStyle,
        maxWidth: cellWidth - 8,
        textScaler: scaler,
        textDirection: textDirection,
      ).clamp(1, _gridLabelMaxLines);
      labelHeight = math.max(labelHeight, lines * lineHeight);
    }
    final extent =
        _gridTilePadding * 2 +
        _gridIconExtent +
        _gridIconLabelGap +
        labelHeight;

    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columnCount,
        mainAxisSpacing: 6,
        crossAxisSpacing: 4,
        mainAxisExtent: extent,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final tile = _buildGridTile(context, entries[index]);
          return attachGuideKey && index == 0
              ? KeyedSubtree(key: _firstEntryGuideKey, child: tile)
              : tile;
        },
        childCount: entries.length,
      ),
    );
  }

  /// 单列列表：保留每个入口的状态文案。
  Widget _buildListSliver(
    BuildContext context,
    List<FeatureEntry> entries, {
    bool attachGuideKey = false,
  }) {
    return SliverToBoxAdapter(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          children: [
            for (var index = 0; index < entries.length; index++) ...[
              if (index > 0)
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 62,
                  color: AppColors.divider(context),
                ),
              attachGuideKey && index == 0
                  ? KeyedSubtree(
                      key: _firstEntryGuideKey,
                      child: _buildListTile(context, entries[index]),
                    )
                  : _buildListTile(context, entries[index]),
            ],
          ],
        ),
      ),
    );
  }

  /// 卡片副标题：固定占满预留的两行高度。
  ///
  /// 卡片是「图标在上、文字贴底」的结构，标题位置由副标题行数决定：不同卡
  /// 副标题一行 / 两行混排时，同一排卡片的标题会上下错开（实测约 18dp）。
  /// 这里按实测行高把副标题区钉成两行高，同排标题于是落在同一条基线上；
  /// 高度与 [_cardContentMinHeight] 里的预留一致，卡片不会因此变高。
  Widget _buildCardSubtitle(BuildContext context, String label, Color color) {
    final style = TextStyle(fontSize: 13, color: color);
    final lineHeight = measureLineHeight(
      style: DefaultTextStyle.of(context).style.merge(style),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    );
    return SizedBox(
      height: lineHeight * _maxCardSubtitleLines,
      child: Align(
        alignment: Alignment.topLeft,
        child: Text(
          _subtitle(label),
          maxLines: _maxCardSubtitleLines,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    );
  }

  Widget _buildCardTile(BuildContext context, FeatureEntry entry) {
    final card = entry.data;
    final titleColor = AppColors.textPrimary(context);
    final subtitleColor = AppColors.textSecondary(context);
    final badge = _buildEntryBadge(context, entry);
    return Semantics(
      button: true,
      label: '${card.label}，${_subtitle(card.label)}',
      hint: _editing ? '点击切换常用' : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.card),
          onTap: () => _handleEntryTap(entry),
          onLongPress: () => _handleEntryLongPress(entry),
          child: Container(
            padding: const EdgeInsets.all(_cardPadding),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: _cardIconExtent,
                          height: _cardIconExtent,
                          decoration: BoxDecoration(
                            color: AppColors.appIconBackground(context),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Icon(
                            card.icon,
                            color: AppColors.appIconForeground(context),
                          ),
                        ),
                        if (badge != null)
                          Positioned(right: -6, top: -6, child: badge),
                      ],
                    ),
                    const Spacer(),
                    if (_editing) _buildStar(context, entry),
                  ],
                ),
                const Spacer(),
                Text(
                  card.label,
                  maxLines: _maxCardLabelLines,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: _cardTextGap),
                _buildCardSubtitle(context, card.label, subtitleColor),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGridTile(BuildContext context, FeatureEntry entry) {
    final badge = _buildEntryBadge(context, entry);
    return Semantics(
      button: true,
      label: '${entry.data.label}，${_subtitle(entry.data.label)}',
      hint: _editing ? '点击切换常用' : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _handleEntryTap(entry),
          onLongPress: () => _handleEntryLongPress(entry),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: _gridTilePadding,
              horizontal: 2,
            ),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: _gridIconExtent,
                      height: _gridIconExtent,
                      decoration: BoxDecoration(
                        color: AppColors.appIconBackground(context),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        entry.data.icon,
                        size: 24,
                        color: AppColors.appIconForeground(context),
                      ),
                    ),
                    if (_editing)
                      Positioned(
                        right: -6,
                        top: -5,
                        child: _buildStar(context, entry, size: 18),
                      )
                    else if (badge != null)
                      Positioned(right: -6, top: -6, child: badge),
                  ],
                ),
                const SizedBox(height: _gridIconLabelGap),
                Text(
                  entry.data.label,
                  textAlign: TextAlign.center,
                  maxLines: _gridLabelMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: _gridLabelStyle(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildListTile(BuildContext context, FeatureEntry entry) {
    final subtitleColor = AppColors.textSecondary(context);
    final badge = _buildEntryBadge(context, entry);
    return Semantics(
      button: true,
      label: '${entry.data.label}，${_subtitle(entry.data.label)}',
      hint: _editing ? '点击切换常用' : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _handleEntryTap(entry),
          onLongPress: () => _handleEntryLongPress(entry),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: _listIconExtent,
                      height: _listIconExtent,
                      decoration: BoxDecoration(
                        color: AppColors.appIconBackground(context),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        entry.data.icon,
                        size: 20,
                        color: AppColors.appIconForeground(context),
                      ),
                    ),
                    if (badge != null)
                      Positioned(right: -6, top: -6, child: badge),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.data.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _subtitle(entry.data.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: subtitleColor),
                      ),
                    ],
                  ),
                ),
                if (_editing)
                  _buildStar(context, entry)
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: subtitleColor.withValues(alpha: 0.6),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _buildEntryBadge(BuildContext context, FeatureEntry entry) {
    if (_editing || entry.id != 'jwc-notices') return null;
    final count = _jwcNotices.unreadCount;
    if (count <= 0) return null;
    return _AppsEntryBadge(count: count);
  }

  Widget _buildStar(
    BuildContext context,
    FeatureEntry entry, {
    double size = 22,
  }) {
    final active = viewModel.isAppCenterFavorite(entry.id);
    return Icon(
      active ? Icons.star_rounded : Icons.star_outline_rounded,
      size: size,
      color: active
          ? AppColors.accentDeep(context)
          : AppColors.textSecondary(context).withValues(alpha: 0.5),
    );
  }

  TextStyle _gridLabelStyle(BuildContext context) => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    height: 1.2,
    color: AppColors.textPrimary(context),
  );

  void _handleEntryTap(FeatureEntry entry) {
    // 编辑态下点击即切换「常用」，不跳转——这是这个模式唯一的目的。
    if (_editing) {
      _toggleFavorite(entry);
      return;
    }
    openFeatureEntry(context, entry);
  }

  Future<void> _toggleFavorite(FeatureEntry entry) async {
    final ok = await viewModel.toggleAppCenterFavorite(entry.id);
    if (ok || !mounted) return;
    AppToast.show(
      context,
      '常用已满 ${SettingsRepository.maxAppCenterFavorites} 个',
    );
  }

  void _handleEntryLongPress(FeatureEntry entry) {
    if (_editing) return;
    // 长按「设置」查构建信息是既有的隐藏入口，优先级高于「长按进编辑」，
    // 否则这个入口会被新交互吃掉，等于悄悄删了个功能。
    if (entry.id == 'settings') {
      _showBuildInfo(context);
      return;
    }
    setState(() => _editing = true);
  }

  String _subtitle(String label) {
    switch (label) {
      case '成绩学分':
        return viewModel.scores.isEmpty
            ? '登录后按学期查看成绩'
            : viewModel.isLoggedIn
            ? '已同步 ${viewModel.scores.length} 条'
            : '缓存 ${viewModel.scores.length} 条';
      case '教学评价':
        return viewModel.isLoggedIn ? '查看评教任务与一键评教' : '登录后可用';
      case '选课情况汇总':
        return viewModel.isLoggedIn ? '按课程性质汇总已修课程' : '登录后可用';
      case '课表背景':
        return viewModel.hasScheduleBackground ? '已设置背景图片' : '自定义背景';
      case '自定义课程':
        return viewModel.customCourses.isEmpty
            ? '添加本地课程'
            : '已添加 ${viewModel.customCourses.length} 门';
      case '日程':
        final pending = AppScope.of(context).agenda.unfinishedTodoCount;
        return pending == 0 ? '日程与待办' : '还有 $pending 项待办';
      case '番茄钟':
        return '专注与休息交替计时';
      case '计算器':
        return '原机面板科学计算器';
      case '地图校历':
        return '校园日历与校园地图';
      case '常用链接':
        return '常用链接入口';
      case '就业信息':
        return '招聘会与宣讲会';
      case '教务通知':
        final unread = _jwcNotices.unreadCount;
        return unread > 0 ? '有 $unread 条新通知' : '教师通知、学生通知与学院动态';
      case '导师信息':
        return '研究生导师目录';
      case 'WebVPN':
        return '校外访问校内资源';
      case '课表协作':
        return '和同学互换课表，找共同空闲';
      case '分享码':
        return '导入 WakeUp 口令或生成本站分享码';
      case 'i图书馆':
        return '馆藏查询与研讨室预约';
      case '宿舍电费':
        return viewModel.dormEnergyCardDescription;
      case '失物招领':
        return '看看最近丢了什么、捡到什么';
      case '师生服务平台':
        return '向部门提问，查常见问题';
      case '实验系统':
        return '查看实验教学安排';
      case '考试安排':
        return viewModel.exams.isEmpty
            ? '查看考试安排'
            : viewModel.isLoggedIn
            ? '已同步 ${viewModel.exams.length} 场'
            : '缓存 ${viewModel.exams.length} 场';
      case '空闲教室':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        if (!viewModel.hasSemesterStartDate) {
          return '设置开学日期后可用';
        }
        return '空闲教室查询';
      case '教室课表':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        if (!viewModel.hasSemesterStartDate) {
          return '设置开学日期后可用';
        }
        return '查看教室正在上什么课';
      case '教师课表':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        return '按教师姓名查其课表';
      case '学期报告':
        return '看看这学期的难度与数据';
      case '课程查询':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        return '查询课程上课时间和地点';
      case '设置':
        return '常用设置';
      default:
        return '功能入口预留';
    }
  }

  /// 卡片内容所需的最小高度：图标固定，文字按实测算行（含系统字体缩放）。
  ///
  /// 取「最长的那张卡」来定高度，卡片于是跟着变高，而不是把文字挤出卡片底部。
  /// 与 [text_fit] 处理课表卡片同一个思路：先量后画。
  double _cardContentMinHeight(
    BuildContext context, {
    required List<FeatureEntry> cards,
    required double tileWidth,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    // 与卡片里 Text 的真实字体对齐：Text 会把 style 合并到 DefaultTextStyle 上。
    final baseStyle = DefaultTextStyle.of(context).style;
    final labelStyle = baseStyle.merge(
      const TextStyle(fontWeight: FontWeight.w700),
    );
    final subtitleStyle = baseStyle.merge(const TextStyle(fontSize: 13));
    final labelLineHeight = measureLineHeight(
      style: labelStyle,
      textScaler: scaler,
      textDirection: textDirection,
    );
    final subtitleLineHeight = measureLineHeight(
      style: subtitleStyle,
      textScaler: scaler,
      textDirection: textDirection,
    );
    final textWidth = tileWidth - _cardPadding * 2;
    var maxTextHeight = 0.0;
    for (final card in cards) {
      final label = card.data.label;
      final labelLines = measureNeededLines(
        text: label,
        style: labelStyle,
        maxWidth: textWidth,
        textScaler: scaler,
        textDirection: textDirection,
      ).clamp(1, _maxCardLabelLines);
      final subtitleLines = measureNeededLines(
        text: _subtitle(label),
        style: subtitleStyle,
        maxWidth: textWidth,
        textScaler: scaler,
        textDirection: textDirection,
      ).clamp(1, _maxCardSubtitleLines);
      maxTextHeight = math.max(
        maxTextHeight,
        labelLines * labelLineHeight +
            _cardTextGap +
            subtitleLines * subtitleLineHeight,
      );
    }
    return _cardPadding * 2 +
        _cardIconExtent +
        _cardIconTextGap +
        maxTextHeight;
  }

  /// 长按「设置」卡片的隐藏入口：展示本机安装版本的构建信息。
  Future<void> _showBuildInfo(BuildContext context) async {
    final scope = AppScope.of(context);
    scope.diagnostics.addAction('长按「设置」', detail: '查看构建信息');
    final info = await scope.buildInfo.load();
    if (!context.mounted) return;
    await showBuildInfoDialog(context, info);
  }
}

/// 卡片内边距，与卡片 `Container` 的 padding 共用同一个值。
const double _cardPadding = 16;

/// 卡片图标块的边长。
const double _cardIconExtent = 46;

/// 图标与文字块之间至少留出的空隙。
const double _cardIconTextGap = 6;

/// 卡片标题与副标题之间的间距。
const double _cardTextGap = 6;

/// 标题最多显示几行。
const int _maxCardLabelLines = 2;

/// 副标题最多显示几行。
///
/// 行数上限是兜底：宽度与字体缩放都在正常范围内时，卡片会自己变高把文字放下；
/// 只有到了极端字号才会用省略号收场，任何情况下都不让文字溢出卡片。
const int _maxCardSubtitleLines = 2;

/// 图标网格：单个格子的上下留白。
const double _gridTilePadding = 6;

/// 图标网格：图标块的边长。
const double _gridIconExtent = 48;

/// 图标网格：图标与标题之间的间距。
const double _gridIconLabelGap = 8;

/// 图标网格：标题最多显示几行（「选课情况汇总」这类六字名要两行才放得下）。
const int _gridLabelMaxLines = 2;

/// 列表布局：小图标的边长。
const double _listIconExtent = 36;

/// 应用中心图标角标：显示教务通知未读新通知数量。
class _AppsEntryBadge extends StatelessWidget {
  const _AppsEntryBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.accentDeep(context),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: AppColors.card(context), width: 1.5),
        ),
        child: Text(
          label,
          style: AppType.micro.copyWith(
            color: Colors.white,
            height: 1,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
