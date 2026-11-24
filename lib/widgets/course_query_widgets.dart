import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../models/course_color_preference.dart';
import '../models/course_color_override.dart';
import '../viewmodels/course_query_view_model.dart';
import 'course_code_link.dart';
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

/// 查询页默认态 / 空态的引导卡。
///
/// 与 [QueryPlaceholderPanel] 的区别：那个只是「一句居中灰字」，用于**错误**
/// 这类不需要引导的场合；这里带上语义图标、说明与可点示例，用在「还没查」
/// 或「查了但没有」这两种需要告诉用户下一步怎么走的地方。
///
/// 刻意把示例做成可点：[suggestions] 非空时必须给 [onSuggestionTap]，
/// 点一下即填入并直接发起查询，省掉手打。
class QueryEmptyState extends StatelessWidget {
  const QueryEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.suggestions = const <String>[],
    this.onSuggestionTap,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? description;
  final List<String> suggestions;
  final ValueChanged<String>? onSuggestionTap;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final description = this.description;
    final actionLabel = this.actionLabel;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.placeholderTint(context),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 22, color: AppColors.accentDeep(context)),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              description,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final suggestion in suggestions)
                  Material(
                    color: AppColors.placeholderTint(context),
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      onTap: onSuggestionTap == null
                          ? null
                          : () => onSuggestionTap!(suggestion),
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        child: Text(
                          suggestion,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accentDeep(context),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (actionLabel != null && actionLabel.isNotEmpty) ...[
            const SizedBox(height: 10),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accentDeep(context),
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(actionLabel, style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        ],
      ),
    );
  }
}

/// 查询框的通用外观。
///
/// 描边不能省：填充色 `cardSoft` 与页面底色 `#F8F4FF` 几乎同色（白卡上也只有
/// 2% 差异），只靠填充的话这个框看不见，用户会觉得「输入框没样式」。
InputDecoration querySearchDecoration(
  BuildContext context, {
  required String hintText,
  required bool hasValue,
  VoidCallback? onClear,
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: AppColors.divider(context)),
  );
  return InputDecoration(
    prefixIcon: const Icon(Icons.search_rounded),
    hintText: hintText,
    hintStyle: TextStyle(fontSize: 14, color: AppColors.textSecondary(context)),
    suffixIcon: hasValue && onClear != null
        ? IconButton(icon: const Icon(Icons.close_rounded), onPressed: onClear)
        : null,
    isDense: true,
    filled: true,
    fillColor: AppColors.cardSoft(context),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: border,
    enabledBorder: border,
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
        '${week == null ? '全部周次' : '第 $week 周'}  '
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
                    selectedColor: AppColors.accentDeep(
                      context,
                    ).withValues(alpha: 0.18),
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
        child: CircularProgressIndicator(color: AppColors.accentDeep(context)),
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
        onTap: (block) =>
            showCourseQueryDetails(context, viewModel: viewModel, block: block),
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
            ? AppColors.accentDeep(context).withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: IconButton(
        icon: Icon(
          viewModel.showScheduleGrid
              ? Icons.view_list_rounded
              : Icons.grid_on_rounded,
          size: 20,
          color: highlighted ? AppColors.accentDeep(context) : null,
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
    CourseBlockData? Function(int dayIndex, int startSection, int sectionCount);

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
    this.courseCode = '',
    this.onTap,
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
  final String courseCode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final conflict = hasSlot
        ? conflictLookup(dayIndex, startSection, sectionCount)
        : null;
    // 连时间都解析不出来时不下「可蹭」的结论，宁可不给结论。
    final canAudit = hasSlot && conflict == null;
    // 与结果面板的边框叠在一起会变成"框中框"：这里只留底色，不描边。
    final radius = BorderRadius.circular(16);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.cardSoft(context),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(12),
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
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accentDeep(context),
                          ),
                        ),
                      ),
                  ],
                ),
                if (courseCode.isNotEmpty || title.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  CourseCodeLink(
                    courseCode: courseCode,
                    courseName: title,
                    compact: true,
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  '$timeText  $location',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '教师 ${teacher.isEmpty ? '未知' : teacher}  $weeksText',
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
          ),
        ),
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
    this.headerDates,
  });

  final List<CourseBlockData> blocks;
  final ValueChanged<CourseBlockData> onTap;
  final int? highlightedDayIndex;

  /// 表头第二行的月/日（`10/27`），长度需与 [scheduleDays] 一致。
  ///
  /// 主课表的表头就是「一 / 10/27」两行，这里对齐同一套。
  final List<String>? headerDates;

  static const double _headerHeight = 44.0;

  /// 手机上要把 14 行挤进一屏会看不清字，给一个最小行高让它纵向滚动。
  static const double _minRowHeight = 44.0;

  /// 行高的硬下限里给节次序号留的上下留白（各一份）。
  static const double _rowLabelPadding = 4.0;

  /// 没有课的行最多压到基准行高的这个比例。
  ///
  /// 空行本来就没有内容，压扁不影响读课表，省下的高度让给有课的行；留一半
  /// 是为了还看得出「这一节是空的」，不至于挤成一条线。
  static const double _emptyRowScale = 0.5;

  /// 格子四周的缝隙（上下左右各留一份）。
  static const double blockInset = 2.5;

  /// 课程卡片的内边距；行高计算要按同一个数扣，否则"算出来的高度"和
  /// "画出来的高度"会对不上。
  static const double cardPaddingH = 5.0;
  static const double cardPaddingV = 4.0;

  /// 课程卡片左右内边距的下限：课程名「只差一点点」就换行时，内边距会从
  /// [cardPaddingH] 临时收窄到这里，把那一个字挤回当前行（见 `fitCardTextWidth`）。
  /// 上下内边距不参与这种收缩——课表的高度本来就紧张，不该再被文字挤掉。
  static const double minCardPaddingH = 2.0;

  /// 课程名与上课地点之间的间距。
  static const double locationGap = 2.0;

  /// 课程名样式；行高测量与卡片渲染共用，见 [requiredBlockHeight]。
  ///
  /// 行距与主课表一致地放宽（空白 = 行高 - 1，0.2→0.3）：课程名折行时行与行
  /// 贴太近很难扫读。这份样式只有一处定义，量高度和画文字都用它，所以不存在
  /// "算够了画不下"的分叉。
  static TextStyle titleStyleOf(BuildContext context) => TextStyle(
    fontSize: 11,
    height: 1.3,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary(context),
  );

  /// 上课地点样式，规则同 [titleStyleOf]。
  static TextStyle locationStyleOf(BuildContext context) => TextStyle(
    fontSize: 10,
    height: 1.25,
    fontWeight: FontWeight.w500,
    color: AppColors.textSecondary(context),
  );

  /// 卡片第三行（上下课时间）样式。
  static TextStyle sectionStyleOf(BuildContext context) => TextStyle(
    fontSize: 9.5,
    height: 1.2,
    fontWeight: FontWeight.w500,
    color: AppColors.textSecondary(context),
  );

  /// 卡片上的上下课时间，例如 `10:40-12:15`。
  ///
  /// 与主课表同一套口径：起始节的开课时间到结束节的结束时间；节次越界时
  /// 夹到时间表末尾，取不到就返回空串（不画这一行）。
  static String sectionTimeTextOf(CourseBlockData block) {
    if (scheduleTimes.isEmpty || scheduleEndTimes.isEmpty) return '';
    final startIndex = block.startSection.clamp(0, scheduleTimes.length - 1);
    final endIndex = (block.startSection + block.sectionCount - 1).clamp(
      0,
      scheduleEndTimes.length - 1,
    );
    final start = scheduleTimes[startIndex];
    final end = scheduleEndTimes[endIndex];
    if (start.isEmpty || end.isEmpty) return '';
    return '$start-$end';
  }

  /// 左侧时间列的节次序号样式。
  static TextStyle sectionLabelStyleOf(BuildContext context) => TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: AppColors.textSecondary(context),
  );

  /// 一个格子**完整显示**课程名与上课地点所需要的高度（含卡片内边距）。
  ///
  /// 整张课表本来就是可以滚动的，所以行高按需要长高、把字显示全，而不是把
  /// 课程名压成两行加省略号。
  static double requiredBlockHeight({
    required CourseBlockData block,
    required double textWidth,
    required TextStyle titleStyle,
    required TextStyle locationStyle,
    required TextStyle sectionStyle,
    required TextScaler scaler,
  }) {
    final titleLineHeight = measureLineHeight(
      style: titleStyle,
      textScaler: scaler,
    );
    final titleLines = measureNeededLines(
      text: block.title,
      style: titleStyle,
      maxWidth: textWidth,
      textScaler: scaler,
    );
    final hasLocation = block.location.trim().isNotEmpty;
    final locationLines = hasLocation
        ? measureNeededLines(
            text: block.location,
            style: locationStyle,
            maxWidth: textWidth,
            textScaler: scaler,
          )
        : 0;
    final locationLineHeight = measureLineHeight(
      style: locationStyle,
      textScaler: scaler,
    );
    final sectionLineHeight = measureLineHeight(
      style: sectionStyle,
      textScaler: scaler,
    );
    return cardPaddingV * 2 +
        titleLines * titleLineHeight +
        (hasLocation ? locationGap + locationLines * locationLineHeight : 0.0) +
        (sectionTimeTextOf(block).isEmpty
            ? 0.0
            : locationGap + sectionLineHeight);
  }

  @override
  Widget build(BuildContext context) {
    final dayCount = scheduleDays.length;
    final rowCount = scheduleTimes.length;
    final dividerColor = AppColors.divider(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // 左列要放得下两位数的节次序号，窄了会被裁掉。
        final timeColumnWidth = math.min(
          width,
          (width * 0.11).clamp(34.0, 44.0),
        );
        final columnWidth = (width - timeColumnWidth) / dayCount;
        // 基准行高：一屏放得下就均分，放不下就用最小行高、整张表纵向滚动。
        final baseRowHeight = math.max(
          _minRowHeight,
          (constraints.maxHeight - _headerHeight) / rowCount,
        );
        // 每行需要多高：由覆盖这一行的课程决定（跨多节的课把需求摊到每一行）。
        final scaler = MediaQuery.textScalerOf(context);
        final titleStyle = titleStyleOf(context);
        final locationStyle = locationStyleOf(context);
        final sectionStyle = sectionStyleOf(context);
        final cardWidth = columnWidth - blockInset * 2;
        final neededHeights = List<double>.filled(rowCount, 0.0);
        for (final block in blocks) {
          // 逐卡片算左右内边距：课程名「只差一点点」就换行的那张卡会把边距收
          // 一点，文本宽度随之变宽。渲染侧（_ReadOnlyCourseCard）用同一个算法
          // 得到同一个宽度，两边不会"算一行、画两行"。
          final textFit = fitCardTextWidth(
            cardWidth: cardWidth,
            basePaddingH: cardPaddingH,
            minPaddingH: minCardPaddingH,
            texts: [
              FittedText(text: block.title, style: titleStyle),
              if (block.location.trim().isNotEmpty)
                FittedText(text: block.location, style: locationStyle),
            ],
            textScaler: scaler,
          );
          final required = requiredBlockHeight(
            block: block,
            textWidth: textFit.textWidth,
            titleStyle: titleStyle,
            locationStyle: locationStyle,
            sectionStyle: sectionStyle,
            scaler: scaler,
          );
          final perRow = required / block.sectionCount;
          for (
            var index = block.startSection;
            index < block.startSection + block.sectionCount && index < rowCount;
            index++
          ) {
            if (perRow > neededHeights[index]) {
              neededHeights[index] = perRow;
            }
          }
        }
        // 行再压也不能把左侧的节次序号挤没：至少留出行号文本的高度，再加一点留白。
        final minReadableRowHeight =
            measureLineHeight(
              style: sectionLabelStyleOf(context),
              textScaler: scaler,
            ) +
            _rowLabelPadding * 2;
        final rowHeights = <double>[
          for (var index = 0; index < rowCount; index++)
            math.max(
              math.max(
                // 有课的行至少是基准行高（「网课」那一行按老规矩高一些），
                // 不够就把行拉高到内容需要的高度；没课的行压到一半——
                // 但压完若放不下节次序号，就以「放得下」为准（只会更高，不会更矮）。
                baseRowHeight *
                    (scheduleTimes[index] == '网课' ? 1.6 : 1.0) *
                    (neededHeights[index] > 0 ? 1.0 : _emptyRowScale),
                neededHeights[index],
              ),
              minReadableRowHeight,
            ),
        ];
        // 压完若比可用空间矮，把富余的高度摊回每一行：网格背景必须铺满整块
        // 可用区域，否则底部会空出一条，看着像"课表少了一截"。
        // 高度无界时（被塞进别的滚动容器）不做填充，按内容高度来。
        if (constraints.hasBoundedHeight) {
          final availableForRows = constraints.maxHeight - _headerHeight;
          var rowsHeight = rowHeights.fold<double>(
            0.0,
            (sum, value) => sum + value,
          );
          if (rowsHeight < availableForRows && rowCount > 0) {
            final extra = (availableForRows - rowsHeight) / rowCount;
            for (var index = 0; index < rowCount; index++) {
              rowHeights[index] += extra;
            }
          }
        }

        final rowTops = <double>[];
        var cursor = _headerHeight;
        for (final height in rowHeights) {
          rowTops.add(cursor);
          cursor += height;
        }
        // 比可用空间高就交给 SingleChildScrollView 上下滚动，不再往回压。
        final totalHeight = cursor;

        double topOf(int section) =>
            section < rowCount ? rowTops[section] : totalHeight;

        double heightOf(int section, int count) {
          final end = (section + count).clamp(0, rowCount);
          var total = 0.0;
          for (var index = section; index < end; index++) {
            total += rowHeights[index];
          }
          return total;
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
                            color: AppColors.accentDeep(context).withValues(
                              alpha: AppColors.isDark(context) ? 0.13 : 0.31,
                            ),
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
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // 与主课表一致：手机宽度下列头只留「一/二/三」，
                            // 不加「周」字，省下的宽度给日期。
                            Text(
                              scheduleDays[index].replaceFirst('周', ''),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: highlightedDayIndex == index
                                    ? AppColors.accentDeep(context)
                                    : AppColors.textPrimary(context),
                              ),
                            ),
                            if (headerDates != null &&
                                headerDates!.length == dayCount) ...[
                              const SizedBox(height: 1),
                              Text(
                                headerDates![index],
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary(context),
                                ),
                              ),
                            ],
                          ],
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
                          style: sectionLabelStyleOf(
                            context,
                          ).copyWith(color: AppColors.textPrimary(context)),
                        ),
                      ),
                    ),
                  for (final block in blocks)
                    Positioned(
                      left:
                          timeColumnWidth +
                          block.dayIndex * columnWidth +
                          blockInset,
                      top: topOf(block.startSection) + blockInset,
                      width: columnWidth - blockInset * 2,
                      height:
                          heightOf(block.startSection, block.sectionCount) -
                          blockInset * 2,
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

  @override
  Widget build(BuildContext context) {
    // 样式与内边距都取网格上的那一份：行高是按这些数算出来的，
    // 卡片再按另一套数画，就会出现"算够了却还是被截断"。
    final titleStyle = ReadOnlyScheduleGrid.titleStyleOf(context);
    // 与主课表的「教室行」同一套三级让步：字号永不缩小 → 有富余高度就折行 →
    // 折行仍放不下才省略（见 `ScheduleGrid._buildMetaLine`）。
    final locationStyle = ReadOnlyScheduleGrid.locationStyleOf(context);
    final settings = AppScope.of(context).settings;
    final colorIdentity = courseColorIdentity(block);
    final customColorValue = resolveCourseColorOverrideValue(
      settings.courseColorOverrides,
      colorIdentity,
      dayIndex: block.dayIndex,
      startSection: block.startSection,
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        // 查询课表更密集：用底色和细描边区分卡片，不再叠阴影，避免相邻
        // 卡片之间出现被格子裁断的灰色硬边。
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.courseCardColor(
              context,
              block.color,
              colorSet: settings.activeCourseColorSet,
              customColorValue: customColorValue,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.isDark(context)
                  ? const Color(0x3AFFFFFF)
                  : const Color(0x220F172A),
              width: 0.8,
            ),
          ),
          // 内边距不在这里给：左右内边距要按「课程名差多少」动态收窄
          // （见下面的 textFit），改由内容外侧的 Padding 施加。
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scaler = MediaQuery.textScalerOf(context);
              // 课程名（连同地点）「只差一点点」就换行时，把左右内边距各收一点，
              // 把那一个字挤回当前行。算法与行高计算侧
              // （ReadOnlyScheduleGrid.build）完全一致，两边得到同一个宽度。
              final textFit = fitCardTextWidth(
                cardWidth: constraints.maxWidth,
                basePaddingH: ReadOnlyScheduleGrid.cardPaddingH,
                minPaddingH: ReadOnlyScheduleGrid.minCardPaddingH,
                texts: [
                  FittedText(text: block.title, style: titleStyle),
                  if (block.location.trim().isNotEmpty)
                    FittedText(text: block.location, style: locationStyle),
                ],
                textScaler: scaler,
              );
              final titleLineHeight = measureLineHeight(
                style: titleStyle,
                textScaler: scaler,
              );
              final locationLineHeight = measureLineHeight(
                style: locationStyle,
                textScaler: scaler,
              );
              final textWidth = textFit.textWidth;
              // 时间行固定占一行，先从可用高度里扣掉，剩下的才给课程名和地点
              // 分配行数——与网格那一侧 `requiredBlockHeight` 的算法一致。
              final sectionStyle = ReadOnlyScheduleGrid.sectionStyleOf(context);
              final sectionText = ReadOnlyScheduleGrid.sectionTimeTextOf(block);
              final hasSection = sectionText.isNotEmpty;
              final sectionLineHeight = measureLineHeight(
                style: sectionStyle,
                textScaler: scaler,
              );
              final sectionReserved = hasSection
                  ? ReadOnlyScheduleGrid.locationGap + sectionLineHeight
                  : 0.0;
              final availableHeight =
                  constraints.maxHeight -
                  ReadOnlyScheduleGrid.cardPaddingV * 2 -
                  sectionReserved;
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
                gap: ReadOnlyScheduleGrid.locationGap,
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
              // 内边距在内容外侧施加：左右用（可能已收窄的）textFit.paddingH，
              // 文字才真正用得上让出来的那点宽度。
              final contentPadding = EdgeInsets.symmetric(
                horizontal: textFit.paddingH,
                vertical: ReadOnlyScheduleGrid.cardPaddingV,
              );
              // 极端矮格子（连一行都放不下）：只画课程名并裁剪，避免露出半截。
              if (availableHeight < titleLineHeight) {
                return Padding(
                  padding: contentPadding,
                  child: ClipRect(child: title),
                );
              }
              return Padding(
                padding: contentPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(child: title),
                    if (allocation.subLines > 0) ...[
                      const SizedBox(height: ReadOnlyScheduleGrid.locationGap),
                      Text(
                        block.location,
                        // 教室同样能折行：行数由可用高度分配，不再写死 1 行。
                        maxLines: allocation.subLines,
                        overflow: TextOverflow.ellipsis,
                        style: locationStyle,
                      ),
                    ],
                    if (hasSection) ...[
                      const SizedBox(height: ReadOnlyScheduleGrid.locationGap),
                      Text(
                        sectionText,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: sectionStyle,
                      ),
                    ],
                  ],
                ),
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
                  label: '课程编号',
                  valueWidget: CourseCodeLink(
                    courseCode: block.courseCode,
                    courseName: block.title,
                    showLabel: false,
                    placeholder: '教务未提供课程编号',
                  ),
                ),
                if (block.credit.isNotEmpty)
                  DetailRow(label: '学分', value: block.credit),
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
