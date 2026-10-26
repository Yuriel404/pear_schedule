import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/animated_ellipsis.dart';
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

        return Scaffold(
          appBar: AppBar(title: const Text('空闲教室')),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isGraduate)
                      Expanded(
                        child: _PlaceholderPanel(message: '研究生暂不支持空闲教室查询'),
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(
                            child: _DropdownField<String>(
                              label: '校区',
                              value: viewModel.selectedCampus,
                              items: campusBuildings.keys
                                  .map(
                                    (campus) => DropdownMenuItem<String>(
                                      value: campus,
                                      child: Text(campus),
                                    ),
                                  )
                                  .toList(),
                              onChanged: viewModel.selectCampus,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _DropdownField<String>(
                              label: '教学楼',
                              value:
                                  buildings.contains(viewModel.selectedBuilding)
                                  ? viewModel.selectedBuilding
                                  : buildings.first,
                              items: buildings
                                  .map(
                                    (building) => DropdownMenuItem<String>(
                                      value: building,
                                      child: Text(building),
                                    ),
                                  )
                                  .toList(),
                              onChanged: viewModel.selectBuilding,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _DateModeSwitch(
                        mode: viewModel.dateMode,
                        dateEnabled: viewModel.semesterStartDate != null,
                        onChanged: viewModel.selectDateMode,
                      ),
                      const SizedBox(height: 12),
                      if (viewModel.dateMode == FreeClassroomDateMode.week)
                        Row(
                          children: [
                            Expanded(
                              child: _DropdownField<int>(
                                label: '周次',
                                value: viewModel.effectiveWeek,
                                items: [
                                  for (
                                    var week = FreeClassroomsViewModel.minWeek;
                                    week <= FreeClassroomsViewModel.maxWeek;
                                    week++
                                  )
                                    DropdownMenuItem<int>(
                                      value: week,
                                      child: Text('第 $week 周'),
                                    ),
                                ],
                                onChanged: viewModel.selectWeek,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _DropdownField<int>(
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
                                    DropdownMenuItem<int>(
                                      value: weekday,
                                      child: Text(
                                        weekdayLabels[weekday -
                                            FreeClassroomsViewModel
                                                .minWeekday],
                                      ),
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
                          fontWeight: FontWeight.w600,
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
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        decoration: BoxDecoration(
                          color: AppColors.cardSoft(context),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '时间',
                              style: TextStyle(
                                color: AppColors.textPrimary(context),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: timeSections
                                  .map(
                                    (section) => FilterChip(
                                      label: Text(section),
                                      selected: viewModel.selectedSections
                                          .contains(section),
                                      showCheckmark: false,
                                      selectedColor: AppColors.placeholderTint(
                                        context,
                                      ),
                                      backgroundColor: AppColors.card(context),
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      visualDensity: const VisualDensity(
                                        horizontal: -2,
                                        vertical: -3,
                                      ),
                                      labelPadding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      side: BorderSide(
                                        color:
                                            viewModel.selectedSections.contains(
                                              section,
                                            )
                                            ? AppColors.primaryDeep
                                            : AppColors.divider(context),
                                      ),
                                      labelStyle: TextStyle(
                                        fontSize: 12,
                                        color:
                                            viewModel.selectedSections.contains(
                                              section,
                                            )
                                            ? AppColors.primaryDeep
                                            : AppColors.textPrimary(context),
                                        fontWeight: FontWeight.w600,
                                      ),
                                      onSelected: (selected) => viewModel
                                          .selectSection(section, selected),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: _ResultsPanel(
                          entries: viewModel.results,
                          hasQueried: viewModel.hasQueried,
                          isRefreshing: viewModel.isRefreshing,
                          hintMessage: viewModel.refreshError,
                          lastRefreshedAt: viewModel.lastRefreshedAt,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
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
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primaryDeep,
                            disabledBackgroundColor: AppColors.divider(context),
                            minimumSize: const Size.fromHeight(42),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: viewModel.isRefreshing
                              ? const AnimatedEllipsis(text: '查询中')
                              : const Text('查询'),
                        ),
                      ),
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

  /// 没有学期开始日期时无法把日期换算成周次，日期模式不可用。
  final bool dateEnabled;
  final ValueChanged<FreeClassroomDateMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildSegment(
              context,
              label: '按周次',
              value: FreeClassroomDateMode.week,
              enabled: true,
            ),
          ),
          const SizedBox(width: 3),
          Expanded(
            child: _buildSegment(
              context,
              label: '按日期',
              value: FreeClassroomDateMode.date,
              enabled: dateEnabled,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context, {
    required String label,
    required FreeClassroomDateMode value,
    required bool enabled,
  }) {
    final selected = mode == value;
    final textColor = !enabled
        ? AppColors.textSecondary(context).withValues(alpha: 0.5)
        : selected
        ? AppColors.primaryDeep
        : AppColors.textSecondary(context);
    return Material(
      color: selected ? AppColors.placeholderTint(context) : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: enabled && !selected ? () => onChanged(value) : null,
        child: SizedBox(
          height: 34,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 可点击的日期显示框，点击后弹出日历。
class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});

  final DateTime? date;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: '日期',
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          filled: true,
          fillColor: AppColors.cardSoft(context),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                date == null ? '未设置' : '${date!.month} 月 ${date!.day} 日',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
            Icon(
              Icons.calendar_month_rounded,
              size: 18,
              color: AppColors.textSecondary(context),
            ),
          ],
        ),
      ),
    );
  }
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
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.placeholderTint(context)
          : AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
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
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? AppColors.primaryDeep
                  : AppColors.textPrimary(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _DropdownField<T> extends StatelessWidget {
  const _DropdownField({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        filled: true,
        fillColor: AppColors.cardSoft(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          itemHeight: 48,
          dropdownColor: AppColors.dropdownSurface(context),
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textPrimary(context),
            fontWeight: FontWeight.w600,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _PlaceholderPanel extends StatelessWidget {
  const _PlaceholderPanel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Center(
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
      ),
    );
  }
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RealtimeNote(lastRefreshedAt: lastRefreshedAt),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.divider(context)),
            ),
            child: entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      child: isRefreshing
                          ? AnimatedEllipsis(
                              text: '正在查询',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary(context),
                              ),
                            )
                          : Text(
                              hintMessage?.trim().isNotEmpty == true
                                  ? hintMessage!.trim()
                                  : hasQueried
                                  ? '所选日期与时间段没有空闲教室'
                                  : '选择周次、星期与时间段后点击「查询」',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary(context),
                              ),
                            ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final crossAxisCount = constraints.maxWidth >= 900
                          ? 5
                          : constraints.maxWidth >= 760
                          ? 4
                          : constraints.maxWidth >= 620
                          ? 3
                          : 2;
                      return GridView.builder(
                        padding: const EdgeInsets.all(10),
                        itemCount: entries.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          childAspectRatio: constraints.maxWidth >= 620
                              ? 3.3
                              : 2.8,
                        ),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.card(context),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.divider(context),
                              ),
                            ),
                            child: LayoutBuilder(
                              builder: (context, boxConstraints) {
                                return Center(
                                  child: SizedBox(
                                    width: boxConstraints.maxWidth,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        entry.roomName,
                                        maxLines: 1,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary(context),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ),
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
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
      ],
    );
  }
}
