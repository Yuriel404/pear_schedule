import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../app/app_colors.dart';
import '../widgets/app_page.dart';
import '../app/app_scope.dart';
import '../models/schedule_row_height_mode.dart';
import 'calendar_export_page.dart';
import 'campus_tools_page.dart';
import 'exam_score_settings_page.dart';
import 'storage_cleanup_page.dart';
import '../repositories/settings_repository.dart';
import '../widgets/clock_skew_notice.dart';
import '../widgets/data_collection_consent.dart';
import '../widgets/semester_start_date_hint.dart';
import '../widgets/semester_start_date_sync.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        dependencies.settings,
        dependencies.serverClock,
      ]),
      builder: (context, child) {
        final pageChildren = <Widget>[
          if (dependencies.serverClock.isAbnormal)
            ClockSkewWarningCard(offset: dependencies.serverClock.offset),
          const MiuixSmallTitle(
            '课表',
            insideMargin: EdgeInsets.fromLTRB(16, 12, 16, 8),
          ),
          MiuixCard(
            child: Column(
              children: [
                MiuixArrowPreference(
                  title: '学期开始日期',
                  summary: dependencies.settings.semesterStartDate == null
                      ? '未设置'
                      : _formatDate(dependencies.settings.semesterStartDate!),
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SemesterSettingsPage(),
                    ),
                  ),
                ),
                MiuixArrowPreference(
                  title: '课表同步',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ScheduleSyncSettingsPage(),
                      settings: const RouteSettings(
                        name: '/settings/schedule-sync',
                      ),
                    ),
                  ),
                ),
                MiuixArrowPreference(
                  title: '时间轴与网格',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TimelineGridSettingsPage(),
                      settings: const RouteSettings(
                        name: '/settings/timeline-grid',
                      ),
                    ),
                  ),
                ),
                MiuixArrowPreference(
                  title: '课程卡片',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CourseCardSettingsPage(),
                      settings: const RouteSettings(
                        name: '/settings/course-card',
                      ),
                    ),
                  ),
                ),
                MiuixArrowPreference(
                  title: '当前时刻指示',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TodayIndicatorSettingsPage(),
                      settings: const RouteSettings(
                        name: '/settings/today-indicator',
                      ),
                    ),
                  ),
                ),
                MiuixArrowPreference(
                  title: '地点显示',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const LocationDisplaySettingsPage(),
                      settings: const RouteSettings(
                        name: '/settings/location-display',
                      ),
                    ),
                  ),
                ),
                MiuixArrowPreference(
                  title: '导出到日历',
                  onClick: () {
                    AppScope.of(context).diagnostics.addAction('打开导出到日历');
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CalendarExportPage(),
                        settings: const RouteSettings(name: '/calendar-export'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const MiuixSmallTitle(
            '应用',
            insideMargin: EdgeInsets.fromLTRB(16, 12, 16, 8),
          ),
          MiuixCard(
            child: Column(
              children: [
                MiuixArrowPreference(
                  title: '主题',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ThemeSettingsPage(),
                      settings: const RouteSettings(name: '/settings/theme'),
                    ),
                  ),
                ),
                MiuixArrowPreference(
                  title: '考试与成绩提醒',
                  onClick: () {
                    AppScope.of(context).diagnostics.addAction('打开考试与成绩提醒');
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ExamScoreSettingsPage(),
                        settings: const RouteSettings(
                          name: '/settings/exam-score',
                        ),
                      ),
                    );
                  },
                ),
                MiuixArrowPreference(
                  title: '缓存清理',
                  onClick: () {
                    AppScope.of(context).diagnostics.addAction('打开缓存清理');
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StorageCleanupPage(),
                        settings: const RouteSettings(name: '/storage-cleanup'),
                      ),
                    );
                  },
                ),
                MiuixArrowPreference(
                  title: '数据收集与隐私政策',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DataPrivacySettingsPage(),
                      settings: const RouteSettings(
                        name: '/settings/data-privacy',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ];
        return AppPage(
          title: '设置',
          scrollable: true,
          content: (contentPadding) => ListView(
            padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: pageChildren,
          ),
        );
      },
    );
  }
}

class SemesterSettingsPage extends StatelessWidget {
  const SemesterSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        dependencies.settings,
        dependencies.semesterSync,
      ]),
      builder: (context, child) {
        final settings = dependencies.settings;
        final startDate = settings.semesterStartDate;
        final semester = dependencies.schedule.semesterName ?? '';
        final pageChildren = <Widget>[
          MiuixCard(
            child: Column(
              children: [
                MiuixArrowPreference(
                  title: '开始日期',
                  summary: startDate == null ? '未设置' : _formatDate(startDate),
                  onClick: () =>
                      _pickStartDate(context, initialDate: startDate),
                ),
                MiuixArrowPreference(
                  title: '查看校历',
                  onClick: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CampusCalendarPage(),
                      settings: const RouteSettings(name: '/calendar'),
                    ),
                  ),
                ),
                if (startDate != null)
                  MiuixBasicComponent(
                    title: '清除设置',
                    onClick: settings.clearSemesterStartDate,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MiuixCard(
            child: Column(
              children: [
                MiuixSwitchPreference(
                  title: '开学日期同步',
                  summary: '自动比对校历与云端，询问后更新',
                  value: dependencies.semesterSync.enabled,
                  onChanged: dependencies.semesterSync.setEnabled,
                ),
                if (dependencies.semesterSync.enabled)
                  MiuixArrowPreference(
                    title: '同步开学日期',
                    summary: semester.isEmpty
                        ? null
                        : dependencies.semesterSync.sourceLabel(semester),
                    onClick: () => syncSemesterStartDate(
                      context,
                      semester: semester,
                      manual: true,
                    ),
                  ),
                MiuixSwitchPreference(
                  title: '同步完成提示',
                  value: settings.showSyncReadyNotice,
                  onChanged: settings.setShowSyncReadyNotice,
                ),
              ],
            ),
          ),
        ];

        return AppPage(
          title: '学期开始日期',
          scrollable: true,
          content: (contentPadding) => ListView(
            padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: pageChildren,
          ),
        );
      },
    );
  }
}

class DataPrivacySettingsPage extends StatelessWidget {
  const DataPrivacySettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).settings,
    builder: (context, child) {
      final pageChildren = <Widget>[
        MiuixCard(
          child: Column(
            children: [
              MiuixSwitchPreference(
                title: dataCollectionSwitchTitle,
                summary: dataCollectionSwitchDescription,
                value: AppScope.of(context).settings.dataCollectionEnabled,
                onChanged: (value) => _setDataCollection(context, value),
              ),
              MiuixArrowPreference(
                title: '隐私政策',
                onClick: () => _openPrivacyPolicy(context),
              ),
            ],
          ),
        ),
      ];
      return AppPage(
        title: '数据收集与隐私政策',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: pageChildren,
        ),
      );
    },
  );
  void _setDataCollection(BuildContext context, bool value) {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction(value ? '开启数据收集' : '关闭数据收集');
    dependencies.settings.setDataCollectionEnabled(value);
  }

  Future<void> _openPrivacyPolicy(BuildContext context) async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('查看隐私政策', detail: privacyPolicyUrl);
    final ok = await dependencies.links.open(privacyPolicyUrl);
    if (!context.mounted || ok) return;
    dependencies.diagnostics.addAction(
      '查看隐私政策 · 失败',
      detail: privacyPolicyUrl,
      isError: true,
    );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('无法打开隐私政策，请检查网络后重试')));
  }
}

class TodayIndicatorSettingsPage extends StatelessWidget {
  const TodayIndicatorSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).settings,
    builder: (context, child) {
      final settings = AppScope.of(context).settings;
      final pageChildren = <Widget>[
        MiuixCard(
          child: Column(
            children: [
              MiuixSwitchPreference(
                title: '进度横线',
                value: settings.showNowIndicator,
                onChanged: settings.setShowNowIndicator,
                summary: '今天列上随时间下移的横线，标示当前时刻',
              ),
              MiuixSwitchPreference(
                title: '今天列全列底色',
                value: settings.todayColumnTint,
                onChanged: settings.setTodayColumnTint,
                summary: '在「今天」整列铺淡紫色高亮',
              ),
              MiuixBasicComponent(
                title: '进度底色',
                bottomAction: _progressFillTabs(context),
              ),
              MiuixBasicComponent(
                title: '今天列描边',
                bottomAction: _edgeTabs(context),
              ),
            ],
          ),
        ),
      ];

      return AppPage(
        title: '当前时刻指示',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: pageChildren,
        ),
      );
    },
  );
}

class LocationDisplaySettingsPage extends StatelessWidget {
  const LocationDisplaySettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).settings,
    builder: (context, child) {
      final settings = AppScope.of(context).settings;
      final pageChildren = <Widget>[
        MiuixCard(
          child: Column(
            children: [
              MiuixSwitchPreference(
                title: '隐藏地点中的「江阴」',
                value: settings.hideJiangyinInSchedule,
                onChanged: settings.setHideJiangyinInSchedule,
                summary: '课表卡片去掉地点里的「江阴」二字',
              ),
              MiuixSwitchPreference(
                title: '详情页补注教学楼',
                value: settings.showBuildingHintInDetail,
                onChanged: settings.setShowBuildingHintInDetail,
                summary: '罗马数字教室号后补注「南京 第 X 教学楼」',
              ),
            ],
          ),
        ),
      ];

      return AppPage(
        title: '地点显示',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: pageChildren,
        ),
      );
    },
  );
}

class ThemeSettingsPage extends StatelessWidget {
  const ThemeSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).settings,
    builder: (context, child) {
      final pageChildren = <Widget>[
        MiuixCard(
          child: Column(
            children: [
              MiuixBasicComponent(
                title: '深浅色模式',
                bottomAction: _themeModeTabs(context),
              ),
              MiuixBasicComponent(
                title: '提示条样式',
                bottomAction: _snackBarStyleTabs(context),
              ),
            ],
          ),
        ),
      ];

      return AppPage(
        title: '主题',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: pageChildren,
        ),
      );
    },
  );
}

class TimelineGridSettingsPage extends StatelessWidget {
  const TimelineGridSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).settings,
    builder: (context, child) {
      final settings = AppScope.of(context).settings;
      final pageChildren = <Widget>[
        MiuixCard(
          child: Column(
            children: [
              MiuixSwitchPreference(
                title: '显示小节开始时间',
                value: settings.showSectionStartTime,
                onChanged: settings.setShowSectionStartTime,
                summary: '时间轴每节上方显示上课时间（如 08:00）',
              ),
              MiuixSwitchPreference(
                title: '显示小节末尾时间',
                value: settings.showSectionEndTime,
                onChanged: settings.setShowSectionEndTime,
                summary: '时间轴每节下方显示下课时间（如 08:45）',
              ),
              MiuixSwitchPreference(
                title: '网格竖线',
                value: settings.showGridVerticalLines,
                onChanged: settings.setShowGridVerticalLines,
                summary: '显示课表格子之间的竖向分隔线',
              ),
              MiuixSwitchPreference(
                title: '网格横线',
                value: settings.showGridHorizontalLines,
                onChanged: settings.setShowGridHorizontalLines,
                summary: '显示课表格子之间的横向分隔线',
              ),
              _rowHeightSetting(context),
            ],
          ),
        ),
      ];

      return AppPage(
        title: '时间轴与网格',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: pageChildren,
        ),
      );
    },
  );
}

class CourseCardSettingsPage extends StatelessWidget {
  const CourseCardSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).settings,
    builder: (context, child) {
      final settings = AppScope.of(context).settings;
      final pageChildren = <Widget>[
        MiuixCard(
          child: Column(
            children: [
              MiuixSwitchPreference(
                title: '重叠课程偏移',
                value: settings.overlapOffsetEnabled,
                onChanged: settings.setOverlapOffsetEnabled,
                summary: '重叠的课程错位显示，避免互相遮挡',
              ),
              MiuixSwitchPreference(
                title: '备注星标',
                value: settings.showNoteStar,
                onChanged: settings.setShowNoteStar,
                summary: '有备注的课程卡片右上角显示星标',
              ),
              MiuixSwitchPreference(
                title: '显示节次',
                value: settings.showCardSectionRange,
                onChanged: settings.setShowCardSectionRange,
                summary: '课程卡片底部显示「1-2节」；关闭后课程名可用空间更大',
              ),
              MiuixSwitchPreference(
                title: '全角括号转半角',
                value: settings.halfWidthBracketsInSchedule,
                onChanged: settings.setHalfWidthBracketsInSchedule,
                summary: '课表卡片把「（）」显示成「()」，同一行能多放几个字',
              ),
            ],
          ),
        ),
      ];

      return AppPage(
        title: '课程卡片',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: pageChildren,
        ),
      );
    },
  );
}

class ScheduleSyncSettingsPage extends StatelessWidget {
  const ScheduleSyncSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).settings,
    builder: (context, child) {
      final settings = AppScope.of(context).settings;
      final pageChildren = <Widget>[
        MiuixCard(
          child: Column(
            children: [
              MiuixSwitchPreference(
                title: '启动时同步',
                value: settings.syncScheduleOnLaunch,
                onChanged: settings.setSyncScheduleOnLaunch,
                summary: '每次打开应用都联网更新一次课表',
              ),
              MiuixBasicComponent(
                title: '自动更新间隔',
                bottomAction: MiuixTabRowWithContour(
                  tabs: [
                    for (final option in ScheduleSyncInterval.values)
                      option.label,
                  ],
                  selectedTabIndex: ScheduleSyncInterval.values.indexOf(
                    settings.scheduleSyncInterval,
                  ),
                  onTabSelected: (index) => settings.setScheduleSyncInterval(
                    ScheduleSyncInterval.values[index],
                  ),
                ),
              ),
              MiuixBasicComponent(
                title: '上次同步',
                bottomAction: Text(
                  _formatLastSyncTime(settings.lastScheduleSyncAt),
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ];

      return AppPage(
        title: '课表同步',
        scrollable: true,
        content: (contentPadding) => ListView(
          padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: pageChildren,
        ),
      );
    },
  );
}

Future<void> _pickStartDate(
  BuildContext context, {
  required DateTime? initialDate,
}) async {
  await remindSemesterStartRule(
    context,
    semester: AppScope.of(context).schedule.semesterName,
  );
  if (!context.mounted) return;

  final now = DateTime.now();
  final defaultFirst = DateTime(2020, 1, 1);
  final defaultLast = DateTime(2035, 12, 31);
  final firstDate = initialDate != null && initialDate.isBefore(defaultFirst)
      ? DateTime(initialDate.year, 1, 1)
      : defaultFirst;
  final lastDate = initialDate != null && initialDate.isAfter(defaultLast)
      ? DateTime(initialDate.year + 1, 12, 31)
      : defaultLast;
  var safeInitial = initialDate ?? now;
  if (safeInitial.isBefore(firstDate)) safeInitial = firstDate;
  if (safeInitial.isAfter(lastDate)) safeInitial = lastDate;
  final picked = await showDatePicker(
    context: context,
    initialDate: safeInitial,
    firstDate: firstDate,
    lastDate: lastDate,
    helpText: '选择学期开始日期',
    cancelText: '取消',
    confirmText: '确定',
  );
  if (picked == null) {
    return;
  }
  if (!context.mounted) return;
  await AppScope.of(context).settings.setSemesterStartDate(picked);
  if (!context.mounted) return;
  await AppScope.of(
    context,
  ).semesterSync.noteManualSetting(AppScope.of(context).schedule.semesterName);
}

String _formatDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

Widget _rowHeightSetting(BuildContext context) {
  final settings = AppScope.of(context).settings;
  final mode = settings.scheduleRowHeightMode;
  final scale = settings.scheduleRowHeightScale;
  final divisions =
      ((ScheduleRowHeightScale.max - ScheduleRowHeightScale.min) /
              ScheduleRowHeightScale.step)
          .round();
  return MiuixBasicComponent(
    title: '课表行高',
    bottomAction: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          mode.description,
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 14),
        _rowHeightTabs(context),
        if (mode == ScheduleRowHeightMode.custom) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  label: '课表行高',
                  child: MiuixSlider(
                    value: scale,
                    min: ScheduleRowHeightScale.min,
                    max: ScheduleRowHeightScale.max,
                    steps: divisions - 1,
                    onValueChanged: settings.setScheduleRowHeightScale,
                  ),
                ),
              ),
              SizedBox(
                width: 52,
                child: Text(
                  '${scale.toStringAsFixed(1)}×',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

String _formatLastSyncTime(DateTime? time) {
  if (time == null) return '尚未同步';
  final local = time.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.year}-$month-$day $hour:$minute';
}

Widget _rowHeightTabs(BuildContext context) {
  const modes = [
    ScheduleRowHeightMode.adaptive,
    ScheduleRowHeightMode.even,
    ScheduleRowHeightMode.custom,
  ];
  final settings = AppScope.of(context).settings;
  return MiuixTabRowWithContour(
    tabs: [for (final mode in modes) mode.label],
    selectedTabIndex: modes.indexOf(settings.scheduleRowHeightMode),
    onTabSelected: (index) => settings.setScheduleRowHeightMode(modes[index]),
  );
}

Widget _snackBarStyleTabs(BuildContext context) {
  final settings = AppScope.of(context).settings;
  return MiuixTabRowWithContour(
    tabs: const ['Toast', 'SnackBar'],
    selectedTabIndex: settings.floatingSnackBar ? 0 : 1,
    onTabSelected: (index) => settings.setFloatingSnackBar(index == 0),
  );
}

Widget _progressFillTabs(BuildContext context) {
  const options = [('none', '无'), ('solid', '纯色'), ('gradient', '渐变')];
  final settings = AppScope.of(context).settings;
  return MiuixTabRowWithContour(
    tabs: [for (final option in options) option.$2],
    selectedTabIndex: options.indexWhere(
      (option) => option.$1 == settings.progressFillStyle,
    ),
    onTabSelected: (index) => settings.setProgressFillStyle(options[index].$1),
  );
}

Widget _edgeTabs(BuildContext context) {
  const options = [('on', '显示'), ('off', '隐藏'), ('follow', '跟随进度')];
  final settings = AppScope.of(context).settings;
  return MiuixTabRowWithContour(
    tabs: [for (final option in options) option.$2],
    selectedTabIndex: options.indexWhere(
      (option) => option.$1 == settings.todayColumnEdge,
    ),
    onTabSelected: (index) => settings.setTodayColumnEdge(options[index].$1),
  );
}

Widget _themeModeTabs(BuildContext context) {
  const options = [('light', '浅色'), ('dark', '暗色'), ('system', '跟随系统')];
  final settings = AppScope.of(context).settings;
  return MiuixTabRowWithContour(
    tabs: [for (final option in options) option.$2],
    selectedTabIndex: options.indexWhere(
      (option) => option.$1 == settings.themeMode,
    ),
    onTabSelected: (index) => settings.setThemeMode(options[index].$1),
  );
}
