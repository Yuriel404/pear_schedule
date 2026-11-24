import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/course_color_palette.dart';
import '../data/schedule_data.dart';
import '../models/classroom_course_entry.dart';
import '../models/course_block_data.dart';
import '../models/course_color_preference.dart';
import '../models/course_color_override.dart';
import '../viewmodels/classroom_schedule_view_model.dart';
import '../widgets/animated_ellipsis.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/course_code_link.dart';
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
        return Scaffold(
          appBar: AppBar(title: const Text('教室课表')),
          body: SafeArea(
            // 条件区固定、结果区独立滚动：结果多时只构建可见项，避免整页
            // 一次性铺开上百间教室导致的卡顿。
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSelectors(context),
                        const SizedBox(height: 12),
                        _buildTimeRow(context),
                        if (viewModel.isNowMode) ...[
                          const SizedBox(height: 6),
                          Text(
                            viewModel.dateDetail,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ],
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
                        _buildSectionRangeRow(context),
                        if (viewModel.isNowMode) ...[
                          const SizedBox(height: 4),
                          Text(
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
                  const SizedBox(height: 10),
                  Expanded(child: _buildResults(context)),
                  _buildQueryButton(context),
                ],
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
                DropdownMenuItem<String>(
                  value: campus,
                  child: Text(
                    campus,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: viewModel.selectCampus,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: QueryDropdownField<String>(
            label: '教学楼',
            // 记忆里的楼栋可能还没出现在本次列表里（列表加载中），
            // DropdownButton 要求 value 必须命中 items，否则断言失败。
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
  /// 日期不再做文字回显（`10 月 27 日  周二` 那种既占地方又和「今天」重复），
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
          child: Text(
            '至',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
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
  List<DropdownMenuItem<int?>> _sectionRangeItems() {
    return [
      const DropdownMenuItem<int?>(value: null, child: Text('请选择')),
      for (var index = 0; index < classroomSectionTitles.length; index++)
        DropdownMenuItem<int?>(
          value: index,
          child: Text(
            classroomSectionTitles[index],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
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
                fontWeight: FontWeight.w600,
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
            QueryEmptyState(
              icon: _emptyIcon(),
              // 文案唯一来源仍是 ViewModel：这里只补一句「下一步怎么做」，
              // 不另写一份判断，避免两处口径慢慢分叉。
              title: viewModel.emptyMessage ?? '该日期暂无排课数据',
              description: viewModel.selectedBuildingId == null
                  ? '选好校区和教学楼，就能看到当天各教室排了哪些课'
                  : null,
              actionLabel: viewModel.hasAnyFilter ? '清除筛选' : null,
              onAction: viewModel.clearFilters,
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
            Text(
              viewModel.resultTitle,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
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
              separatorBuilder: (context, index) => Divider(
                height: 0.6,
                thickness: 0.6,
                indent: 12,
                endIndent: 12,
                color: AppColors.divider(context),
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

  /// 空态的图标：只用来区分「卡在哪一步」，不参与文案判断——文案的唯一来源
  /// 仍是 [ClassroomScheduleViewModel.emptyMessage]，这里不重复那套条件。
  IconData _emptyIcon() {
    if (!viewModel.isLoggedIn || viewModel.isGraduateAccount) {
      return Icons.lock_outline_rounded;
    }
    if (viewModel.selectedBuildingId == null) {
      return Icons.meeting_room_outlined;
    }
    if (viewModel.semesterStartDate == null) {
      return Icons.event_busy_outlined;
    }
    return Icons.event_available_outlined;
  }

  Widget _buildFootnote(BuildContext context) {
    return Text(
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
    return Material(
      color: busy ? AppColors.divider(context) : AppColors.accentDeep(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: busy ? null : () => unawaited(viewModel.query()),
        child: SizedBox(
          height: 42,
          child: Center(
            child: busy
                ? const AnimatedEllipsis(
                    text: '查询中',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    '查询',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// 「周次 + 星期」入口：与日历并列的另一种选法，最终都折算成一个日期。
  Future<void> _openWeekPicker(BuildContext context) async {
    final startDate = viewModel.semesterStartDate;
    if (startDate == null) return;
    var week = viewModel.effectiveWeek;
    var weekday = viewModel.effectiveWeekday;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.card(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              // 底部再叠一层系统导航栏高度：三键导航机型上「确定」原本会被
              // 系统栏压住点不到。
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                24 + bottomSafePadding(context),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '按周次选择',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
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
                              DropdownMenuItem<int>(
                                value: value,
                                child: Text('第 $value 周'),
                              ),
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
                              DropdownMenuItem<int>(
                                value: value,
                                child: Text(scheduleDays[value - 1]),
                              ),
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
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accentDeep(context),
                        minimumSize: const Size.fromHeight(42),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('确定'),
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
    final controller = TextEditingController(text: viewModel.roomFilter);
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Builder(
          builder: (context) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  20 + bottomSafePadding(context),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '筛选',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '输入教室号片段，只在当前结果里过滤',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: controller,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textPrimary(context),
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '例如 201 或 I-',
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
                        // cardSoft 与白卡只差 2% 亮度，不描边就只剩一行浮着的
                        // hint，用户会以为这里根本没有输入框。
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppColors.divider(context),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: AppColors.divider(context),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop('clear'),
                            child: const Text('清除'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.of(context).pop('apply'),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.accentDeep(context),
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
    final settings = AppScope.of(context).settings;
    final colorIdentity = courseColorIdentityForName(
      courseName: course.courseName,
      teacher: course.teacher,
    );
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    final sectionText = start == end ? '第 $start 节' : '第 $start-$end 节';
    unawaited(
      showCourseDetailSheet(
        context,
        CourseDetailSheetData(
          title: course.courseName,
          color: AppColors.accentDeep(context),
          customColorValue: resolveCourseColorOverrideValue(
            settings.courseColorOverrides,
            colorIdentity,
          ),
          rows: [
            CourseDetailRowData('教室', course.roomName),
            CourseDetailRowData(
              '教师',
              course.teacher.isEmpty ? '未知' : course.teacher,
            ),
            CourseDetailRowData(
              '时间',
              '${scheduleDays[course.dayIndex.clamp(0, scheduleDays.length - 1)]}'
                  '  $sectionText',
            ),
            CourseDetailRowData(
              '周次',
              ClassroomWeekPage._formatWeeks(course.activeWeeks),
            ),
            CourseDetailRowData(
              '课程编号',
              '',
              valueWidget: CourseCodeLink(
                courseName: course.courseName,
                showLabel: false,
                placeholder: '教务未提供课程编号',
              ),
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
        ? AppColors.accentDeep(context)
        : AppColors.textSecondary(context).withValues(alpha: 0.5);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled
            ? AppColors.placeholderTint(context)
            : AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: 44,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: enabled
                    ? AppColors.accentDeep(context)
                    : AppColors.divider(context),
              ),
            ),
            child: icon != null
                ? Icon(icon, size: 18, color: foreground)
                : Text(
                    label ?? '',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
          ),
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
                  ? AppColors.accentDeep(context)
                  : AppColors.divider(context),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? AppColors.accentDeep(context)
                  : AppColors.textPrimary(context),
            ),
          ),
        ),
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
        ? AppColors.accentDeep(context)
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
                  ? AppColors.accentDeep(context)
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
          Material(
            color: AppColors.placeholderTint(context),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onRoomTap,
              child: SizedBox(
                width: 84,
                height: 46,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          room.roomName,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accentDeep(context),
                          ),
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 14,
                      color: AppColors.accentDeep(context),
                    ),
                  ],
                ),
              ),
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
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      course.courseName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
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
              const SizedBox(height: 2),
              Text(
                course.listSubtitle,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary(context),
                ),
              ),
              const SizedBox(height: 2),
              CourseCodeLink(courseName: course.courseName, compact: true),
            ],
          ),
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
        color: isDark ? const Color(0xFF2C4A38) : const Color(0xFFE6F6EC),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        '当前',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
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
                  fontSize: 13.5,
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
    return _Panel(
      child: SizedBox(
        height: 160,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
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

    return Scaffold(
      appBar: AppBar(title: Text('$roomName 教室课表')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                week == null ? '本周排课' : '第 $week 周',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                entries.isEmpty
                    ? '该教室本周没有排课'
                    : '共 ${entries.length} 个课程格  点击格子查看详情',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: blocks.isEmpty
                    ? Center(
                        child: Text(
                          '该教室本周没有排课',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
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
    final settings = AppScope.of(context).settings;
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
          customColorValue: resolveCourseColorOverrideValue(
            settings.courseColorOverrides,
            courseColorIdentity(block),
            dayIndex: block.dayIndex,
            startSection: block.startSection,
          ),
          rows: [
            CourseDetailRowData('教室', roomName),
            CourseDetailRowData(
              '教师',
              block.teacher.isEmpty ? '未知' : block.teacher,
            ),
            CourseDetailRowData(
              '时间',
              '${scheduleDays[block.dayIndex]}  $sectionText'
                  '${clockText.isEmpty ? '' : '  $clockText'}',
            ),
            CourseDetailRowData('周次', _formatWeeks(block.activeWeeks)),
            CourseDetailRowData(
              '课程编号',
              '',
              valueWidget: CourseCodeLink(
                courseCode: block.courseCode,
                courseName: block.title,
                showLabel: false,
                placeholder: '教务未提供课程编号',
              ),
            ),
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
