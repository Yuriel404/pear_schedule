import '../widgets/app_empty_state.dart';
import '../app/app_typography.dart';
import '../widgets/app_text.dart';
import '../widgets/app_preference.dart';
import '../widgets/app_date_picker.dart';
import '../widgets/app_tab_row.dart';
import '../widgets/app_menu.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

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
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      title: '选择查询日期',
    );
    if (picked != null) {
      viewModel.selectDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: viewModel,
    builder: (context, _) {
      final buildings = campusBuildings[viewModel.selectedCampus]!;
      final hasResults =
          viewModel.hasQueried ||
          viewModel.isRefreshing ||
          viewModel.refreshError != null;
      return AppPage(
        title: '空闲教室',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.only(top: 12, bottom: 24),
          children: [
            if (viewModel.isGraduateAccount)
              const AppEmptyState(title: '空闲教室', message: '研究生暂不支持空闲教室查询')
            else ...[
              const MiuixSmallTitle('地点'),
              AppPreferenceGroup(
                children: [
                  QueryDropdownField<String>(
                    label: '校区',
                    value: viewModel.selectedCampus,
                    items: campusBuildings.keys
                        .map((campus) => (campus, campus))
                        .toList(),
                    onChanged: viewModel.selectCampus,
                  ),
                  QueryDropdownField<String>(
                    label: '教学楼',
                    value: buildings.contains(viewModel.selectedBuilding)
                        ? viewModel.selectedBuilding
                        : buildings.first,
                    items: buildings
                        .map((building) => (building, building))
                        .toList(),
                    onChanged: viewModel.selectBuilding,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (viewModel.semesterStartDate != null) ...[
                AppTabRow(
                  tabs: const ['按周次', '按日期'],
                  selectedTabIndex:
                      viewModel.dateMode == FreeClassroomDateMode.week ? 0 : 1,
                  onTabSelected: (index) => viewModel.selectDateMode(
                    index == 0
                        ? FreeClassroomDateMode.week
                        : FreeClassroomDateMode.date,
                  ),
                ),
                const SizedBox(height: 12),
              ] else
                const MiuixSmallTitle('日期'),
              AppPreferenceGroup(
                children: [
                  if (viewModel.dateMode == FreeClassroomDateMode.week) ...[
                    QueryDropdownField<int>(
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
                    QueryDropdownField<int>(
                      label: '星期',
                      value: viewModel.effectiveWeekday,
                      items: [
                        for (
                          var day = FreeClassroomsViewModel.minWeekday;
                          day <= FreeClassroomsViewModel.maxWeekday;
                          day++
                        )
                          (
                            day,
                            weekdayLabels[day -
                                FreeClassroomsViewModel.minWeekday],
                          ),
                      ],
                      onChanged: viewModel.selectWeekday,
                    ),
                  ] else
                    AppPreference(
                      title: '日期',
                      summary: viewModel.selectedDateLabel,
                      endActions: const [
                        Icon(Icons.calendar_today_outlined, size: 20),
                      ],
                      onClick: viewModel.semesterStartDate == null
                          ? null
                          : () => _pickDate(context, viewModel),
                    ),
                  AppMenu(
                    title: '节次',
                    value: viewModel.selectedSections.isEmpty
                        ? '选择节次'
                        : viewModel.selectedSections.join('、'),
                    insideMargin: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    collapseOnSelection: false,
                    items: [
                      for (final section in timeSections)
                        MiuixDropdownItem(
                          text: section,
                          selected: viewModel.selectedSections.contains(
                            section,
                          ),
                          onClick: () => viewModel.selectSection(
                            section,
                            !viewModel.selectedSections.contains(section),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (viewModel.dateMode == FreeClassroomDateMode.date) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (offset, label) in const [
                      (0, '今天'),
                      (1, '明天'),
                      (2, '后天'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: offset == 2 ? 0 : 8,
                          ),
                          child: MiuixButton(
                            onPressed: () =>
                                viewModel.selectRelativeDate(offset),
                            child: AppText(label),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (viewModel.dateMode == FreeClassroomDateMode.week)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: AppText(
                    viewModel.semesterStartDate == null
                        ? '未设置学期开始日期，无法换算具体日期（可在设置中同步）'
                        : viewModel.selectedDateLabel,
                    style: AppTypography.footnote.copyWith(
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
              if (viewModel.dateMode == FreeClassroomDateMode.date)
                const SizedBox(height: 16),
              MiuixButton(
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
                colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                child: viewModel.isRefreshing
                    ? const AnimatedEllipsis(text: '查询中')
                    : const AppText('查询'),
              ),
              if (hasResults) ...[
                const SizedBox(height: 24),
                const MiuixSmallTitle('查询结果'),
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
      );
    },
  );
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
  final String? hintMessage;
  final DateTime? lastRefreshedAt;

  @override
  Widget build(BuildContext context) {
    final at = lastRefreshedAt;
    final refreshed = at == null
        ? ''
        : '（本次查询于 ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}）';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isRefreshing) const MiuixLinearProgressIndicator(height: 2),
        if (hintMessage?.isNotEmpty ?? false)
          Padding(
            padding: const EdgeInsets.all(16),
            child: AppText(
              hintMessage!,
              style: AppTypography.callout.copyWith(
                color: MiuixTheme.of(context).colors.error,
              ),
            ),
          ),
        if (entries.isEmpty &&
            hasQueried &&
            !isRefreshing &&
            hintMessage == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: AppText(
              '所选日期与时间段暂无空闲教室',
              style: AppTypography.body.copyWith(
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
        if (entries.isNotEmpty)
          MiuixCard(
            child: Column(
              children: [
                for (var index = 0; index < entries.length; index++) ...[
                  if (index > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: MiuixHorizontalDivider(),
                    ),
                  AppPreference(title: entries[index].roomName),
                ],
              ],
            ),
          ),
        if (hasQueried)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: AppText(
              '教室状态会实时变化：结果按教务课表推算，可能被临时调课、借用等占用，请以现场为准$refreshed。',
              style: AppTypography.footnote.copyWith(
                color: AppColors.textSecondary(context),
                height: 1.4,
              ),
            ),
          ),
      ],
    );
  }
}
