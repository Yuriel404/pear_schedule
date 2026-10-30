import '../widgets/app_text.dart';
import '../widgets/app_preference.dart';
import '../widgets/app_arrow_preference.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_messages.dart';
import '../widgets/app_tab_row.dart';
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_miuix/miuix.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../widgets/app_page.dart';
import '../app/app_scope.dart';
import '../app/deferred_navigation.dart';
import '../services/screenshot_watch.dart';
import '../viewmodels/schedule_view_model.dart';
import '../data/schedule_data.dart';
// 设置页与自定义课程编辑器都只在用户点开时才用得到，改成 deferred 导入：
// Web 端会被切到独立 chunk，首屏少下一块（自定义课程编辑器同时被课表网格引用，
// 见 lib/widgets/schedule_grid.dart）。
import 'custom_courses_page.dart' deferred as custom_courses_page;
import 'settings_page.dart' deferred as settings_page;
import '../widgets/schedule_grid.dart';
import '../widgets/screenshot_privacy_hint.dart';
import '../widgets/semester_start_date_hint.dart';
import '../widgets/week_selector.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  late final ScheduleViewModel viewModel = AppScope.of(context).schedule;

  @override
  void initState() {
    super.initState();
    unawaited(ScreenshotWatch.instance.add(_handleScreenshot));
  }

  @override
  void dispose() {
    ScreenshotWatch.instance.remove(_handleScreenshot);
    super.dispose();
  }

  /// 截屏时提醒：只有这一页在最上层、且姓名 / 学号确实露着才提示。
  ///
  /// 用户点头像旁的「眼睛」隐藏之后就不再提示——那时截图里本来也没有能识别
  /// 身份的东西，再提醒只是噪音。
  void _handleScreenshot() {
    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final hasName = viewModel.studentName != null;
    final hidden = viewModel.hideStudentName;
    debugPrint(
      '[screenshot] schedule: current=$isCurrent hasName=$hasName hidden=$hidden',
    );
    if (!isCurrent) return;
    if (hidden || !hasName) return;
    showScreenshotPrivacyHint(context);
  }

  void _changeWeek(int delta) {
    if (delta == 0) {
      return;
    }
    final nextWeek = (viewModel.selectedWeek + delta)
        .clamp(ScheduleViewModel.minWeek, ScheduleViewModel.maxWeek)
        .toInt();
    if (nextWeek == viewModel.selectedWeek) {
      final messenger = AppMessages.maybeOf(context);
      messenger?.show(
        viewModel.selectedWeek == ScheduleViewModel.minWeek
            ? '已经是第 1 周'
            : '已经是第 25 周',
        duration: const Duration(milliseconds: 900),
      );
      return;
    }
    viewModel.changeWeek(delta);
    AppScope.of(
      context,
    ).diagnostics.addAction('切换周次', detail: '第 ${viewModel.selectedWeek} 周');
  }

  Future<void> _openCustomCourseEditorAtSlot(
    int dayIndex,
    int startSection,
  ) async {
    AppScope.of(context).diagnostics.addAction(
      '长按课表空白处',
      detail: '添加自定义课程（星期${dayIndex + 1} · 第${startSection + 1}节起）',
    );
    // 编辑器所在的库是延迟加载的（Web 端独立 chunk）：先把 chunk 拉下来再打开。
    // Android 上没有 chunk 概念，这一步立即完成，行为与原来一致。
    await custom_courses_page.loadLibrary();
    if (!mounted) return;
    await custom_courses_page.openCustomCourseEditor(
      context,
      initialDayIndex: dayIndex,
      initialStartSection: startSection,
      initialWeeks: [viewModel.selectedWeek],
      useDialog: true,
    );
  }

  /// 下拉刷新：与个人页「重新同步课表与成绩」按钮走同一条通路
  /// （`LoginViewModel.resync`），即「用户主动发起」级别——不加随机前导延时，
  /// 课表、考试、成绩一起重新拉取一遍。
  ///
  /// 结果无论成败都给一句提示：下拉手势没有别的反馈渠道，而同步失败时界面
  /// 仍会继续展示本地缓存，不说的话看起来跟刷新成功一模一样。
  Future<void> _handleRefresh() async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('下拉刷新课表');
    void show(String message) {
      AppMessages.maybeOf(
        context,
      )?.show(message, duration: const Duration(seconds: 2));
    }

    // 已经有一轮同步在跑（冷启动自动同步、上一次下拉）时 resync 会直接返回，
    // 既没有新的成功也没有新的失败，不能当成「已更新」来提示。
    if (dependencies.login.isLoading) {
      show('正在同步中，请稍候');
      return;
    }
    // 本地没有账号密码（未登录 / 已退出）时无从同步，提示去登录页。
    if (!dependencies.login.hasSavedCredentials) {
      show('请先登录教务系统');
      return;
    }
    await dependencies.login.resync();
    if (!mounted) return;
    final error = dependencies.login.lastError;
    show(error == null ? '课表已同步' : '同步失败：$error');
  }

  Future<void> _openSemesterStartDateSettings() async {
    AppScope.of(context).diagnostics.addAction('打开设置', detail: '设置学期开始日期');
    // 周次推算全靠这个日期，进设置前先把取值规则说清楚（每学期提醒一次）。
    await remindSemesterStartRule(context, semester: viewModel.semesterName);
    if (!mounted) return;
    await pushDeferredPage(
      context,
      load: settings_page.loadLibrary,
      path: '/settings',
      builder: () => settings_page.SettingsPage(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final allCourses = [
          ...viewModel.scheduleCourses,
          ...viewModel.examCourses(),
        ];
        final visibleCourses = viewModel.visibleCourses(allCourses);
        final scheduleBackgroundBytes = viewModel.scheduleBackgroundBytes;
        final scheduleBackgroundOpacity = viewModel.scheduleBackgroundOpacity;
        final hasCachedOnlineSchedule =
            !viewModel.isLoggedIn && viewModel.hasLiveData;
        final showLoginHint = !viewModel.isLoggedIn && allCourses.isEmpty;
        final showEmptyHint = allCourses.isEmpty && !showLoginHint;
        final headerDates = viewModel.showWholeSemester
            ? null
            : viewModel.headerDates();
        final highlightedDayIndex = viewModel.showWholeSemester
            ? null
            : viewModel.highlightedDayIndex();
        final semesterLabel = viewModel.semesterName ?? '本地自定义课表';
        return AppPage(
          title: '课表',
          resizeToAvoidBottomInset: false,
          showBack: false,
          maxContentWidth: 1200,
          content: (contentPadding) => Padding(
            padding: contentPadding,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
              child: Column(
                children: [
                  MiuixCard(
                    child: Column(
                      children: [
                        AppPreference(
                          title: hasCachedOnlineSchedule
                              ? '$semesterLabel（缓存）'
                              : semesterLabel,
                          summary: viewModel.studentName == null
                              ? null
                              : viewModel.hideStudentName
                              ? _maskValue(viewModel.studentName!)
                              : viewModel.studentName,
                          endActions: [
                            if (viewModel.studentName != null)
                              MiuixTooltipBox(
                                semanticLabel: viewModel.hideStudentName
                                    ? '显示姓名'
                                    : '隐藏姓名',
                                tooltip: (context, scope) => MiuixPlainTooltip(
                                  scope: scope,
                                  child: AppText(
                                    viewModel.hideStudentName ? '显示姓名' : '隐藏姓名',
                                  ),
                                ),
                                child: MiuixIconButton(
                                  onPressed: () {
                                    viewModel.hideStudentName =
                                        !viewModel.hideStudentName;
                                    AppScope.of(context).diagnostics.addAction(
                                      viewModel.hideStudentName
                                          ? '隐藏学号姓名'
                                          : '显示学号姓名',
                                    );
                                  },
                                  child: Icon(
                                    viewModel.hideStudentName
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                ),
                              ),
                            if (hasCachedOnlineSchedule && viewModel.isSyncing)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: MiuixCircularProgressIndicator(),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: Row(
                            children: [
                              Flexible(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 260,
                                  ),
                                  child: AppTabRow(
                                    tabs: const ['单周', '整学期'],
                                    minWidth: 64,
                                    selectedTabIndex:
                                        viewModel.showWholeSemester ? 1 : 0,
                                    onTabSelected: (index) {
                                      if (showLoginHint) return;
                                      viewModel.showWholeSemester = index == 1;
                                      AppScope.of(
                                        context,
                                      ).diagnostics.addAction(
                                        viewModel.showWholeSemester
                                            ? '切换为整学期课表'
                                            : '切换为单周课表',
                                      );
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 140,
                                child: WeekSelector(
                                  compact: true,
                                  value: viewModel.selectedWeek,
                                  minWeek: ScheduleViewModel.minWeek,
                                  maxWeek: ScheduleViewModel.maxWeek,
                                  onChanged:
                                      showLoginHint ||
                                          viewModel.showWholeSemester
                                      ? null
                                      : (week) => _changeWeek(
                                          week - viewModel.selectedWeek,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!viewModel.hasSemesterStartDate) ...[
                    const SizedBox(height: 8),
                    MiuixCard(
                      child: AppArrowPreference(
                        title: '设置开学日期',
                        startAction: const Icon(Icons.event_available_rounded),
                        onClick: _openSemesterStartDateSettings,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Expanded(
                    child: ClipPath(
                      clipper: const ShapeBorderClipper(
                        shape: MiuixSquircleBorder(cornerRadius: 16),
                      ),
                      child: MiuixCard(
                        child: showLoginHint
                            ? _SchedulePlaceholder(
                                icon: Icons.lock_outline_rounded,
                                title: '请先登录教务系统',
                                message: '登录成功后显示当前周课表。',
                                backgroundOverlay:
                                    scheduleBackgroundBytes != null,
                                onRefresh: _handleRefresh,
                              )
                            : showEmptyHint
                            ? _SchedulePlaceholder(
                                icon: Icons.calendar_month_outlined,
                                title: '暂无课表数据',
                                message: '当前账号还没有同步到课表内容，请稍后重新同步。',
                                backgroundOverlay:
                                    scheduleBackgroundBytes != null,
                                onRefresh: _handleRefresh,
                              )
                            : GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragEnd: (details) {
                                  if (viewModel.showWholeSemester) {
                                    return;
                                  }
                                  final velocity = details.primaryVelocity ?? 0;
                                  if (velocity.abs() < 250) {
                                    return;
                                  }
                                  _changeWeek(velocity < 0 ? 1 : -1);
                                },
                                child: ScheduleGrid(
                                  days: scheduleDays,
                                  headerDates: headerDates,
                                  highlightedDayIndex: highlightedDayIndex,
                                  times: scheduleTimes,
                                  endTimes: scheduleEndTimes,
                                  courses: visibleCourses,
                                  // 整学期视图没有单一周次，此时备注按“全部周次”处理。
                                  currentWeek: viewModel.showWholeSemester
                                      ? null
                                      : viewModel.selectedWeek,
                                  onEmptySlotLongPress:
                                      _openCustomCourseEditorAtSlot,
                                  backgroundImageBytes: scheduleBackgroundBytes,
                                  backgroundImageOpacity:
                                      scheduleBackgroundOpacity,
                                  onRefresh: _handleRefresh,
                                  transitionKey: viewModel.selectedWeek,
                                  transitionDirection:
                                      viewModel.weekTransitionDirection,
                                ),
                              ),
                      ),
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

  String _maskValue(String value) {
    if (value.isEmpty) {
      return '';
    }
    return List.filled(value.length, '*').join();
  }
}

class _SchedulePlaceholder extends StatelessWidget {
  const _SchedulePlaceholder({
    required this.icon,
    required this.title,
    required this.message,
    required this.backgroundOverlay,
    required this.onRefresh,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool backgroundOverlay;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: backgroundOverlay ? AppColors.scheduleOverlay(context) : null,
      // 占位内容本身不可滚动，这里补一层「只能下拉」的滚动视图：高度撑满卡片
      // 以便内容继续垂直居中，下拉产生的 overscroll 交给 RefreshIndicator。
      child: AppRefresh(
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 42, color: AppColors.accent(context)),
                        const SizedBox(height: 14),
                        AppText(
                          title,
                          textAlign: TextAlign.center,
                          style: AppTypography.headline.copyWith(
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 8),
                        AppText(
                          message,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
