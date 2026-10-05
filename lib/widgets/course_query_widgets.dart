import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../viewmodels/course_query_view_model.dart';
import 'detail_row.dart';
import 'text_fit.dart';

/// 「别人的课」两类查询（按教师 / 按课程名）共用的展示件。
///
/// 两个入口是各自独立的页面，但结果的形状完全一样——都是「别人的课落在
/// 哪一周哪一节，我要不要蹭」——所以结果面板、列表项、只读课表、周次筛选
/// 与详情弹窗放在这里共用，避免两边各写一份、日后慢慢跑偏。
///
/// 这里只依赖 [CourseQueryViewModel]（两个页面 ViewModel 的公共基类），
/// 不依赖具体是哪个入口。

/// 顶部提示条：未登录 / 研究生账号时说明「为什么查不了」。
class QueryHintBanner extends StatelessWidget {
  const QueryHintBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.textSecondary(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 空态 / 错误态的统一面板。
class QueryPlaceholderPanel extends StatelessWidget {
  const QueryPlaceholderPanel({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }
}

/// 查询框的通用外观。
InputDecoration querySearchDecoration(
  BuildContext context, {
  required String hintText,
  required bool hasValue,
  VoidCallback? onClear,
}) {
  return InputDecoration(
    prefixIcon: const Icon(Icons.search_rounded),
    hintText: hintText,
    hintStyle: TextStyle(
      fontSize: 14,
      color: AppColors.textSecondary(context),
    ),
    suffixIcon: hasValue && onClear != null
        ? IconButton(icon: const Icon(Icons.close_rounded), onPressed: onClear)
        : null,
    isDense: true,
    filled: true,
    fillColor: AppColors.cardSoft(context),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
  );
}

/// 把当前关键词塞进输入框时保留光标位置，避免每次重建跳到行首。
TextEditingController queryTextController(String text) {
  return TextEditingController(text: text)
    ..selection = TextSelection.collapsed(offset: text.length);
}

/// 结果区：列表 / 课表两种视图，外加本地周次筛选。
///
/// 刻意**不套外层卡片**：内容本身就是一条条圆角卡片（列表条目 / 课表网格），
/// 外面再包一层圆角描边的大框就成了「大框套小框」。这里只留头部的返回 /
/// 周次 / 视图切换，内容直接落在页面底色上——与「常用链接」等列表页一个路子。
///
/// [onBack] 为空表示结果本身就是一个独立页面（返回交给系统返回键 / AppBar），
/// 头部不再显示返回箭头。
class CourseQueryResultPanel extends StatelessWidget {
  const CourseQueryResultPanel({
    super.key,
    required this.viewModel,
    required this.title,
    required this.isLoading,
    required this.errorMessage,
    required this.blocks,
    required this.emptyMessage,
    this.onBack,
    required this.listBuilder,
  });

  final CourseQueryViewModel viewModel;
  final String title;
  final bool isLoading;
  final String? errorMessage;
  final List<CourseBlockData> blocks;
  final String emptyMessage;
  final VoidCallback? onBack;
  final WidgetBuilder listBuilder;

  @override
  Widget build(BuildContext context) {
    final week = viewModel.selectedWeek;
    final subtitle =
        '${week == null ? '全部周次' : '第 $week 周'} · '
        '${viewModel.semesterName ?? '学期未知'}';
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            // 不再有外层卡片的内缩，头部与页面其余内容（搜索框）对齐。
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
            child: Row(
              children: [
                if (onBack != null)
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    tooltip: '返回搜索',
                    onPressed: onBack,
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                CourseQueryWeekFilter(viewModel: viewModel),
                _ViewSwitchButton(viewModel: viewModel),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.divider(context)),
          // 按「可蹭 / 冲突」筛结果。放在头部下面而不是塞进头部图标区：
          // 这样一眼能看出当前筛的是哪一档，头部也不会挤成三个图标。
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in CourseConflictFilter.values)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: viewModel.conflictFilter == option,
                    onSelected: (_) => viewModel.setConflictFilter(option),
                    selectedColor: AppColors.primaryDeep.withValues(
                      alpha: 0.18,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: _buildBody(context)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (isLoading) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.primaryDeep),
      );
    }
    final error = errorMessage;
    if (error != null && error.isNotEmpty) {
      return QueryPlaceholderPanel(message: error);
    }
    if (blocks.isEmpty) {
      return QueryPlaceholderPanel(message: emptyMessage);
    }
    if (!viewModel.showScheduleGrid) {
      return listBuilder(context);
    }
    return Padding(
      // 课表与列表条目同一左边界：都直接贴页面内边距。
      padding: const EdgeInsets.only(top: 8),
      child: ReadOnlyScheduleGrid(
        blocks: blocks,
        highlightedDayIndex: _todayIndex(viewModel),
        onTap: (block) => showCourseQueryDetails(
          context,
          viewModel: viewModel,
          block: block,
        ),
      ),
    );
  }

  /// 只在「正在看当前周」时高亮今天那一列，避免跨周查看时误导。
  int? _todayIndex(CourseQueryViewModel viewModel) {
    final week = viewModel.selectedWeek;
    final current = viewModel.currentWeek;
    if (week == null || current == null || week != current) return null;
    // DateTime.weekday 是 1=周一…7=周日，比 dayIndex 大 1。
    return DateTime.now().weekday - 1;
  }
}

/// 「列表 / 课表」切换按钮。
///
/// 首次进入结果时（[CourseQueryViewModel.viewSwitchHintVisible]）外面套一圈高亮
/// ——与 ChoiceChip 选中态同一套观感——提示这里可以切换；同时 ViewModel 会让
/// 按钮自己变化一次，光有高亮用户未必知道点下去会发生什么。
class _ViewSwitchButton extends StatelessWidget {
  const _ViewSwitchButton({required this.viewModel});

  final CourseQueryViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final highlighted = viewModel.viewSwitchHintVisible;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.primaryDeep.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: IconButton(
        icon: Icon(
          viewModel.showScheduleGrid
              ? Icons.view_list_rounded
              : Icons.grid_on_rounded,
          size: 20,
          color: highlighted ? AppColors.primaryDeep : null,
        ),
        tooltip: viewModel.showScheduleGrid ? '列表视图' : '课表视图',
        onPressed: viewModel.toggleResultView,
      ),
    );
  }
}

/// 周次筛选菜单里代表「全部周次」的哨兵值。
///
/// 不能拿 `null` 当这个菜单值：[PopupMenuButton] 把「选中值为 null」与
/// 「点空白把菜单关掉」看成同一件事，只会回调 `onCanceled`，不会回调
/// `onSelected`（见 Flutter `material/popup_menu.dart` 里的
/// `if (newValue == null)` 分支）。于是「全部周次」会点了毫无反应。
/// 真实周次从 1 开始，用 0 当哨兵不会和任何一周撞车。
const int weekFilterAllValue = 0;

/// 周次筛选的菜单值 → 筛选值：哨兵值 [weekFilterAllValue] 映射回 null
/// （null 表示不过滤，看整个学期）。
int? weekFilterSelection(int menuValue) =>
    menuValue == weekFilterAllValue ? null : menuValue;

/// 周次筛选：默认定位到当前周，也可以看整个学期。
class CourseQueryWeekFilter extends StatelessWidget {
  const CourseQueryWeekFilter({super.key, required this.viewModel});

  final CourseQueryViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: '周次筛选',
      icon: const Icon(Icons.filter_alt_outlined, size: 20),
      onSelected: (value) => viewModel.selectWeek(weekFilterSelection(value)),
      itemBuilder: (context) => [
        const PopupMenuItem<int>(
          value: weekFilterAllValue,
          child: Text('全部周次'),
        ),
        for (var week = 1; week <= CourseQueryViewModel.maxWeek; week++)
          PopupMenuItem<int>(value: week, child: Text('第 $week 周')),
      ],
    );
  }
}

/// 判定某个格子是否与学生本人课表冲突的函数签名。
typedef ConflictLookup =
    CourseBlockData? Function(
      int dayIndex,
      int startSection,
      int sectionCount,
    );

/// 一门课（一个格子）的列表条目，带「可蹭 / 冲突」标记。
class CourseQueryLessonTile extends StatelessWidget {
  const CourseQueryLessonTile({
    super.key,
    required this.title,
    required this.location,
    required this.teacher,
    required this.timeText,
    required this.weeksText,
    required this.extraText,
    required this.hasSlot,
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.conflictLookup,
  });

  final String title;
  final String location;
  final String teacher;
  final String timeText;
  final String weeksText;
  final String? extraText;
  final bool hasSlot;
  final int dayIndex;
  final int startSection;
  final int sectionCount;
  final ConflictLookup conflictLookup;

  @override
  Widget build(BuildContext context) {
    final conflict = hasSlot
        ? conflictLookup(dayIndex, startSection, sectionCount)
        : null;
    // 连时间都解析不出来时不下「可蹭」的结论，宁可不给结论。
    final canAudit = hasSlot && conflict == null;
    // 与结果面板的边框叠在一起会变成"框中框"：这里只留底色，不描边。
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              if (hasSlot)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: canAudit
                        ? AppColors.placeholderTint(context)
                        : AppColors.divider(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    canAudit ? '可蹭' : '冲突',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDeep,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$timeText · $location',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '教师 ${teacher.isEmpty ? '未知' : teacher} · $weeksText',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          if (extraText != null) ...[
            const SizedBox(height: 2),
            Text(
              extraText!,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          if (conflict != null) ...[
            const SizedBox(height: 4),
            Text(
              '与你的「${conflict.title}」时间冲突',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 只读的课表格子视图。
///
/// 刻意不复用主界面的 `ScheduleGrid`：那个组件把课程详情里的「编辑 / 删除 /
/// 本地调整」直接接到学生自己的课表仓库上，用在别人的课上会误改自己的课表。
class ReadOnlyScheduleGrid extends StatelessWidget {
  const ReadOnlyScheduleGrid({
    super.key,
    required this.blocks,
    required this.onTap,
    this.highlightedDayIndex,
  });

  final List<CourseBlockData> blocks;
  final ValueChanged<CourseBlockData> onTap;
  final int? highlightedDayIndex;

  static const double _headerHeight = 32.0;

  /// 手机上要把 14 行挤进一屏会看不清字，给一个最小行高让它纵向滚动。
  static const double _minRowHeight = 44.0;

  @override
  Widget build(BuildContext context) {
    final dayCount = scheduleDays.length;
    final rowCount = scheduleTimes.length;
    final dividerColor = AppColors.divider(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final timeColumnWidth = math.min(
          width,
          (width * 0.09).clamp(30.0, 38.0),
        );
        final columnWidth = (width - timeColumnWidth) / dayCount;
        final rowHeight = math.max(
          _minRowHeight,
          (constraints.maxHeight - _headerHeight) / rowCount,
        );
        final totalHeight = _headerHeight + rowHeight * rowCount;
        final sectionUnits = <double>[
          for (final time in scheduleTimes) time == '网课' ? 1.6 : 1.0,
        ];
        final totalUnits = sectionUnits.fold<double>(
          0.0,
          (sum, value) => sum + value,
        );
        final unitHeight = (totalHeight - _headerHeight) / totalUnits;

        double topOf(int section) {
          var units = 0.0;
          for (var index = 0; index < section && index < rowCount; index++) {
            units += sectionUnits[index];
          }
          return _headerHeight + units * unitHeight;
        }

        double heightOf(int section, int count) {
          var units = 0.0;
          final end = (section + count).clamp(0, rowCount);
          for (var index = section; index < end; index++) {
            units += sectionUnits[index];
          }
          return units * unitHeight;
        }

        return Container(
          decoration: BoxDecoration(
            color: AppColors.scheduleGridBackground(context),
            borderRadius: BorderRadius.circular(14),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: SizedBox(
              width: width,
              height: totalHeight,
              child: Stack(
                children: [
                  for (var index = 0; index <= dayCount; index++)
                    Positioned(
                      left: timeColumnWidth + index * columnWidth,
                      top: 0,
                      bottom: 0,
                      child: Container(width: 0.5, color: dividerColor),
                    ),
                  for (var index = 0; index <= rowCount; index++)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: index == rowCount ? totalHeight : topOf(index),
                      child: Container(height: 0.5, color: dividerColor),
                    ),
                  if (highlightedDayIndex != null)
                    Positioned(
                      left:
                          timeColumnWidth + highlightedDayIndex! * columnWidth,
                      top: 0,
                      width: columnWidth,
                      height: totalHeight,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.isDark(context)
                                ? const Color(0x223E8ED0)
                                : const Color(0x509A8AE6),
                          ),
                        ),
                      ),
                    ),
                  for (var index = 0; index < dayCount; index++)
                    Positioned(
                      left: timeColumnWidth + index * columnWidth,
                      top: 0,
                      width: columnWidth,
                      height: _headerHeight,
                      child: Center(
                        child: Text(
                          scheduleDays[index],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: highlightedDayIndex == index
                                ? AppColors.primaryDeep
                                : AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                    ),
                  for (var index = 0; index < rowCount; index++)
                    Positioned(
                      left: 0,
                      top: topOf(index),
                      width: timeColumnWidth,
                      height: heightOf(index, 1),
                      child: Center(
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                    ),
                  for (final block in blocks)
                    Positioned(
                      left: timeColumnWidth + block.dayIndex * columnWidth + 2.5,
                      top: topOf(block.startSection) + 2.5,
                      width: columnWidth - 5,
                      height:
                          heightOf(block.startSection, block.sectionCount) - 5,
                      child: _ReadOnlyCourseCard(
                        block: block,
                        onTap: () => onTap(block),
                      ),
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

/// 只读课表里的一门课（一个格子）。
///
/// 文本行数**复用主课表那套「先量后画」**（`text_fit`）：先量出文本在真实宽度下
/// 需要几行，再按格子可用高度分配（课程名保底 1 行、教室优先、富余各加一行
/// 缓冲）。不再有「课程名最多 3 行、教室固定 1 行」这类写死的上限——那正是
/// 空间够也省略、地点永远不换行的根源。
class _ReadOnlyCourseCard extends StatelessWidget {
  const _ReadOnlyCourseCard({required this.block, required this.onTap});

  final CourseBlockData block;
  final VoidCallback onTap;

  /// 课程名与上课地点之间的间距；对齐主课表 `locationGap` 的量级。
  static const double _locationGap = 2.0;

  @override
  Widget build(BuildContext context) {
    final titleStyle = TextStyle(
      fontSize: 11,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: AppColors.textPrimary(context),
    );
    // 与主课表的「教室行」同一套三级让步：字号永不缩小 → 有富余高度就折行 →
    // 折行仍放不下才省略（见 `ScheduleGrid._buildMetaLine`）。
    final locationStyle = TextStyle(
      fontSize: 10,
      height: 1.25,
      fontWeight: FontWeight.w500,
      color: AppColors.textSecondary(context),
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        // 只用一层色块 + 圆角，不再给卡片描边：卡片外面已经有一层结果面板
        // 的边框，两层描边叠在一起会看成"框中框"。
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.courseCardColor(context, block.color),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scaler = MediaQuery.textScalerOf(context);
              final titleLineHeight = measureLineHeight(
                style: titleStyle,
                textScaler: scaler,
              );
              final locationLineHeight = measureLineHeight(
                style: locationStyle,
                textScaler: scaler,
              );
              // 扣掉卡片内边距（左右各 5、上下各 4）后才是文本真正能用的空间。
              final textWidth = constraints.maxWidth - 10;
              final availableHeight = constraints.maxHeight - 8;
              final hasLocation = block.location.trim().isNotEmpty;
              final neededTitleLines = measureNeededLines(
                text: block.title,
                style: titleStyle,
                maxWidth: textWidth,
                textScaler: scaler,
              );
              final neededLocationLines = hasLocation
                  ? measureNeededLines(
                      text: block.location,
                      style: locationStyle,
                      maxWidth: textWidth,
                      textScaler: scaler,
                    )
                  : 0;
              final allocation = allocateLines(
                availableHeight: availableHeight,
                titleLineHeight: titleLineHeight,
                subLineHeight: locationLineHeight,
                neededTitleLines: neededTitleLines,
                neededSubLines: neededLocationLines,
                gap: _locationGap,
                hasSub: hasLocation,
              );
              final title = Text(
                block.title,
                // 行数由「文本实际需要」与「格子能装下多少」共同决定：空间够时
                // 不再被 3 行截断。
                maxLines: allocation.titleLines,
                // 与主课表一致：超出部分硬截断而不是打省略号——
                // 「…」自己要占掉一个多字的宽度，截断能把这点宽度还给正文。
                overflow: TextOverflow.clip,
                style: titleStyle,
              );
              // 极端矮格子（连一行都放不下）：只画课程名并裁剪，避免露出半截。
              if (availableHeight < titleLineHeight) {
                return ClipRect(child: title);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(child: title),
                  if (allocation.subLines > 0) ...[
                    const SizedBox(height: _locationGap),
                    Text(
                      block.location,
                      // 教室同样能折行：行数由可用高度分配，不再写死 1 行。
                      maxLines: allocation.subLines,
                      overflow: TextOverflow.ellipsis,
                      style: locationStyle,
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 课程详情 + 蹭课比对结论（与学生本人课表本地比对，零额外请求）。
void showCourseQueryDetails(
  BuildContext context, {
  required CourseQueryViewModel viewModel,
  required CourseBlockData block,
}) {
  final conflict = viewModel.conflictingOwnCourse(
    dayIndex: block.dayIndex,
    startSection: block.startSection,
    sectionCount: block.sectionCount,
    weeks: block.activeWeeks,
  );
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        decoration: BoxDecoration(
          color: AppColors.card(sheetContext),
          borderRadius: BorderRadius.circular(26),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: AppColors.divider(sheetContext),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  block.title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(sheetContext),
                  ),
                ),
                const SizedBox(height: 10),
                DetailRow(
                  label: '上课时间',
                  value:
                      '${scheduleDays[block.dayIndex]}  '
                      '${sectionRangeLabel(block.startSection, block.sectionCount)}',
                ),
                DetailRow(label: '上课地点', value: block.location),
                DetailRow(label: '授课教师', value: block.teacher),
                // 蹭课时「这门课是哪个班的」很有用（合班课能看到自己班在不在）。
                if (block.className.isNotEmpty)
                  DetailRow(label: '上课班级', value: block.className),
                DetailRow(
                  label: '上课周次',
                  value: formatWeeksLabel(block.activeWeeks),
                ),
                if (block.courseCode.isNotEmpty)
                  DetailRow(label: '课程编号', value: block.courseCode),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.cardSoft(sheetContext),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    conflict == null
                        ? '与你本人的课表不冲突，可以去蹭'
                        : '与你的「${conflict.title}」时间冲突',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(sheetContext),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 节次文案：`sectionRangeLabel(7, 3)` → `第 8-10 节`。
String sectionRangeLabel(int startSection, int sectionCount) {
  final start = startSection + 1;
  final end = startSection + sectionCount;
  return start == end ? '第 $start 节' : '第 $start-$end 节';
}

/// 周次文案：`[4,5,7,8]` → `第 4-5、7-8 周`。
String formatWeeksLabel(List<int> weeks) {
  if (weeks.isEmpty) return '教务未提供周次信息';
  final sorted = [...weeks]..sort();
  final parts = <String>[];
  var start = sorted.first;
  var previous = sorted.first;
  for (final week in sorted.skip(1)) {
    if (week == previous + 1) {
      previous = week;
      continue;
    }
    parts.add(start == previous ? '$start' : '$start-$previous');
    start = week;
    previous = week;
  }
  parts.add(start == previous ? '$start' : '$start-$previous');
  return '第 ${parts.join('、')} 周';
}
