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
                                        '${viewModel.selectedCampus} · ${viewModel.selectedBuilding}',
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
  });

  final List<FreeClassroomEntry> entries;
  final bool hasQueried;
  final bool isRefreshing;

  /// 查询被拦截时的提示（例如未选择时间段），优先于其余文案显示。
  final String? hintMessage;

  @override
  Widget build(BuildContext context) {
    return Container(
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
                            ? '没有符合查询条件的空闲教室'
                            : '只能查询当天的空闲教室 请点击查询按钮',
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
                    childAspectRatio: constraints.maxWidth >= 620 ? 3.3 : 2.8,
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
                        border: Border.all(color: AppColors.divider(context)),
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
    );
  }
}
