import '../widgets/app_tab_row.dart';
import '../widgets/app_menu.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/animated_ellipsis.dart';
import '../widgets/query_form_fields.dart';
import '../viewmodels/free_classrooms_view_model.dart';
import '../models/free_classroom_entry.dart';

class FreeClassroomsPage extends StatefulWidget {
  const FreeClassroomsPage({super.key});

  @override
  State<FreeClassroomsPage> createState() => _FreeClassroomsPageState();
}

class _FreeClassroomsPageState extends State<FreeClassroomsPage> {
  late final FreeClassroomsViewModel viewModel = AppScope.of(
    context,
  ).freeClassrooms;

  @override
  void initState() {
    super.initState();
    // 回显上次查询的校区/教学楼；没有缓存或已失效时保持默认值。
    viewModel.restoreLastSelection();
  }

  /// 弹出日历选择具体日期；范围限定在本学期第 1~25 周。
  Future<void> _pickDate(
    BuildContext context,
    FreeClassroomsViewModel viewModel,
  ) async {
    final startDate = viewModel.semesterStartDate;
    if (startDate == null) return;
    final firstDate = DateTime(startDate.year, startDate.month, startDate.day);
    final lastDate = firstDate.add(
      Duration(days: FreeClassroomsViewModel.maxWeek * 7 - 1),
    );
    final current = viewModel.selectedDate ?? firstDate;
    final initialDate = current.isBefore(firstDate)
        ? firstDate
        : (current.isAfter(lastDate) ? lastDate : current);
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: '选择查询日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked != null) {
      viewModel.selectDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final isGraduate = viewModel.isGraduateAccount;
        final buildings = campusBuildings[viewModel.selectedCampus]!;

        return AppPage(
          title: '空闲教室',
          scrollable: true,
          content: (contentPadding) => SingleChildScrollView(
            padding: contentPadding + const EdgeInsets.fromLTRB(0, 14, 0, 12),
            child: SizedBox(
              width: double.infinity,
              child: MiuixCard(
                insideMargin: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isGraduate)
                      _PlaceholderPanel(message: '研究生暂不支持空闲教室查询')
                    else ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: QueryDropdownField<String>(
                              label: '校区',
                              value: viewModel.selectedCampus,
                              items: campusBuildings.keys
                                  .map((campus) => (campus, campus))
                                  .toList(),
                              onChanged: viewModel.selectCampus,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: QueryDropdownField<String>(
                              label: '教学楼',
                              value:
                                  buildings.contains(viewModel.selectedBuilding)
                                  ? viewModel.selectedBuilding
                                  : buildings.first,
                              items: buildings
                                  .map((building) => (building, building))
                                  .toList(),
                              onChanged: viewModel.selectBuilding,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _DateModeSwitch(
                        mode: viewModel.dateMode,
                        dateEnabled: viewModel.semesterStartDate != null,
                        onChanged: viewModel.selectDateMode,
                      ),
                      const SizedBox(height: 8),
                      if (viewModel.dateMode == FreeClassroomDateMode.week)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: QueryDropdownField<int>(
                                label: '周次',
                                value: viewModel.effectiveWeek,
                                items: [
                                  for (
                                    var week = FreeClassroomsViewModel.minWeek;
                                    week <= FreeClassroomsViewModel.maxWeek;
                                    week++
                                  )
                                    (week, '第 $week 周'),
                                ],
                                onChanged: viewModel.selectWeek,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: QueryDropdownField<int>(
                                label: '星期',
                                value: viewModel.effectiveWeekday,
                                items: [
                                  for (
                                    var weekday =
                                        FreeClassroomsViewModel.minWeekday;
                                    weekday <=
                                        FreeClassroomsViewModel.maxWeekday;
                                    weekday++
                                  )
                                    (
                                      weekday,
                                      weekdayLabels[weekday -
                                          FreeClassroomsViewModel.minWeekday],
                                    ),
                                ],
                                onChanged: viewModel.selectWeekday,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _DateField(
                          date: viewModel.selectedDate,
                          onTap: viewModel.semesterStartDate == null
                              ? null
                              : () => _pickDate(context, viewModel),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (final (offset, label) in const [
                              (0, '今天'),
                              (1, '明天'),
                              (2, '后天'),
                            ])
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: offset == 2 ? 0 : 8,
                                  ),
                                  child: _QuickDateButton(
                                    label: label,
                                    selected: viewModel.isRelativeDateSelected(
                                      offset,
                                    ),
                                    onTap: () =>
                                        viewModel.selectRelativeDate(offset),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        viewModel.isSelectedDayToday
                            ? '${viewModel.selectedDateLabel} · 今天'
                            : viewModel.selectedDateLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.normal,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                      if (viewModel.semesterStartDate == null) ...[
                        const SizedBox(height: 2),
                        Text(
                          '未设置学期开始日期，无法换算具体日期（可在设置中同步）',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      AppMenu(
                        builder: (onExpandedChange, maxHeight) =>
                            MiuixWindowDropdownMenu(
                              maxHeight: maxHeight,
                              onExpandedChange: onExpandedChange,
                              title: '时间',
                              summary: viewModel.selectedSections.isEmpty
                                  ? '选择节次'
                                  : viewModel.selectedSections.length == 1
                                  ? viewModel.selectedSections.single
                                  : '已选 ${viewModel.selectedSections.length} 项',
                              collapseOnSelection: false,
                              insideMargin: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              entry: MiuixDropdownEntry(
                                items: [
                                  for (final section in timeSections)
                                    MiuixDropdownItem(
                                      text: section,
                                      selected: viewModel.selectedSections
                                          .contains(section),
                                      onClick: () => viewModel.selectSection(
                                        section,
                                        !viewModel.selectedSections.contains(
                                          section,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: MiuixButton(
                          onPressed: viewModel.isRefreshing
                              ? null
                              : () {
                                  AppScope.of(context).diagnostics.addAction(
                                    '查询空闲教室',
                                    detail:
                                        '${viewModel.selectedCampus} · ${viewModel.selectedBuilding} · ${viewModel.selectedDateLabel}',
                                  );
                                  viewModel.refreshFreeClassrooms();
                                },
                          colors: MiuixButtonDefaults.buttonColorsPrimary(
                            context,
                          ),
                          child: viewModel.isRefreshing
                              ? const AnimatedEllipsis(text: '查询中')
                              : const Text('查询'),
                        ),
                      ),
                      if (viewModel.hasQueried ||
                          viewModel.isRefreshing ||
                          viewModel.refreshError != null) ...[
                        const SizedBox(height: 16),
                        _ResultsPanel(
                          entries: viewModel.results,
                          hasQueried: viewModel.hasQueried,
                          isRefreshing: viewModel.isRefreshing,
                          hintMessage: viewModel.refreshError,
                          lastRefreshedAt: viewModel.lastRefreshedAt,
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 「按周次 / 按日期」两段式切换。
class _DateModeSwitch extends StatelessWidget {
  const _DateModeSwitch({
    required this.mode,
    required this.dateEnabled,
    required this.onChanged,
  });
  final FreeClassroomDateMode mode;
  final bool dateEnabled;
  final ValueChanged<FreeClassroomDateMode> onChanged;
  @override
  Widget build(BuildContext context) => dateEnabled
      ? AppTabRow(
          tabs: const ['按周次', '按日期'],
          selectedTabIndex: mode == FreeClassroomDateMode.week ? 0 : 1,
          onTabSelected: (index) => onChanged(
            index == 0
                ? FreeClassroomDateMode.week
                : FreeClassroomDateMode.date,
          ),
        )
      : const SizedBox.shrink();
}

class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});

  final DateTime? date;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => MiuixArrowPreference(
    title: '日期',
    insideMargin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    summary: date == null ? '未设置' : '${date!.month} 月 ${date!.day} 日',
    onClick: onTap,
  );
}

/// 快捷日期按钮：今天 / 明天 / 后天。
class _QuickDateButton extends StatelessWidget {
  const _QuickDateButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MiuixButton(
    onPressed: onTap,
    colors: selected ? MiuixButtonDefaults.buttonColorsPrimary(context) : null,
    child: Text(label),
  );
}

class _PlaceholderPanel extends StatelessWidget {
  const _PlaceholderPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => MiuixBasicComponent(title: message);
}

class _ResultsPanel extends StatelessWidget {
  const _ResultsPanel({
    required this.entries,
    required this.hasQueried,
    required this.isRefreshing,
    this.hintMessage,
    this.lastRefreshedAt,
  });

  final List<FreeClassroomEntry> entries;
  final bool hasQueried;
  final bool isRefreshing;

  /// 查询被拦截时的提示（例如未选择时间段），优先于其余文案显示。
  final String? hintMessage;
  final DateTime? lastRefreshedAt;

  @override
  Widget build(BuildContext context) {
    if (!hasQueried && !isRefreshing && hintMessage == null) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isRefreshing) const LinearProgressIndicator(minHeight: 2),
        if (hintMessage?.isNotEmpty ?? false)
          MiuixBasicComponent(title: hintMessage!),
        if (entries.isEmpty && hasQueried && !isRefreshing)
          const MiuixBasicComponent(title: '所选日期与时间段没有空闲教室'),
        for (final entry in entries) MiuixBasicComponent(title: entry.roomName),
        if (hasQueried) _RealtimeNote(lastRefreshedAt: lastRefreshedAt),
      ],
    );
  }
}

/// 常驻提示：空闲结果只是教务课表层面的推算，教室随时可能被临时占用。
class _RealtimeNote extends StatelessWidget {
  const _RealtimeNote({this.lastRefreshedAt});

  final DateTime? lastRefreshedAt;

  @override
  Widget build(BuildContext context) {
    final at = lastRefreshedAt;
    final refreshed = at == null
        ? ''
        : '（本次查询于 ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}）';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.info_outline_rounded,
            size: 14,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '教室状态会实时变化：结果按教务课表推算，可能被临时调课、借用等占用，请以现场为准$refreshed。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              fontWeight: FontWeight.normal,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
      ],
    );
  }
}
