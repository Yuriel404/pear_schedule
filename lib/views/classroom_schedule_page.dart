import '../widgets/app_text.dart';
import '../widgets/app_date_picker.dart';
import '../widgets/app_messages.dart';
import '../widgets/app_dialog.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons, Colors;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';
import '../data/course_color_palette.dart';
import '../data/schedule_data.dart';
import '../models/classroom_course_entry.dart';
import '../models/course_block_data.dart';
import '../viewmodels/classroom_schedule_view_model.dart';
import '../widgets/animated_ellipsis.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/course_detail_sheet.dart';
import '../widgets/course_query_widgets.dart';
import '../widgets/query_form_fields.dart';

/// 教室课表：先列当天（或当前节次）有课的教室，点进去看单间教室的整周课表。
///
/// 样式与「空闲教室」保持同一套：单卡片、紧凑下拉、结果面板 + 底部查询按钮。
/// 日期有两个入口——日历选任意一天、或「周次 + 星期」面板；两者最终都折算成
/// 同一个日期，不存在额外的模式切换。
class ClassroomSchedulePage extends StatefulWidget {
  const ClassroomSchedulePage({super.key});

  @override
  State<ClassroomSchedulePage> createState() => _ClassroomSchedulePageState();
}

class _ClassroomSchedulePageState extends State<ClassroomSchedulePage> {
  late final ClassroomScheduleViewModel viewModel = AppScope.of(
    context,
  ).classroomSchedule;

  @override
  void initState() {
    super.initState();
    unawaited(viewModel.initialize());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final controls = SizedBox(
          width: double.infinity,
          child: MiuixCard(
            insideMargin: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSelectors(context),
                const SizedBox(height: 12),
                _buildTimeRow(context),
                if (viewModel.isNowMode) ...[
                  const SizedBox(height: 6),
                  AppText(
                    viewModel.dateDetail,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.normal,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
                if (viewModel.semesterStartDate == null) ...[
                  const SizedBox(height: 2),
                  AppText(
                    '未设置学期开始日期，无法换算具体日期（可在设置中同步）',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _buildSectionRangeRow(context),
                if (viewModel.isNowMode) ...[
                  const SizedBox(height: 4),
                  AppText(
                    '「现在」只显示当前大节；节次范围决定向教务请求哪几节',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
        return AppPage(
          title: '教室课表',
          content: (contentPadding) => Padding(
            padding: contentPadding,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 14, 0, 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth > constraints.maxHeight * 2) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              children: [controls, _buildQueryButton(context)],
                            ),
                          ),
                        ),
                        SizedBox(
                          width: MiuixBasicComponentDefaults.insideMargin.left,
                        ),
                        Expanded(child: _buildResults(context)),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      controls,
                      const SizedBox(height: 10),
                      Expanded(child: _buildResults(context)),
                      _buildQueryButton(context),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSelectors(BuildContext context) {
    final buildings = viewModel.buildings;
    return Row(
      children: [
        Expanded(
          child: QueryDropdownField<String>(
            label: '校区',
            value: viewModel.selectedCampus,
            items: [
              for (final campus in ClassroomScheduleViewModel.campusCodes.keys)
                (campus, campus),
            ],
            onChanged: viewModel.selectCampus,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: QueryDropdownField<String>(
            label: '教学楼',
            // 从当前楼栋列表中匹配已选项。
            value:
                buildings.any(
                  (building) => building.id == viewModel.selectedBuildingId,
                )
                ? viewModel.selectedBuildingId
                : null,
            hint: viewModel.isLoadingBuildings
                ? '加载中…'
                : buildings.isEmpty
                ? '暂无教学楼'
                : '请选择',
            items: [
              for (final building in buildings) (building.id, building.name),
            ],
            onChanged: (value) {
              if (value == null) return;
              final building = buildings.firstWhere((item) => item.id == value);
              viewModel.selectBuilding(building);
            },
          ),
        ),
      ],
    );
  }

  /// 时间行：「现在 / 今天 / 明天」三个快捷 + 日历图标 +「周」按钮。
  ///
  /// 日期不再做文字回显（`10 月 27 日 · 周二` 那种既占地方又和「今天」重复），
  /// 改为在结果区标题里说明在看哪一天；日历入口只保留一个图标。
  Widget _buildTimeRow(BuildContext context) {
    return Row(
      children: [
        for (final entry in const [
          (ClassroomScheduleQuickMode.now, '现在'),
          (ClassroomScheduleQuickMode.today, '今天'),
          (ClassroomScheduleQuickMode.tomorrow, '明天'),
        ])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _QuickModeButton(
                label: entry.$2,
                selected: viewModel.quickMode == entry.$1,
                onTap: () => viewModel.selectQuickMode(entry.$1),
              ),
            ),
          ),
        _SmallFieldButton(
          icon: Icons.calendar_month_rounded,
          tooltip: '按日期选择',
          onTap: viewModel.firstSelectableDate == null
              ? null
              : () => unawaited(_pickDate(context)),
        ),
        const SizedBox(width: 8),
        _SmallFieldButton(
          label: '周',
          tooltip: '按周次选择',
          onTap: viewModel.semesterStartDate == null
              ? null
              : () => unawaited(_openWeekPicker(context)),
        ),
      ],
    );
  }

  /// 节次范围：两个并列下拉，决定「查哪几节的课」。
  ///
  /// 它会换成 `jc1`/`jc2` 发给教务，属于**请求条件**：改动后清空旧结果并出现
  /// 「查询」按钮，与换楼、换日期一致。
  Widget _buildSectionRangeRow(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: QueryDropdownField<int?>(
            label: '起始节次',
            value: viewModel.sectionStartFilter,
            hint: '请选择',
            items: _sectionRangeItems(),
            onChanged: (value) =>
                viewModel.setSectionRange(value, viewModel.sectionEndFilter),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: AppText(
            '至',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.normal,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
        Expanded(
          child: QueryDropdownField<int?>(
            label: '结束节次',
            value: viewModel.sectionEndFilter,
            hint: '请选择',
            items: _sectionRangeItems(),
            onChanged: (value) =>
                viewModel.setSectionRange(viewModel.sectionStartFilter, value),
          ),
        ),
      ],
    );
  }

  /// 两个下拉共用同一份选项：首项「请选择」表示该侧不限。
  ///
  /// 按「大节」列而不是 1~13 小节：教务的节次本来就是按大节组织的，用户
  /// 说的也是「第二大节到第四大节」；小节号在请求时才由
  /// [ClassroomScheduleViewModel.sectionQueryStart] 换算。
  List<(int?, String)> _sectionRangeItems() {
    return [
      const (null, '请选择'),
      for (var index = 0; index < classroomSectionTitles.length; index++)
        (index, classroomSectionTitles[index]),
    ];
  }

  Widget _buildResults(BuildContext context) {
    if (viewModel.buildingsError != null) {
      return _ErrorPanel(
        message: viewModel.buildingsError!,
        onRetry: () => unawaited(viewModel.retryBuildings()),
      );
    }
    if (viewModel.error != null) {
      return _ErrorPanel(
        message: viewModel.error!,
        onRetry: () => unawaited(viewModel.refresh()),
      );
    }

    final rooms = viewModel.rooms;
    if (viewModel.isLoadingSchedule && viewModel.entries.isEmpty) {
      return _Panel(
        child: SizedBox(
          height: 160,
          child: Center(
            child: AnimatedEllipsis(
              text: '正在查询教室课表',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
        ),
      );
    }

    if (rooms.isEmpty) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Panel(
              child: Container(
                constraints: const BoxConstraints(minHeight: 160),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 18,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppText(
                      viewModel.emptyMessage ?? '该日期暂无排课数据',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    if (viewModel.hasAnyFilter) ...[
                      const SizedBox(height: 6),
                      MiuixButton(
                        onPressed: viewModel.clearFilters,
                        minWidth: 0,
                        minHeight: 36,
                        insideMargin: const EdgeInsets.symmetric(horizontal: 8),
                        child: const AppText('清除筛选'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // 「现在」模式下不在教学时段时，这是看到当天列表的唯一入口。
            if (viewModel.isNowMode && viewModel.hasLoaded) ...[
              const SizedBox(height: 8),
              _Panel(child: _WholeDayEntry(onTap: viewModel.showWholeDay)),
            ],
            const SizedBox(height: 8),
            _buildFootnote(context),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AppText(
              viewModel.resultTitle,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: AppColors.textPrimary(context),
              ),
            ),
            const Spacer(),
            AppText(
              '${rooms.length} 间教室',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.normal,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(width: 8),
            // 只在有结果时出现：没有内容可筛，入口只会误导。
            _FilterButton(
              active: viewModel.hasAnyFilter,
              onTap: () => unawaited(_openFilters(context)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // 懒加载：教室多时只构建屏幕内的行，避免一次性铺开造成卡顿。
        Expanded(
          child: _Panel(
            child: ListView.separated(
              padding: EdgeInsets.zero,
              itemCount: rooms.length + (viewModel.isNowMode ? 1 : 0),
              separatorBuilder: (context, index) => SizedBox(
                height: 0.6,
                child: Center(
                  child: MiuixHorizontalDivider(
                    thickness: 0.6,
                    color: AppColors.divider(context),
                  ),
                ),
              ),
              itemBuilder: (context, index) {
                if (index == rooms.length) {
                  return _WholeDayEntry(onTap: viewModel.showWholeDay);
                }
                final room = rooms[index];
                return _RoomTile(
                  room: room,
                  showNowBadge: viewModel.isNowMode,
                  onRoomTap: () => _openRoom(context, room.roomName),
                  onCourseTap: (course) => _showCourseDetail(context, course),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildFootnote(context),
      ],
    );
  }

  Widget _buildFootnote(BuildContext context) {
    return AppText(
      '教务只提供「按教学楼」的教室课表；未列出的教室表示该周次没有排课，不等于空闲。',
      style: TextStyle(
        fontSize: 11,
        height: 1.35,
        color: AppColors.textSecondary(context),
      ),
    );
  }

  Widget _buildQueryButton(BuildContext context) {
    if (!viewModel.needsQuery || !viewModel.canQuery) {
      return const SizedBox.shrink();
    }
    final busy = viewModel.isLoadingSchedule;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: MiuixSurface(
        child: MiuixPressable(
          borderRadius: BorderRadius.circular(14),
          onPressed: busy ? null : () => unawaited(viewModel.query()),
          child: SizedBox(
            height: 42,
            child: Center(
              child: busy
                  ? const AnimatedEllipsis(
                      text: '查询中',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: Colors.white,
                      ),
                    )
                  : const AppText(
                      '查询',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
        ),
        color: busy ? AppColors.divider(context) : AppColors.primaryDeep,
      ),
    );
  }

  /// 「周次 + 星期」入口：与日历并列的另一种选法，最终都折算成一个日期。
  Future<void> _openWeekPicker(BuildContext context) async {
    final startDate = viewModel.semesterStartDate;
    if (startDate == null) return;
    var week = viewModel.effectiveWeek;
    var weekday = viewModel.effectiveWeekday;
    final confirmed = await showAppBottomSheet<bool>(
      context: context,

      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              // 底部再叠一层系统导航栏高度：三键导航机型上「确定」原本会被
              // 系统栏压住点不到。
              padding: EdgeInsets.fromLTRB(
                MiuixBottomSheetDefaults.insideMargin.width,
                16,
                MiuixBottomSheetDefaults.insideMargin.width,
                24 + bottomSafePadding(context),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    '按周次选择',
                    style: AppTypography.headline.copyWith(
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  AppText(
                    '选择第几周、周几，效果与在日历里点那一天相同',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: QueryDropdownField<int>(
                          label: '周次',
                          value: week,
                          items: [
                            for (
                              var value = ClassroomScheduleViewModel.minWeek;
                              value <= ClassroomScheduleViewModel.maxWeek;
                              value++
                            )
                              (value, '第 $value 周'),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            setSheetState(() => week = value);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: QueryDropdownField<int>(
                          label: '星期',
                          value: weekday,
                          items: [
                            for (
                              var value = DateTime.monday;
                              value <= DateTime.sunday;
                              value++
                            )
                              (value, scheduleDays[value - 1]),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            setSheetState(() => weekday = value);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: MiuixButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                      child: const AppText('确定'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (confirmed == true) {
      viewModel.selectWeekAndWeekday(week, weekday);
    }
  }

  /// 结果内筛选：只按教室号过滤（本地，不发请求）。
  ///
  /// 节次范围放在主界面上，同一个条件不设第二个入口。
  Future<void> _openFilters(BuildContext context) async {
    final controller = AppTextEditingController(text: viewModel.roomFilter);
    final action = await showAppBottomSheet<String>(
      context: context,

      builder: (context) {
        return Builder(
          builder: (context) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                MiuixBottomSheetDefaults.insideMargin.width,
                16,
                MiuixBottomSheetDefaults.insideMargin.width,
                20 + bottomSafePadding(context),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    '筛选',
                    style: AppTypography.headline.copyWith(
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  AppText(
                    '输入教室号片段，只在当前结果里过滤',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                  MiuixTextField(
                    singleLine: true,
                    controller: controller,
                    textStyle: TextStyle(
                      fontSize: 14,
                      color: AppColors.textPrimary(context),
                    ),
                    label: '例如 201 或 I-',
                    useLabelAsPlaceholder: true,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: MiuixButton(
                          onPressed: () => Navigator.of(context).pop('clear'),
                          child: const AppText('清除'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MiuixButton(
                          onPressed: () => Navigator.of(context).pop('apply'),
                          colors: MiuixButtonDefaults.buttonColorsPrimary(
                            context,
                          ),
                          child: const AppText('确定'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    final roomText = controller.text;
    controller.dispose();
    if (!mounted || action == null) return;
    viewModel.applyRoomFilter(action == 'clear' ? '' : roomText);
  }

  /// 课程详情：教室课表的条目只有一份「这间教室、这一格」的数据，直接照搬
  /// 只读详情弹层，不牵扯学生自己的课表。
  void _showCourseDetail(BuildContext context, ClassroomCourseEntry course) {
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    final sectionText = start == end ? '第 $start 节' : '第 $start-$end 节';
    unawaited(
      showCourseDetailSheet(
        context,
        CourseDetailSheetData(
          title: course.courseName,
          color: AppColors.primaryDeep,
          rows: [
            CourseDetailRowData('教室', course.roomName),
            CourseDetailRowData(
              '教师',
              course.teacher.isEmpty ? '未知' : course.teacher,
            ),
            CourseDetailRowData(
              '时间',
              '${scheduleDays[course.dayIndex.clamp(0, scheduleDays.length - 1)]}'
                  ' · $sectionText',
            ),
            CourseDetailRowData(
              '周次',
              ClassroomWeekPage._formatWeeks(course.activeWeeks),
            ),
            if (course.classNames.isNotEmpty)
              // 教务这一列给的是班级代码，不是班级名称，标签如实写。
              CourseDetailRowData('班级代码', course.classesText),
          ],
        ),
      ),
    );
  }

  void _openRoom(BuildContext context, String roomName) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => ClassroomWeekPage(
          roomName: roomName,
          entries: viewModel.entriesForRoom(roomName),
          week: viewModel.targetWeek,
        ),
        settings: const RouteSettings(name: '/classroom-schedule/room'),
      ),
    );
  }

  Future<void> _pickDate(BuildContext context) async {
    final firstDate = viewModel.firstSelectableDate;
    final lastDate = viewModel.lastSelectableDate;
    if (firstDate == null || lastDate == null) {
      AppMessages.of(context).show('请先在设置中同步学期开始日期');
      return;
    }
    final current = viewModel.effectiveDate;
    final initialDate = current.isBefore(firstDate)
        ? firstDate
        : (current.isAfter(lastDate) ? lastDate : current);
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      title: '选择查询日期',
    );
    if (picked != null) {
      viewModel.pickDate(picked);
    }
  }
}

/// 结果面板：与空闲教室的结果区同一套底色与描边。
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: child,
    );
  }
}

/// 与快捷按钮同高的小方按钮：日历图标，或「周」字。
class _SmallFieldButton extends StatelessWidget {
  const _SmallFieldButton({
    this.icon,
    this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData? icon;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final foreground = enabled
        ? AppColors.primaryDeep
        : AppColors.textSecondary(context).withValues(alpha: 0.5);
    return MiuixTooltipBox(
      semanticLabel: tooltip,
      tooltip: (context, scope) =>
          MiuixPlainTooltip(scope: scope, child: AppText(tooltip)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: MiuixSurface(
          child: MiuixPressable(
            borderRadius: BorderRadius.circular(12),
            onPressed: onTap,
            child: Container(
              width: 44,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: enabled
                      ? AppColors.primaryDeep
                      : AppColors.divider(context),
                ),
              ),
              child: icon != null
                  ? Icon(icon, size: 18, color: foreground)
                  : AppText(
                      label ?? '',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: foreground,
                      ),
                    ),
            ),
          ),
          color: enabled
              ? AppColors.placeholderTint(context)
              : AppColors.cardSoft(context),
        ),
      ),
    );
  }
}

/// 日期快捷按钮（现在 / 今天 / 明天 / 后天）。
class _QuickModeButton extends StatelessWidget {
  const _QuickModeButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: MiuixSurface(
        child: MiuixPressable(
          borderRadius: BorderRadius.circular(12),
          onPressed: onTap,
          child: Container(
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? AppColors.primaryDeep
                    : AppColors.divider(context),
              ),
            ),
            child: AppText(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w400,
                color: selected
                    ? AppColors.primaryDeep
                    : AppColors.textPrimary(context),
              ),
            ),
          ),
        ),
        color: selected
            ? AppColors.placeholderTint(context)
            : AppColors.cardSoft(context),
      ),
    );
  }
}

/// 结果区标题右侧的「筛选」入口：只有查到结果时才出现。
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? AppColors.primaryDeep
        : AppColors.textSecondary(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: MiuixSurface(
        child: MiuixPressable(
          borderRadius: BorderRadius.circular(999),
          onPressed: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active
                    ? AppColors.primaryDeep
                    : AppColors.divider(context),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.tune_rounded, size: 14, color: color),
                const SizedBox(width: 4),
                AppText(
                  '筛选',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w400,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
        color: active ? AppColors.placeholderTint(context) : Colors.transparent,
      ),
    );
  }
}

/// 一行 = 一间教室 + 它在这个时段的所有课。
///
/// 两个点击区各自独立：**教室块**进这间教室的周课表，**课程块**弹课程详情。
/// 之前整行是同一个点击区，横向读起来明明是「教室 | 课程」，却只能跳教室课表。
class _RoomTile extends StatelessWidget {
  const _RoomTile({
    required this.room,
    required this.showNowBadge,
    required this.onRoomTap,
    required this.onCourseTap,
  });

  final ClassroomRoomGroup room;
  final bool showNowBadge;
  final VoidCallback onRoomTap;
  final ValueChanged<ClassroomCourseEntry> onCourseTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 教室块：点它看这间教室的整周课表。箭头放进块内，避免被读成「整行可点」。
          //
          // 教室名长短差得很远（`201` vs `江阴格物A310`）：以前用 FittedBox 缩到
          // 一行，长名字会被压成很小的一团。改成固定字号 + 最多两行折行，字号
          // 始终一致，读起来才是「一行一竖排的教室编号」。
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: MiuixSurface(
              child: MiuixPressable(
                borderRadius: BorderRadius.circular(10),
                onPressed: onRoomTap,
                child: SizedBox(
                  width: 84,
                  height: 46,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: AppText(
                            room.roomName,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.15,
                              fontWeight: FontWeight.w400,
                              color: AppColors.primaryDeep,
                            ),
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: AppColors.primaryDeep,
                      ),
                    ],
                  ),
                ),
              ),
              color: AppColors.placeholderTint(context),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < room.courses.length; index++) ...[
                  if (index > 0) const SizedBox(height: 4),
                  _RoomCourseBlock(
                    course: room.courses[index],
                    showNowBadge: showNowBadge,
                    onTap: () => onCourseTap(room.courses[index]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一行里的一门课：点它弹课程详情，不再顺带跳教室课表。
class _RoomCourseBlock extends StatelessWidget {
  const _RoomCourseBlock({
    required this.course,
    required this.showNowBadge,
    required this.onTap,
  });

  final ClassroomCourseEntry course;
  final bool showNowBadge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: MiuixSurface(
        child: MiuixPressable(
          borderRadius: BorderRadius.circular(8),
          onPressed: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: AppText(
                        course.courseName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                    if (showNowBadge) ...[
                      const SizedBox(width: 8),
                      const _NowBadge(),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                AppText(
                  course.listSubtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.normal,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ),
        color: Colors.transparent,
      ),
    );
  }
}

class _NowBadge extends StatelessWidget {
  const _NowBadge();

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2C4A38) : const Color(0xFFE6F6EC),
        borderRadius: BorderRadius.circular(7),
      ),
      child: AppText(
        '上课中',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w400,
          color: isDark ? const Color(0xFF8FD9AA) : const Color(0xFF2F7D4F),
        ),
      ),
    );
  }
}

/// 「查看全天排课」：居中文字入口。
class _WholeDayEntry extends StatelessWidget {
  const _WholeDayEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MiuixSurface(
      child: MiuixPressable(
        borderRadius: BorderRadius.circular(16),
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Column(
            children: [
              AppText(
                '查看全天排课',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 3),
              AppText(
                '查看该教学楼当天其他时段的课程',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.divider(context)),
                ),
                child: Icon(
                  Icons.arrow_downward_rounded,
                  size: 16,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ),
      color: Colors.transparent,
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: SizedBox(
        height: 160,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: AppText(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            const SizedBox(height: 10),
            MiuixButton(
              onPressed: onRetry,
              minWidth: 0,
              minHeight: 36,
              insideMargin: const EdgeInsets.symmetric(horizontal: 8),
              child: const AppText('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单间教室的整周课表。
class ClassroomWeekPage extends StatelessWidget {
  const ClassroomWeekPage({
    super.key,
    required this.roomName,
    required this.entries,
    this.week,
  });

  final String roomName;
  final List<ClassroomCourseEntry> entries;
  final int? week;

  @override
  Widget build(BuildContext context) {
    final assignedColors = <String, Color>{};
    final usedColorValues = <int>{};
    final blocks = [
      for (final entry in entries)
        CourseBlockData(
          title: entry.courseName,
          // 主课表卡片第二行是上课地点；教室课表里地点就是这间教室，
          // 换成教师更有信息量。
          location: entry.teacher.isEmpty ? '教师未知' : entry.teacher,
          teacher: entry.teacher,
          className: entry.classesText,
          dayIndex: entry.dayIndex,
          startSection: entry.startSection,
          sectionCount: entry.sectionCount,
          color: allocateCourseColor(
            entry.courseName,
            assignedColors: assignedColors,
            usedColorValues: usedColorValues,
          ),
          activeWeeks: entry.activeWeeks,
        ),
    ];

    return AppPage(
      title: '$roomName 教室课表',
      maxContentWidth: 1024,
      content: (contentPadding) => Padding(
        padding: contentPadding,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                week == null ? '本周排课' : '第 $week 周',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 2),
              AppText(
                entries.isEmpty
                    ? '该教室本周没有排课'
                    : '共 ${entries.length} 个课程格 · 点击格子查看详情',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: blocks.isEmpty
                    ? Center(
                        child: AppText(
                          '该教室本周没有排课',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      )
                    : ReadOnlyScheduleGrid(
                        blocks: blocks,
                        headerDates: _headerDates(context),
                        onTap: (block) => _showDetail(context, block),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 表头第二行的月/日，口径与主课表一致：第 1 周周一 = 学期开始日期。
  ///
  /// 拿不到周次或开学日期时返回 null，表头只显示「一/二/三」。
  List<String>? _headerDates(BuildContext context) {
    final targetWeek = week;
    final startDate = AppScope.of(
      context,
    ).classroomSchedule.firstSelectableDate;
    if (targetWeek == null || startDate == null) return null;
    return [
      for (var index = 0; index < scheduleDays.length; index++)
        _formatHeaderDate(
          startDate.add(Duration(days: (targetWeek - 1) * 7 + index)),
        ),
    ];
  }

  static String _formatHeaderDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$month/$day';
  }

  /// 课程详情：直接复用主课表的详情弹层（`showCourseDetailSheet`）。
  void _showDetail(BuildContext context, CourseBlockData block) {
    final startSection = block.startSection + 1;
    final endSection = block.startSection + block.sectionCount;
    final sectionText = startSection == endSection
        ? '第 $startSection 节'
        : '第 $startSection-$endSection 节';
    // 与网格卡片同一个口径的上下课时间。
    final clockText = ReadOnlyScheduleGrid.sectionTimeTextOf(block);
    unawaited(
      showCourseDetailSheet(
        context,
        CourseDetailSheetData(
          title: block.title,
          color: block.color,
          rows: [
            CourseDetailRowData('教室', roomName),
            CourseDetailRowData(
              '教师',
              block.teacher.isEmpty ? '未知' : block.teacher,
            ),
            CourseDetailRowData(
              '时间',
              '${scheduleDays[block.dayIndex]} · $sectionText'
                  '${clockText.isEmpty ? '' : '  $clockText'}',
            ),
            CourseDetailRowData('周次', _formatWeeks(block.activeWeeks)),
            if (block.className.isNotEmpty)
              // 教务这一列给的是班级代码（如 9241042201），不是班级名称，
              // 标签如实写，免得被当成班号。
              CourseDetailRowData('班级代码', block.className),
          ],
        ),
      ),
    );
  }

  static String _formatWeeks(List<int> weeks) {
    if (weeks.isEmpty) return '周次未知';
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
}
