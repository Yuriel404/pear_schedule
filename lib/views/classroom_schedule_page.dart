import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/course_color_palette.dart';
import '../data/schedule_data.dart';
import '../models/classroom_course_entry.dart';
import '../viewmodels/classroom_schedule_view_model.dart';
import '../widgets/animated_ellipsis.dart';
import '../widgets/course_query_widgets.dart';

/// 教室课表：先列当天（或当前节次）有课的教室，点进去看单间教室的整周课表。
///
/// 教务只支持按教学楼查询，一次响应就是整楼一周的数据；因此这里除了换楼、
/// 换周之外不再发请求，日期、节次、搜索、教室详情都在本地切片。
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
        final rooms = viewModel.rooms;
        return Scaffold(
          backgroundColor: AppColors.scheduleGridBackground(context),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: const SizedBox.shrink(),
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(20),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                      child: _buildHeader(context),
                    ),
                    if (rooms.isNotEmpty)
                      _buildResultHeader(context, rooms),
                    Expanded(child: _buildResults(context, rooms)),
                    _buildQueryBar(context),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    final buildings = viewModel.buildings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '教室课表',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '查看教学楼排课情况',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            _CalendarButton(onTap: () => unawaited(_pickDate(context))),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _SelectorField<String>(
                label: '校区',
                valueText: viewModel.selectedCampus,
                items: [
                  for (final campus
                      in ClassroomScheduleViewModel.campusCodes.keys)
                    DropdownMenuItem<String>(
                      value: campus,
                      child: Text(
                        campus,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) =>
                    unawaited(viewModel.selectCampus(value)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SelectorField<String>(
                label: '教学楼',
                value: buildings.any(
                      (building) =>
                          building.id == viewModel.selectedBuildingId,
                    )
                    ? viewModel.selectedBuildingId
                    : null,
                valueText: buildings.any(
                      (building) =>
                          building.id == viewModel.selectedBuildingId,
                    )
                    ? viewModel.selectedBuildingName
                    : null,
                hint: viewModel.isLoadingBuildings
                    ? '加载中…'
                    : buildings.isEmpty
                    ? '暂无教学楼'
                    : '请选择教学楼',
                items: [
                  for (final building in buildings)
                    DropdownMenuItem<String>(
                      value: building.id,
                      child: Text(
                        building.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  final building = buildings.firstWhere(
                    (item) => item.id == value,
                  );
                  unawaited(viewModel.selectBuilding(building));
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final entry in const [
              (ClassroomScheduleMode.now, '现在'),
              (ClassroomScheduleMode.today, '今天'),
              (ClassroomScheduleMode.tomorrow, '明天'),
              (ClassroomScheduleMode.dayAfterTomorrow, '后天'),
            ])
              Expanded(
                child: _ModeTab(
                  label: entry.$2,
                  selected: viewModel.mode == entry.$1,
                  onTap: () => unawaited(viewModel.selectMode(entry.$1)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          viewModel.dateDetail,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary(context),
          ),
        ),
        if (viewModel.semesterStartDate == null) ...[
          const SizedBox(height: 2),
          Text(
            '未设置学期开始日期，无法定位当前教学周（可在设置中同步）',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ],
    );
  }

  /// 固定的结果标题栏：标题、数量与「筛选」入口。
  ///
  /// 只有结果非空时才会被渲染——没有内容可筛时，入口只会误导用户。
  Widget _buildResultHeader(
    BuildContext context,
    List<ClassroomRoomGroup> rooms,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Row(
        children: [
          Text(
            viewModel.isNowMode ? '正在上课' : '当天排课',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary(context),
            ),
          ),
          const Spacer(),
          Text(
            '${rooms.length} 间教室',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(width: 8),
          _FilterButton(
            active: viewModel.hasRoomFilter,
            onTap: () => unawaited(_openRoomFilter(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(
    BuildContext context,
    List<ClassroomRoomGroup> rooms,
  ) {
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
    if (viewModel.isLoadingSchedule && viewModel.entries.isEmpty) {
      return Center(
        child: AnimatedEllipsis(
          text: '正在查询教室课表',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary(context),
          ),
        ),
      );
    }

    final emptyMessage = viewModel.emptyMessage;
    if (rooms.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          QueryPlaceholderPanel(message: emptyMessage ?? '该日期暂无排课数据'),
          if (viewModel.hasRoomFilter) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: viewModel.clearRoomFilter,
                child: const Text('清除筛选'),
              ),
            ),
          ],
          if (viewModel.isNowMode && viewModel.hasLoaded) ...[
            const SizedBox(height: 12),
            _WholeDayEntry(onTap: () => unawaited(viewModel.showWholeDay())),
          ],
        ],
      );
    }

    return ListView(
      // 换日期 / 换楼栋后回到列表顶部：沿用同一个 Scrollable 会把上一次的
      // 滚动位置带过来，切过去只看到某个教室的第二门课。
      key: ValueKey(
        'rooms-${viewModel.mode}-${viewModel.targetWeek}-${viewModel.selectedBuildingId}',
      ),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        for (var index = 0; index < rooms.length; index++) ...[
          if (index > 0)
            Divider(height: 1, thickness: 0.6, color: AppColors.divider(context)),
          _RoomTile(
            room: rooms[index],
            showNowBadge: viewModel.isNowMode,
            onTap: () => _openRoom(context, rooms[index].roomName),
          ),
        ],
        if (viewModel.isNowMode) ...[
          const SizedBox(height: 10),
          Divider(height: 1, thickness: 0.6, color: AppColors.divider(context)),
          _WholeDayEntry(onTap: () => unawaited(viewModel.showWholeDay())),
        ],
        const SizedBox(height: 14),
        Text(
          '教务只提供「按教学楼」的教室课表；未列出的教室表示该周次没有排课，不等于空闲。',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            height: 1.4,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }

  /// 条件改过之后才出现的「查询」按钮：位置固定在卡片底部，不随列表滚动。
  Widget _buildQueryBar(BuildContext context) {
    if (!viewModel.needsQuery || !viewModel.canQuery) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: viewModel.isLoadingSchedule
              ? null
              : () => unawaited(viewModel.query()),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primaryDeep,
            disabledBackgroundColor: AppColors.divider(context),
            minimumSize: const Size.fromHeight(46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: viewModel.isLoadingSchedule
              ? const AnimatedEllipsis(text: '查询中')
              : const Text('查询'),
        ),
      ),
    );
  }

  /// 结果内的教室号筛选：本地过滤，不发请求。
  Future<void> _openRoomFilter(BuildContext context) async {
    final controller = TextEditingController(text: viewModel.roomFilter);
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '筛选教室',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '输入教室号片段，例如 201 或 I-',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  onSubmitted: (value) => Navigator.of(context).pop(value),
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textPrimary(context),
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '教室号',
                    hintStyle: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textSecondary(context),
                    ),
                    filled: true,
                    fillColor: AppColors.cardSoft(context),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(''),
                        child: const Text('清除'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () =>
                            Navigator.of(context).pop(controller.text),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primaryDeep,
                        ),
                        child: const Text('确定'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (!mounted || result == null) return;
    if (result.trim().isEmpty) {
      viewModel.clearRoomFilter();
    } else {
      viewModel.applyRoomFilter(result);
    }
  }

  void _openRoom(BuildContext context, String roomName) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先在设置中同步学期开始日期')));
      return;
    }
    final current = viewModel.effectiveDate;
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
      await viewModel.pickDate(picked);
    }
  }
}

/// 带标题的方块选择器：标签在上、当前值在下、右侧下拉箭头。
class _SelectorField<T> extends StatelessWidget {
  const _SelectorField({
    required this.label,
    required this.valueText,
    required this.items,
    required this.onChanged,
    this.value,
    this.hint,
  });

  final String label;
  final String? valueText;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final text = valueText ?? hint ?? '';
    final isEmpty = valueText == null;
    return Container(
      height: 84,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 2),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: value,
                isExpanded: true,
                isDense: true,
                // DropdownButton 要求 itemHeight ≥ kMinInteractiveDimension(48)，
                // 小于它会在运行时断言失败（红屏）。
                itemHeight: 48,
                borderRadius: BorderRadius.circular(14),
                dropdownColor: AppColors.dropdownSurface(context),
                icon: Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: AppColors.textSecondary(context),
                ),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: isEmpty
                      ? AppColors.textSecondary(context)
                      : AppColors.textPrimary(context),
                ),
                hint: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                items: items,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 「现在 / 今天 / 明天 / 后天」：选中项是深紫胶囊，未选中是纯文字。
class _ModeTab extends StatelessWidget {
  const _ModeTab({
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
      color: selected ? AppColors.primaryDeep : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          height: 42,
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected
                  ? Colors.white
                  : AppColors.textPrimary(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _CalendarButton extends StatelessWidget {
  const _CalendarButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.divider(context)),
          ),
          child: Icon(
            Icons.calendar_month_rounded,
            size: 18,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }
}

/// 结果区右上角的「筛选」入口：只有查到结果时才出现。
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? AppColors.primaryDeep
        : AppColors.textSecondary(context);
    return Material(
      color: active ? AppColors.placeholderTint(context) : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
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
              Text(
                '筛选',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  const _RoomTile({
    required this.room,
    required this.showNowBadge,
    required this.onTap,
  });

  final ClassroomRoomGroup room;
  final bool showNowBadge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 58,
              height: 46,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: AppColors.placeholderTint(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  room.roomName,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDeep,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var index = 0; index < room.courses.length; index++) ...[
                    if (index > 0) const SizedBox(height: 8),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            room.courses[index].courseName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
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
                    const SizedBox(height: 3),
                    Text(
                      room.courses[index].teacherAndWeeks,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textSecondary(context),
            ),
          ],
        ),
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
        color: isDark
            ? const Color(0xFF2C4A38)
            : const Color(0xFFE6F6EC),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        '上课中',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: isDark
              ? const Color(0xFF8FD9AA)
              : const Color(0xFF2F7D4F),
        ),
      ),
    );
  }
}

/// 「查看全天排课」：居中文字入口，参考教室课表的底部提示样式。
class _WholeDayEntry extends StatelessWidget {
  const _WholeDayEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Column(
            children: [
              Text(
                '查看全天排课',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 3),
              Text(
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
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: [
        QueryPlaceholderPanel(message: message),
        const SizedBox(height: 10),
        Center(
          child: FilledButton.tonal(
            onPressed: onRetry,
            child: const Text('重试'),
          ),
        ),
      ],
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
    final courseColors = <String, Color>{
      for (final entry in entries)
        entry.courseName: allocateCourseColor(
          entry.courseName,
          assignedColors: assignedColors,
          usedColorValues: usedColorValues,
        ),
    };
    final cells = <String, List<ClassroomCourseEntry>>{};
    for (final entry in entries) {
      cells
          .putIfAbsent('${entry.dayIndex}-${entry.sectionGroupIndex}', () => [])
          .add(entry);
    }

    return Scaffold(
      backgroundColor: AppColors.scheduleGridBackground(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text('$roomName 教室课表'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  week == null ? '本周排课' : '第 $week 周',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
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
                  child: entries.isEmpty
                      ? const QueryPlaceholderPanel(message: '该教室本周没有排课')
                      : SingleChildScrollView(
                          child: Column(
                            children: [
                              _buildHeaderRow(context),
                              for (
                                var group = 0;
                                group < classroomSectionSlots.length;
                                group++
                              )
                                _buildGroupRow(context, group, cells, courseColors),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          const SizedBox(width: 50),
          for (final day in scheduleDays)
            Expanded(
              child: Center(
                child: Text(
                  day,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGroupRow(
    BuildContext context,
    int group,
    Map<String, List<ClassroomCourseEntry>> cells,
    Map<String, Color> courseColors,
  ) {
    return SizedBox(
      height: 78,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 50,
            child: Center(
              child: Text(
                classroomSectionSlots[group].label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ),
          for (var day = 0; day < scheduleDays.length; day++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: _ClassroomCell(
                  courses: cells['$day-$group'] ?? const [],
                  courseColors: courseColors,
                  onTap: _showDetail,
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showDetail(BuildContext context, ClassroomCourseEntry entry) {
    final weeks = entry.activeWeeks.isEmpty
        ? '周次未知'
        : _formatWeeks(entry.activeWeeks);
    final sectionLabel = classroomSectionSlots[entry.sectionGroupIndex].label;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.courseName,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 12),
              _DetailLine(label: '教室', value: roomName),
              _DetailLine(
                label: '教师',
                value: entry.teacher.isEmpty ? '未知' : entry.teacher,
              ),
              _DetailLine(
                label: '时间',
                value: '${scheduleDays[entry.dayIndex]} · $sectionLabel',
              ),
              _DetailLine(label: '周次', value: weeks),
              if (entry.classesText.isNotEmpty)
                _DetailLine(label: '班级', value: entry.classesText),
            ],
          ),
        );
      },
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

/// 整周课表里的一个格子：同一天、同一节次组的课程。
class _ClassroomCell extends StatelessWidget {
  const _ClassroomCell({
    required this.courses,
    required this.courseColors,
    required this.onTap,
  });

  final List<ClassroomCourseEntry> courses;
  final Map<String, Color> courseColors;
  final void Function(BuildContext context, ClassroomCourseEntry entry) onTap;

  @override
  Widget build(BuildContext context) {
    if (courses.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: AppColors.divider(context).withValues(alpha: 0.55),
          ),
        ),
      );
    }
    final entry = courses.first;
    final base = courseColors[entry.courseName];
    final color = base == null
        ? AppColors.cardSoft(context)
        : AppColors.courseCardColor(context, base);
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onTap(context, entry),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  entry.courseName,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              if (entry.teacher.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  entry.teacher,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 42,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
