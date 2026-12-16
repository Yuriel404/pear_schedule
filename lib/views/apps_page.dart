import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/account_navigation.dart';
import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/feature_entries.dart';
import '../app/window_size.dart';
import '../models/app_center_layout.dart';
import '../repositories/settings_repository.dart';
import '../services/external_link_service.dart';
import 'schedule_share_page.dart';
import 'share_code_page.dart';
import 'semester_report_page.dart';
import 'webvpn_page.dart';
import '../app/deferred_navigation.dart';
import '../viewmodels/apps_view_model.dart';
import '../widgets/app_dialog.dart';
import '../widgets/build_info_dialog.dart';
import '../widgets/dorm_energy_consent.dart';
import '../widgets/app_field.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_toast.dart';
import '../widgets/desktop/desktop_panel.dart';
import '../widgets/desktop/desktop_shortcuts_dialog.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/text_fit.dart';
// 下面这些页面只有点进去才用得到，改成 deferred 导入：Web 端 dart2js 会把它们
// 切到独立 chunk，首屏的 main.dart.js 因此少下一块（移动端无 chunk，loadLibrary
// 立即完成，行为不变）。跳转统一走 pushDeferredPage。
//
// 例外：`campus_tools_page` 没有 deferred——`settings_page` 里也直接引用了它，
// 而同一个库不能既被延迟导入又被普通导入，所以它留在主 chunk 里。
import 'background_settings_page.dart' deferred as background_settings_page;
import 'calculator_page.dart' deferred as calculator_page;
import 'campus_tools_page.dart';
import 'classroom_schedule_page.dart' deferred as classroom_schedule_page;
import 'common_links_page.dart' deferred as common_links_page;
import 'course_location_page.dart' deferred as course_location_page;
import 'course_selection_page.dart' deferred as course_selection_page;
import 'custom_courses_page.dart' deferred as custom_courses_page;
import 'agenda_page.dart' deferred as agenda_page;
import 'dorm_energy_page.dart' deferred as dorm_energy_page;
import 'employment_info_page.dart' deferred as employment_info_page;
import 'exams_page.dart' deferred as exams_page;
import 'experiment_page.dart' deferred as experiment_page;
import 'free_classrooms_page.dart' deferred as free_classrooms_page;
import 'ilibrary_page.dart' deferred as ilibrary_page;
import 'lost_found_page.dart' deferred as lost_found_page;
import 'mentor_info_page.dart' deferred as mentor_info_page;
import 'pomodoro_page.dart' deferred as pomodoro_page;
import 'scores_page.dart' deferred as scores_page;
import 'settings_page.dart' deferred as settings_page;
import 'teacher_schedule_page.dart' deferred as teacher_schedule_page;
import 'zxzx_consult_page.dart' deferred as zxzx_consult_page;

class AppsPage extends StatefulWidget {
  const AppsPage({super.key});
  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  late final AppsViewModel viewModel = AppScope.of(context).apps;

  /// 是否处于「编辑」态：显示星标与布局切换，点入口不再跳转而是切换常用。
  bool _editing = false;

  /// 功能搜索关键词。24 个入口平铺时，搜索比“记住第几行”快得多。
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 未登录拦截的统一提示：先关掉上一条再弹，并给一个「去登录」跳转。
  ///
  /// 此前是裸 SnackBar，不带跳转、也不关上一条；连点几个入口就会排队，
  /// 用户也不知道该去哪登录。这里切到「个人」tab（登录页所在 tab）。
  void _showLoginRequired(BuildContext context) {
    AppToast.show(
      context,
      '请先在登录页连接教务系统',
      duration: const Duration(seconds: 4),
      action: SnackBarAction(
        label: '去登录',
        onPressed: () => unawaited(openAccountDestination(context)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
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
        return AppPageBody(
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
                                                AppColors.accentDeep(context),
                                            minimumSize: const Size(0, 36),
                                            tapTargetSize: MaterialTapTargetSize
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
                            _buildLayoutSliver(context, constraints, favorites),
                            if (others.isNotEmpty)
                              _buildSectionHeader(context, '全部'),
                          ],
                          if (others.isNotEmpty)
                            _buildLayoutSliver(context, constraints, others),
                          // 悬浮导航条不占布局空间，列表要自己把底部顶上来，
                          // 否则滚到底时最后一行会被压在胶囊下面。
                          // 用 SliverToBoxAdapter 而不是 SliverPadding：后者没有
                          // 子 sliver 时不会撑出任何高度，底部留白会静默失效。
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
        _buildEditButton(context),
      ],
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
          Text(
            '点星标加入常用，最多 ${SettingsRepository.maxAppCenterFavorites} 个',
            style: TextStyle(fontSize: 12, color: secondary),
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
    List<FeatureEntry> entries,
  ) {
    if (entries.isEmpty) return const SliverToBoxAdapter(child: SizedBox());

    return switch (viewModel.appCenterLayout) {
      AppCenterLayout.card => _buildCardSliver(context, constraints, entries),
      AppCenterLayout.grid => _buildGridSliver(context, constraints, entries),
      AppCenterLayout.list => _buildListSliver(context, entries),
    };
  }

  /// 两列大卡片（升级前的原始观感）。
  Widget _buildCardSliver(
    BuildContext context,
    BoxConstraints constraints,
    List<FeatureEntry> entries,
  ) {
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
        (context, index) => _buildCardTile(context, entries[index]),
        childCount: entries.length,
      ),
    );
  }

  /// 图标网格：一屏能看完所有入口，代价是没有副标题。
  Widget _buildGridSliver(
    BuildContext context,
    BoxConstraints constraints,
    List<FeatureEntry> entries,
  ) {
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
        (context, index) => _buildGridTile(context, entries[index]),
        childCount: entries.length,
      ),
    );
  }

  /// 单列列表：保留每个入口的状态文案。
  Widget _buildListSliver(BuildContext context, List<FeatureEntry> entries) {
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
              _buildListTile(context, entries[index]),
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
                      ),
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
    _handleTap(context, entry.data.label);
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
      case '校园工具':
        return '校园日历与校园地图';
      case '常用链接':
        return '常用链接入口';
      case '就业信息':
        return '招聘会与宣讲会';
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
        if (viewModel.isGraduateAccount) {
          return '研究生暂未接入';
        }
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

  void _handleTap(BuildContext context, String label) {
    // 每次点击只记一条：进入页面记为操作，被拦截则把原因一起记下来，
    // 这样“点了没反应”的反馈能直接从日志里看出来。
    final diagnostics = AppScope.of(context).diagnostics;
    void opened() => diagnostics.addAction('打开 $label');
    void blocked(String reason) =>
        diagnostics.addAction('打开 $label', detail: reason, isError: true);

    // 失物招领与师生服务平台跑在 ehall 上：接口不带 CORS 头、登录态又是
    // ehall 域的 Cookie，浏览器里直连不了（同源代理的白名单也没有放行它们）。
    // Web 端直接把人送到学校官方页面，由那边自己完成 CAS 登录。
    if (kIsWeb) {
      final webUrl = featureWebUrl(label);
      if (webUrl != null) {
        diagnostics.addAction('打开 $label', detail: 'Web 端改为打开官方页面');
        unawaited(() async {
          final ok = await ExternalLinkService().open(Uri.parse(webUrl));
          if (ok) return;
          if (!context.mounted) return;
          AppToast.show(context, '没有打开官方页面，请允许浏览器打开新标签页');
        }());
        return;
      }
    }

    if (label == '成绩学分') {
      if (!viewModel.isLoggedIn && !viewModel.hasScoresCache) {
        blocked('未登录且无缓存，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: scores_page.loadLibrary,
          path: '/scores',
          builder: () => scores_page.ScoresPage(),
        ),
      );
      return;
    }

    if (label == '宿舍电费') {
      // Web 端不提供该功能：江阴接口的跨域预检返回 405，南京侧依赖一卡通会话，
      // 且充值页只接受在支付客户端内打开。这里直接说明，不进入页面，也不展示授权声明。
      if (kIsWeb) {
        blocked('Web 端不支持，已提示');
        unawaited(
          showAppDialog<void>(
            context: context,
            icon: Icons.bolt_outlined,
            title: '宿舍电费',
            content: const Text('宿舍电费需要在手机端使用，网页版暂不提供查询与充值。'),
            actions: [
              AppDialogAction(
                label: '知道了',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        );
        return;
      }
      // 首次进入先展示授权与免责声明：该功能会使用统一身份认证凭据访问一卡通，
      // 并把充值导向外部收款页面。不同意就不进入，其余功能不受影响。
      final rememberedCampus = viewModel.dormEnergyMemo?.campus;
      unawaited(() async {
        final accepted = await ensureDormEnergyDisclaimer(context);
        if (!accepted || !context.mounted) return;
        opened();
        await pushDeferredPage(
          context,
          load: dorm_energy_page.loadLibrary,
          path: '/dorm-energy',
          builder: () =>
              dorm_energy_page.DormEnergyPage(initialCampus: rememberedCampus),
        );
      }());
      return;
    }

    if (label == 'i图书馆') {
      // 图书馆相关的工具收在一个入口下：馆藏查询 + 研讨室预约。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: ilibrary_page.loadLibrary,
          path: '/library',
          builder: () => ilibrary_page.ILibraryPage(),
        ),
      );
      return;
    }

    if (label == '选课情况汇总') {
      // 与成绩学分同一套拦截：需要教务成绩，未登录时只允许看缓存。
      if (!viewModel.isLoggedIn && !viewModel.hasScoresCache) {
        blocked('未登录且无缓存，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: course_selection_page.loadLibrary,
          path: '/course-selection',
          builder: () => course_selection_page.CourseSelectionPage(),
        ),
      );
      return;
    }

    if (label == '课表背景') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: background_settings_page.loadLibrary,
          path: '/schedule-background',
          builder: () => background_settings_page.BackgroundSettingsPage(),
        ),
      );
      return;
    }

    if (label == '自定义课程') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: custom_courses_page.loadLibrary,
          path: '/custom-courses',
          builder: () => custom_courses_page.CustomCoursesPage(),
        ),
      );
      return;
    }

    if (label == '日程') {
      // 日程与待办是纯本地数据，不要求登录，也不受 Web 端跨域限制。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: agenda_page.loadLibrary,
          path: '/agenda',
          builder: () => agenda_page.AgendaPage(),
        ),
      );
      return;
    }

    if (label == '番茄钟') {
      // 纯本地计时，不要求登录，也不受 Web 端跨域限制。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: pomodoro_page.loadLibrary,
          path: '/pomodoro',
          builder: () => pomodoro_page.PomodoroPage(),
        ),
      );
      return;
    }

    if (label == '计算器') {
      // 资源随包发布，运行时不联网；不要求登录，也不受 Web 端跨域限制。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: calculator_page.loadLibrary,
          path: '/calculator',
          builder: () => calculator_page.CalculatorPage(),
        ),
      );
      return;
    }

    if (label == '失物招领') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: lost_found_page.loadLibrary,
          path: '/lost-found',
          builder: () => lost_found_page.LostFoundPage(),
        ),
      );
      return;
    }

    if (label == '师生服务平台') {
      // 与失物招领同为 ehall 旧门户的微应用，需要已登录的统一身份认证会话；
      // 未登录时进页面由页面自己给出提示。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: zxzx_consult_page.loadLibrary,
          path: '/zxzx-consult',
          builder: () => zxzx_consult_page.ZxzxConsultPage(),
        ),
      );
      return;
    }

    if (label == '校园工具') {
      opened();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const CampusToolsPage(),
          settings: const RouteSettings(name: '/campus-tools'),
        ),
      );
      return;
    }

    if (label == '常用链接') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: common_links_page.loadLibrary,
          path: '/common-links',
          builder: () => common_links_page.CommonLinksPage(),
        ),
      );
      return;
    }

    if (label == '就业信息') {
      // 91job 是公开数据，不需要登录，也不受账号类型限制。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: employment_info_page.loadLibrary,
          path: '/employment-info',
          builder: () => employment_info_page.EmploymentInfoPage(),
        ),
      );
      return;
    }

    if (label == '导师信息') {
      // 导师目录是公开页面，不需要登录，也不受账号类型限制。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: mentor_info_page.loadLibrary,
          path: '/mentor-info',
          builder: () => mentor_info_page.MentorInfoPage(),
        ),
      );
      return;
    }

    if (label == '实验系统') {
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: experiment_page.loadLibrary,
          path: '/experiment',
          builder: () => experiment_page.ExperimentPage(),
        ),
      );
      return;
    }

    if (label == '考试安排') {
      if (viewModel.isGraduateAccount) {
        blocked('研究生账号暂未接入');
        AppToast.show(context, '研究生系统暂未接入考试安排');
        return;
      }
      if (!viewModel.isLoggedIn && !viewModel.hasExamsCache) {
        blocked('未登录且无缓存，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: exams_page.loadLibrary,
          path: '/exams',
          builder: () => exams_page.ExamsPage(),
        ),
      );
      return;
    }

    if (label == '设置') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: settings_page.loadLibrary,
          path: '/settings',
          builder: () => settings_page.SettingsPage(),
        ),
      );
      return;
    }

    if (label == '教师课表') {
      // 该功能必须登录才能查（接口要教务会话），但页面本身可以在未登录时打开
      // 并给出提示——这里只是省掉一次必然失败的请求。
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      if (viewModel.isGraduateAccount) {
        blocked('研究生账号暂未接入');
        AppToast.show(context, '研究生系统暂未接入教师课表');
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: teacher_schedule_page.loadLibrary,
          path: '/teacher-schedule',
          builder: () => teacher_schedule_page.TeacherSchedulePage(),
        ),
      );
      return;
    }

    if (label == '课程查询') {
      // 与「教师课表」同一套拦截：两个接口都要已登录的本科教务会话。
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      if (viewModel.isGraduateAccount) {
        blocked('研究生账号暂未接入');
        AppToast.show(context, '研究生系统暂未接入上课地点查询');
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: course_location_page.loadLibrary,
          path: '/course-location',
          builder: () => course_location_page.CourseLocationPage(),
        ),
      );
      return;
    }

    if (label == '教室课表') {
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      if (!viewModel.hasSemesterStartDate) {
        blocked('未设置开学日期，已提示先设置');
        AppToast.show(context, '请先设置开学日期');
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: classroom_schedule_page.loadLibrary,
          path: '/classroom-schedule',
          builder: () => classroom_schedule_page.ClassroomSchedulePage(),
        ),
      );
      return;
    }

    if (label == '课表协作') {
      opened();
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const ScheduleSharePage()),
        ),
      );
      return;
    }

    if (label == '分享码') {
      opened();
      unawaited(
        Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const ShareCodePage())),
      );
      return;
    }

    if (label == 'WebVPN') {
      opened();
      unawaited(
        Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const WebVpnPage())),
      );
      return;
    }

    if (label == '学期报告') {
      // 纯本地计算，用缓存课表也能生成，不要求登录。
      opened();
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SemesterReportPage()),
        ),
      );
      return;
    }

    if (label == '空闲教室') {
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        _showLoginRequired(context);
        return;
      }
      if (!viewModel.hasSemesterStartDate) {
        blocked('未设置开学日期，已提示先设置');
        AppToast.show(context, '请先设置开学日期');
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: free_classrooms_page.loadLibrary,
          path: '/free-classrooms',
          builder: () => free_classrooms_page.FreeClassroomsPage(),
        ),
      );
      return;
    }

    blocked('入口未接入');
    AppToast.show(context, '$label 入口已预留');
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
