import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_page_route.dart';
import '../app/app_scope.dart';
import '../app/feature_entries.dart';
import '../app/motion_spec.dart';
import '../app/runtime_support.dart';
import '../app/window_size.dart';
import '../models/app_center_layout.dart';
import '../models/schedule_row_height_mode.dart';
import '../models/schedule_break_band.dart';
import '../models/nav_bar_style.dart';
import 'backup_page.dart';
import 'calendar_export_page.dart';
import 'campus_tools_page.dart';
import 'course_color_sets_page.dart';
import 'credential_manager_page.dart';
import 'exam_score_settings_page.dart';
import 'network_channel_settings_page.dart';
import 'settings_search_sheet.dart';
import 'storage_cleanup_page.dart';
import 'widget_settings_page.dart';
import 'week_change_settings_page.dart';
import '../repositories/settings_repository.dart';
import '../services/account_center_feature.dart';
import '../widgets/clock_skew_notice.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/data_collection_consent.dart';
import '../widgets/semester_start_date_hint.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_toast.dart';
import '../widgets/desktop/desktop_panel.dart';
import '../widgets/semester_start_date_sync.dart';
import '../widgets/app_color_picker.dart';
import '../widgets/account_center_card.dart';
import '../repositories/feature_guide_store.dart';
import '../data/legal_documents.dart';
import '../data/theme_preset_colors.dart';
import 'consent_document_page.dart';

/// 设置搜索的页面级目的地。
///
/// 设置页本身是长列表，行内开关无法一一建索引；先把「二级设置页」做成可搜索
/// 的入口，用户不必记住它在第几屏。关键词覆盖同义词（主题/配色、备份/恢复等）。
final List<SettingsSearchEntry> _settingsSearchEntries = [
  SettingsSearchEntry(
    label: '使用引导',
    description: '按功能重置首次使用时的操作提示',
    icon: Icons.lightbulb_outline_rounded,
    keywords: const ['引导', '新手', '提示', '操作', '手势', '长按'],
    builder: (_) => const FeatureGuideSettingsPage(),
  ),
  SettingsSearchEntry(
    label: '备份与恢复',
    description: '导出自定义课程、备注、背景图与设置',
    icon: Icons.backup_rounded,
    keywords: const ['备份', '恢复', '导出', '导入', '存档'],
    builder: (_) => const BackupPage(),
  ),
  SettingsSearchEntry(
    label: '课程配色',
    description: '选择、复制或自定义课程颜色方案',
    icon: Icons.palette_outlined,
    keywords: const ['颜色', '配色', '主题色', '课程色'],
    builder: (_) => const CourseColorSetsPage(),
  ),
  SettingsSearchEntry(
    label: '组件设置',
    description: '桌面小组件的显示内容与样式',
    icon: Icons.widgets_outlined,
    keywords: const ['小组件', '桌面', '组件', '主题'],
    builder: (_) => const WidgetSettingsPage(),
  ),
  SettingsSearchEntry(
    label: '网络通道',
    description: '选择访问教务系统的网络通道并自检',
    icon: Icons.wifi_rounded,
    keywords: const ['网络', '通道', '代理', '自检'],
    builder: (_) => const NetworkChannelSettingsPage(),
  ),
  SettingsSearchEntry(
    label: '凭据管理器',
    description: '查看 CASTGC、Cookie 与 ST 状态、日志并手动更新',
    icon: Icons.key_rounded,
    keywords: const ['凭据', '凭证', 'cookie', 'castgc', 'st', '登录', '更新'],
    builder: (_) => const CredentialManagerPage(),
  ),
  SettingsSearchEntry(
    label: '清理存储',
    description: '清理缓存、临时文件与旧日志',
    icon: Icons.cleaning_services_outlined,
    keywords: const ['清理', '缓存', '存储', '空间', '日志'],
    builder: (_) => const StorageCleanupPage(),
  ),
  SettingsSearchEntry(
    label: '考试与成绩设置',
    description: '成绩显示、模拟成绩与考试提醒',
    icon: Icons.fact_check_outlined,
    keywords: const ['成绩', '考试', '模拟', '提醒'],
    builder: (_) => const ExamScoreSettingsPage(),
  ),
  SettingsSearchEntry(
    label: '导出校历',
    description: '把课表导出为日历文件',
    icon: Icons.calendar_month_rounded,
    keywords: const ['校历', '日历', '导出', 'ics'],
    builder: (_) => const CalendarExportPage(),
  ),
  SettingsSearchEntry(
    label: '周次与调课',
    description: '开学日期、单双周与调课设置',
    icon: Icons.date_range_rounded,
    keywords: const ['周次', '开学', '调课', '单双周', '学期'],
    builder: (_) => const WeekChangeSettingsPage(),
  ),
  SettingsSearchEntry(
    label: '地图校历',
    description: '校园日历、校园地图等工具入口',
    icon: Icons.explore_outlined,
    keywords: const ['校园', '地图', '日历', '工具'],
    builder: (_) => const CampusToolsPage(),
  ),
];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// 桌面设置目录的条目。与正文中的七个分组一一对应（下标即锚点）。
class _SettingsDestination {
  const _SettingsDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}

const List<_SettingsDestination> _settingsDestinations = [
  _SettingsDestination('通用', Icons.tune_rounded),
  _SettingsDestination('账号', Icons.badge_outlined),
  _SettingsDestination('网络', Icons.wifi_rounded),
  _SettingsDestination('课表显示', Icons.calendar_view_week_rounded),
  _SettingsDestination('外观与存储', Icons.palette_outlined),
  _SettingsDestination('提醒', Icons.notifications_active_outlined),
  _SettingsDestination('隐私', Icons.privacy_tip_outlined),
];

/// 云端账号分组在 [_settingsDestinations] 中的下标；关闭时整个分组连同目录项隐藏。
const int _accountSectionIndex = 1;

class _SettingsPageState extends State<SettingsPage> {
  /// 桌面双栏：右侧正文自己滚动，左侧目录固定在页面里。
  final ScrollController _scrollController = ScrollController();

  /// 七个分组的锚点。用 GlobalKey 而不是固定偏移：窗口高度、字号和提示条
  /// 显隐都会改变每组的实际位置，算死的偏移迟早对不上。
  final List<GlobalKey> _sectionKeys = List.generate(
    _settingsDestinations.length,
    (_) => GlobalKey(),
  );

  int _activeSection = 0;
  bool _syncScheduled = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 滚轮滚动后下一帧再量锚点位置，避免在布局过程中读 RenderBox。
  void _scheduleActiveSectionSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      _syncActiveSection();
    });
  }

  void _syncActiveSection() {
    if (!mounted) return;
    final threshold = MediaQuery.paddingOf(context).top + kToolbarHeight + 24;
    var next = 0;
    for (var index = 0; index < _sectionKeys.length; index++) {
      final box =
          _sectionKeys[index].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      if (box.localToGlobal(Offset.zero).dy <= threshold) next = index;
    }
    // 最后一组可能因为内容不够高而永远滚不到顶部：只要已经滚到底，就
    // 明确高亮最后一项，否则点「隐私」后高亮会退回上一组。
    if (_scrollController.hasClients) {
      final position = _scrollController.position;
      if (position.maxScrollExtent > 0 &&
          position.pixels >= position.maxScrollExtent - 1) {
        next = _sectionKeys.length - 1;
      }
    }
    if (next != _activeSection) {
      setState(() => _activeSection = next);
    }
  }

  Future<void> _jumpToSection(int index) async {
    final target = _sectionKeys[index].currentContext;
    if (target == null) return;
    if (_activeSection != index) setState(() => _activeSection = index);
    await Scrollable.ensureVisible(
      target,
      alignment: 0.02,
      duration: MotionSpec.durationOf(context, MotionSpec.medium),
      curve: MotionSpec.emphasizedDecelerate,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // 开学日期既可能被本地改动，也可能被云端同步写入：两个来源都要监听。
      listenable: Listenable.merge([
        AppScope.of(context).settings,
        AppScope.of(context).semesterSync,
        // 设备时钟只在"异常状态翻转"时通知一次，不会让本页在浏览时反复重建。
        AppScope.of(context).serverClock,
      ]),
      builder: (context, child) {
        final startDate = AppScope.of(context).settings.semesterStartDate;
        // 未登录时没有学期名，云端同步自然也就无从查起。
        final semester = AppScope.of(context).schedule.semesterName ?? '';
        final cloudSyncEnabled = AppScope.of(context).semesterSync.enabled;
        // 目录只展示可用分组，但 _sectionKeys 仍按完整列表取下标：关闭云端账号
        // 时只是跳过「账号」，后续分组的固定锚点不变。
        final visibleSections = <int>[
          for (var i = 0; i < _settingsDestinations.length; i++)
            if (kAccountCenterEnabled || i != _accountSectionIndex) i,
        ];
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
                _openSearch(context),
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
                _openSearch(context),
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              appBar: AppBar(
                title: const Text('设置'),
                backgroundColor: Colors.transparent,
                actions: [
                  IconButton(
                    tooltip: '搜索设置（Ctrl+F）',
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => _openSearch(context),
                  ),
                ],
              ),
              body: Builder(
                builder: (context) {
                  final desktop =
                      WindowWidth.of(MediaQuery.sizeOf(context).width) ==
                      WindowWidth.large;
                  // 用 SingleChildScrollView + Column 而不是 ListView：桌面目录
                  // 需要能按 GlobalKey 跳到最下面的隐私分组，而 ListView 不会
                  // 构建还没滚到的子项，锚点会是 null。七个分组的设置项不多，
                  // 一次性构建换来的可预测跳转更值。
                  final list = SingleChildScrollView(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      16 + bottomSafePadding(context),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 设备时间异常：常驻状态提示，不提供关闭入口（偏差还在就一直在，
                        // 系统时间改对后自动消失）。提示条那层每天最多一次，这里则是
                        // 用户随时可以回查的"当前差多少"。
                        if (AppScope.of(context).serverClock.isAbnormal) ...[
                          ClockSkewWarningCard(
                            offset: AppScope.of(context).serverClock.offset,
                          ),
                          const SizedBox(height: 16),
                        ],
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppColors.card(context),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadow(context),
                                blurRadius: 18,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '通用设置',
                                key: _sectionKeys[0],
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 20),
                              _buildSettingCard(
                                context,
                                title: '学期开始日期',
                                description: '用于定位当前周次与表头日期',
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      startDate == null
                                          ? '用于同步周次，尚未设置'
                                          : _formatDate(startDate),
                                      style: TextStyle(
                                        color: AppColors.textPrimary(context),
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '建议填写该学期第 1 周星期一的日期。',
                                      style: TextStyle(
                                        color: AppColors.textSecondary(context),
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    // 校历每年不同：不再在设置里复述规则，给一条直达
                                    // 校历图片的入口，让学生对着官方校历核对。
                                    InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () {
                                        AppScope.of(
                                          context,
                                        ).diagnostics.addAction(
                                          '查看校历',
                                          detail: '设置 → 学期开始日期',
                                        );
                                        Navigator.of(context).push(
                                          appPageRoute<void>(
                                            context: context,
                                            builder: (_) =>
                                                const CampusCalendarPage(),
                                            settings: const RouteSettings(
                                              name: '/calendar',
                                            ),
                                          ),
                                        );
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 2,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.calendar_month_rounded,
                                              size: 14,
                                              color: AppColors.accentDeep(
                                                context,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '查看校历',
                                              style: TextStyle(
                                                color: AppColors.accentDeep(
                                                  context,
                                                ),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (semester.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        cloudSyncEnabled
                                            ? '$semester  来源：${AppScope.of(context).semesterSync.sourceLabel(semester)}'
                                            : '$semester  云端同步已关闭',
                                        style: TextStyle(
                                          color: AppColors.textSecondary(
                                            context,
                                          ),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 16),
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton(
                                        onPressed: () => _pickStartDate(
                                          context,
                                          initialDate: startDate,
                                        ),
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              AppColors.accentButtonSurface(
                                                context,
                                              ),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 14,
                                          ),
                                        ),
                                        child: Text(
                                          startDate == null
                                              ? '选择开始日期'
                                              : '修改开始日期',
                                        ),
                                      ),
                                    ),
                                    if (cloudSyncEnabled) ...[
                                      const SizedBox(height: 12),
                                      SizedBox(
                                        width: double.infinity,
                                        child: OutlinedButton(
                                          onPressed: () =>
                                              syncSemesterStartDate(
                                                context,
                                                semester: semester,
                                                manual: true,
                                              ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                AppColors.accentDeep(context),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 14,
                                            ),
                                          ),
                                          // 这个动作比对的是三个来源（教务处教学周历、云端校历与智慧理工教学周历），
                                          // 因此不说"从云端获取"；与开关「云端开学日期同步」同口径。
                                          child: const Text('同步开学日期'),
                                        ),
                                      ),
                                    ],
                                    if (startDate != null) ...[
                                      const SizedBox(height: 12),
                                      SizedBox(
                                        width: double.infinity,
                                        child: OutlinedButton(
                                          onPressed: () async {
                                            // 清除开学日期会改变整份课表的周次换算，
                                            // 误触后只能凭记忆重新填；先确认再执行。
                                            final confirmed =
                                                await showAppConfirmDialog(
                                                  context,
                                                  title: '清除开学日期',
                                                  message:
                                                      '清除后无法按开学日期推算当前周次，课表、周次变化提醒都会受影响。\n可以稍后通过「同步开学日期」或手动填写恢复。',
                                                  confirmLabel: '清除',
                                                );
                                            if (!confirmed ||
                                                !context.mounted) {
                                              return;
                                            }
                                            await AppScope.of(
                                              context,
                                            ).settings.clearSemesterStartDate();
                                          },
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: AppColors.danger(
                                              context,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 14,
                                            ),
                                          ),
                                          child: const Text('清除设置'),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildSwitchCard(
                                context,
                                title: '开学日期同步',
                                description: '自动比对教务处、云端与智慧理工校历，冲突时询问',
                                value: cloudSyncEnabled,
                                onChanged: AppScope.of(
                                  context,
                                ).semesterSync.setEnabled,
                              ),
                              const SizedBox(height: 16),
                              // 重新开启入口：关闭方式除了这里，还有提示条上的
                              // 「不再提醒」——两者写的是同一个偏好，所以放同一组里。
                              _buildSwitchCard(
                                context,
                                title: '同步完成提示',
                                description:
                                    '登录后提示「已读取课表和开学日期」，'
                                    '提示条上的「不再提醒」与这里共用同一个开关',
                                value: AppScope.of(
                                  context,
                                ).settings.showSyncReadyNotice,
                                onChanged: AppScope.of(
                                  context,
                                ).settings.setShowSyncReadyNotice,
                              ),
                              const SizedBox(height: 16),
                              _buildSwitchCard(
                                context,
                                title: '开学日期缺失提示',
                                description:
                                    '某学期各来源都查不到开学日期时，'
                                    '登录后提示去手动设置；'
                                    '提示条上的「不再提示」与这里共用同一个开关',
                                value: AppScope.of(
                                  context,
                                ).settings.showSemesterDateMissingNotice,
                                onChanged: AppScope.of(
                                  context,
                                ).settings.setShowSemesterDateMissingNotice,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (kAccountCenterEnabled) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: AppColors.card(context),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.shadow(context),
                                  blurRadius: 18,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '账号',
                                  key: _sectionKeys[_accountSectionIndex],
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                AccountCenterCard(
                                  controller: AppScope.of(
                                    context,
                                  ).accountCenter,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppColors.card(context),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadow(context),
                                blurRadius: 18,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '网络',
                                key: _sectionKeys[2],
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 20),
                              _buildNavCard(
                                context,
                                title: '网络连接方式',
                                description: '直连、自动或仅 WebVPN，带通道自检',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const NetworkChannelSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/network-channel',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '凭据管理器',
                                description: 'CASTGC / Cookie / ST 的状态、日志与手动更新',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const CredentialManagerPage(),
                                    settings: const RouteSettings(
                                      name: '/credential-manager',
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppColors.card(context),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadow(context),
                                blurRadius: 18,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '课表显示',
                                key: _sectionKeys[3],
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 20),
                              _buildSwitchCard(
                                context,
                                title: '显示姓名学号',
                                description: '课表页顶部显示姓名与学号；关闭后不再显示，分享时也不带出',
                                value: AppScope.of(
                                  context,
                                ).settings.showStudentNameInSchedule,
                                onChanged: (value) async {
                                  final scope = AppScope.of(context);
                                  scope.schedule.hideStudentName = false;
                                  await scope.settings
                                      .setShowStudentNameInSchedule(value);
                                },
                              ),
                              const SizedBox(height: 16),
                              _buildSwitchCard(
                                context,
                                title: '极简课表抬头',
                                description: '周次作主标题，学期作辅助；隐藏同步状态和今天按钮',
                                value: AppScope.of(
                                  context,
                                ).settings.scheduleMinimalHeaderEnabled,
                                onChanged: AppScope.of(
                                  context,
                                ).settings.setScheduleMinimalHeaderEnabled,
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '课表同步',
                                description: '自动更新策略、启动时同步、上次同步时间',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const ScheduleSyncSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/schedule-sync',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '时间轴与网格',
                                description: '小节起止时间、网格横线与竖线',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const TimelineGridSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/timeline-grid',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '课程卡片',
                                description: '重叠课程偏移、备注星标、节次显示',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const CourseCardSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/course-card',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '当前时刻指示',
                                description: '进度横线、全列底色、进度底色、列描边',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const TodayIndicatorSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/today-indicator',
                                    ),
                                  ),
                                ),
                              ),
                              // 桌面小组件与系统通知都是 Android 能力，浏览器里没有；
                              // 入口留着只会让人点进一页全禁用的开关。
                              if (RuntimeSupport.supportsHomeWidget) ...[
                                const SizedBox(height: 16),
                                _buildNavCard(
                                  context,
                                  title: '桌面组件与实时通知',
                                  description: '今日课程、下一节、周课表与状态栏实时通知',
                                  onTap: () => Navigator.of(context).push(
                                    appPageRoute<void>(
                                      context: context,
                                      builder: (_) =>
                                          const WidgetSettingsPage(),
                                      settings: const RouteSettings(
                                        name: '/settings/widgets',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '周次变化提醒',
                                description: '下周新开课、结课与调课',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const WeekChangeSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/week-change',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '地点显示',
                                description: '隐藏「江阴」、补注教学楼',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const LocationDisplaySettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/location-display',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '导出到日历',
                                description: '生成 .ics 日历文件，交给系统日历导入',
                                onTap: () {
                                  AppScope.of(
                                    context,
                                  ).diagnostics.addAction('打开导出到日历');
                                  Navigator.of(context).push(
                                    appPageRoute<void>(
                                      context: context,
                                      builder: (_) =>
                                          const CalendarExportPage(),
                                      settings: const RouteSettings(
                                        name: '/calendar-export',
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppColors.card(context),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadow(context),
                                blurRadius: 18,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '外观与存储',
                                key: _sectionKeys[4],
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 20),
                              _buildNavCard(
                                context,
                                title: '主题',
                                description: '深浅色模式、提示条样式',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) => const ThemeSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/theme',
                                    ),
                                  ),
                                ),
                              ),
                              // 侧边导航形态（宽屏）没有底部导航栏，这一项点进去
                              // 改的也只是手机端的显示，直接在桌面隐藏。
                              if (!WindowWidth.of(
                                MediaQuery.sizeOf(context).width,
                              ).usesSideNavigation) ...[
                                const SizedBox(height: 16),
                                _buildNavCard(
                                  context,
                                  title: '底部导航栏',
                                  description: '悬浮或贴底、内容是否从下方穿过',
                                  onTap: () => Navigator.of(context).push(
                                    appPageRoute<void>(
                                      context: context,
                                      builder: (_) =>
                                          const NavBarSettingsPage(),
                                      settings: const RouteSettings(
                                        name: '/settings/nav-bar',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '应用中心',
                                description: '入口布局与常用置顶',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const AppCenterSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/app-center',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '缓存清理',
                                description: '缓存占用查看、单项或一键清理',
                                onTap: () {
                                  AppScope.of(
                                    context,
                                  ).diagnostics.addAction('打开缓存清理');
                                  Navigator.of(context).push(
                                    appPageRoute<void>(
                                      context: context,
                                      builder: (_) =>
                                          const StorageCleanupPage(),
                                      settings: const RouteSettings(
                                        name: '/storage-cleanup',
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '备份与恢复',
                                description: '导出自定义课程、备注、背景图与设置',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) => const BackupPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/backup',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _buildNavCard(
                                context,
                                title: '使用引导',
                                description: '按功能重置首次使用时的操作提示',
                                onTap: () => Navigator.of(context).push(
                                  appPageRoute<void>(
                                    context: context,
                                    builder: (_) =>
                                        const FeatureGuideSettingsPage(),
                                    settings: const RouteSettings(
                                      name: '/settings/feature-guides',
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        KeyedSubtree(
                          key: _sectionKeys[5],
                          child: _buildAlertCard(context),
                        ),
                        const SizedBox(height: 16),
                        KeyedSubtree(
                          key: _sectionKeys[6],
                          child: _buildPrivacyCard(context),
                        ),
                      ],
                    ),
                  );
                  if (!desktop) {
                    return AppPageBody(maxWidth: 760, child: list);
                  }
                  return AppPageBody(
                    maxWidth: 1120,
                    child: SizedBox.expand(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 目录卡片只占内容高度，不随正文一起拉成整屏高。
                          // Row 用 stretch 让右侧正文有确定高度，这里再用 Align
                          // 把目录放回顶部，避免左栏出现一大块空白。
                          Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: SizedBox(
                                width: 208,
                                child: _SettingsDirectory(
                                  destinations: [
                                    for (final i in visibleSections)
                                      _settingsDestinations[i],
                                  ],
                                  activeIndex: visibleSections.indexOf(
                                    _activeSection,
                                  ),
                                  onSelected: (index) => unawaited(
                                    _jumpToSection(visibleSections[index]),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: NotificationListener<ScrollNotification>(
                              onNotification: (_) {
                                _scheduleActiveSectionSync();
                                return false;
                              },
                              child: list,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openSearch(BuildContext context) async {
    final entry = await showSettingsSearch(context, _settingsSearchEntries);
    if (entry == null || !context.mounted) return;
    await Navigator.of(
      context,
    ).push(appPageRoute<void>(context: context, builder: entry.builder));
  }

  Future<void> _pickStartDate(
    BuildContext context, {
    required DateTime? initialDate,
  }) async {
    // 选日期之前先确认规则（每学期只自动提醒一次，持久化记录）。
    await remindSemesterStartRule(
      context,
      semester: AppScope.of(context).schedule.semesterName,
    );
    if (!context.mounted) return;

    final now = DateTime.now();
    final defaultFirst = DateTime(2020, 1, 1);
    final defaultLast = DateTime(2035, 12, 31);
    // 云端 / 教务处可能同步回很早学期的日期（如 2014-2015-1 的 2014-09-01）。
    // 选择器的范围必须把当前日期包进去：showDatePicker 在 initialDate 越界时
    // 会断言崩溃，表现就是「修改开始日期」点了没反应。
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
    // 这个日期现在是学生自己挑的：之后即使云端换值，也必须先问过才动。
    await AppScope.of(context).semesterSync.noteManualSetting(
      AppScope.of(context).schedule.semesterName,
    );
  }

  String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  /// 「隐私」入口卡片。
  ///
  /// 这里只放一个入口：开关、说明、状态、按钮全部收进二级页。全铺在设置首页
  /// 会让一次滑动里出现四五个与数据收集相关的元素，反而看不清重点；需要决定
  /// 隐私相关设置时，点进去就是完整的一页。
  Widget _buildPrivacyCard(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '隐私',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          _buildNavCard(
            context,
            title: '数据收集与隐私政策',
            description: '数据收集开关与隐私政策全文',
            onTap: () => Navigator.of(context).push(
              appPageRoute<void>(
                context: context,
                builder: (_) => const DataPrivacySettingsPage(),
                settings: const RouteSettings(name: '/settings/data-privacy'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 「提醒」入口卡片：新考试 / 新成绩怎么提醒、要不要在后台定期检查。
  ///
  /// 单独成一张卡片而不是并进「隐私」：两者回答的是不同问题——隐私页管的是
  /// 要不要匿名上报，这里管的是要不要打扰你、要不要在后台替你查一次。
  /// 后台检查的数据只进本机，与数据收集无关。
  Widget _buildAlertCard(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '提醒',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          _buildNavCard(
            context,
            title: '考试与成绩提醒',
            description: '新考试 / 新成绩的提醒方式、后台自动检查与检查记录',
            onTap: () {
              AppScope.of(context).diagnostics.addAction('打开考试与成绩提醒');
              Navigator.of(context).push(
                appPageRoute<void>(
                  context: context,
                  builder: (_) => const ExamScoreSettingsPage(),
                  settings: const RouteSettings(name: '/settings/exam-score'),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 导航行卡片：左侧标题 + 描述，右侧箭头（设置页与二级设置页共用）。
///
/// 原本是设置页的私有方法，隐私二级页也要用同一套样式，故提为顶层函数。
Widget _buildNavCard(
  BuildContext context, {
  required String title,
  required String description,
  required VoidCallback onTap,
}) {
  return Material(
    color: AppColors.cardSoft(context),
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textSecondary(context),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 「数据收集与隐私政策」二级页。
///
/// 这里**只**放与隐私有关的东西：数据收集开关与隐私政策全文。提醒方式与后台
/// 定期检查已搬到「考试与成绩提醒」（[ExamScoreSettingsPage]）——后台检查只把
/// 数据留在本机，和"匿名上报给第三方"不是一回事，混在一页会误导用户。
/// 授权变更后整页重建（监听 settings），所以开关状态总是即时同步。
class DataPrivacySettingsPage extends StatelessWidget {
  const DataPrivacySettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        final enabled = AppScope.of(context).settings.dataCollectionEnabled;
        return Scaffold(
          appBar: AppBar(
            title: const Text('数据收集与隐私政策'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '数据收集',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      dataCollectionSwitchDescription,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchRow(
                      context,
                      title: dataCollectionSwitchTitle,
                      value: enabled,
                      onChanged: (value) => _setDataCollection(context, value),
                    ),
                    const SizedBox(height: 16),
                    _buildNavCard(
                      context,
                      title: '服务条款',
                      description: '定义、账号与凭据、使用规范、责任限制',
                      onTap: () => _openLegalDocument(
                        context,
                        title: '梨课程服务条款',
                        appBarTitle: '服务条款',
                        content: legalTermsText,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildNavCard(
                      context,
                      title: '隐私政策',
                      description: '信息处理、第三方统计、存储与你的权利',
                      onTap: () => _openLegalDocument(
                        context,
                        title: '梨课程隐私政策（Android 客户端）',
                        appBarTitle: '隐私政策',
                        content: legalPrivacyText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 只有标题 + 开关的一行（说明已由页面顶部承担，不重复写第二遍）。
  Widget _buildSwitchRow(
    BuildContext context, {
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            label: title,
            toggled: value,
            child: Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: AppColors.accentDeep(context),
            ),
          ),
        ],
      ),
    );
  }

  /// 切换数据收集授权：留一条操作日志（授权状态属于「事后要能自证」的信息，
  /// 用户问「我什么时候开的」时日志里得有），再交给设置仓库持久化。
  void _setDataCollection(BuildContext context, bool value) {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction(value ? '开启数据收集' : '关闭数据收集');
    dependencies.settings.setDataCollectionEnabled(value);
  }

  /// 切换「后台检查」：落盘之后立刻对齐 WorkManager 的注册状态
  /// （开 → 注册周期任务，关 → 取消）。考试与成绩数据本身不动。
  /// 在应用内查看随包固化的条款；只读模式不产生新的同意记录。
  Future<void> _openLegalDocument(
    BuildContext context, {
    required String title,
    required String appBarTitle,
    required String content,
  }) async {
    AppScope.of(context).diagnostics.addAction('查看$title');
    await showConsentDocumentPage(
      context,
      title: title,
      appBarTitle: appBarTitle,
      content: _withoutLeadingDocumentHeading(content),
      acceptLabel: '关闭',
      readOnly: true,
      showHeader: false,
    );
  }

  /// 正文首行的 `## 文档标题` 与导航栏标题重复时去掉它，只保留标题栏。
  String _withoutLeadingDocumentHeading(String content) {
    final trimmed = content.trimLeft();
    if (!trimmed.startsWith('## ')) return content;
    final end = trimmed.indexOf('\n\n');
    return end == -1 ? content : trimmed.substring(end + 2);
  }
}

Widget _buildCourseColorSchemeCard(BuildContext context) {
  final settings = AppScope.of(context).settings;
  final active = settings.activeCourseColorSet;
  return _buildSettingCard(
    context,
    title: '课程配色',
    description: '单门课程可在详情里按「这门课 / 这一周 / 这一次」单独指定颜色。',
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          appPageRoute<void>(
            context: context,
            builder: (_) => const CourseColorSetsPage(),
            settings: const RouteSettings(name: '/settings/theme/colors'),
          ),
        ),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            color: AppColors.cardSoft(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider(context)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      active.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // 一整条色带比原来「四个小方块」更能看出这套配色的基调：
                    // 四套方案的前四个颜色本来就长得差不多，缩略图几乎没有信息量。
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        children: [
                          for (final color in active.colors.take(14))
                            Expanded(
                              child: Container(
                                height: 14,
                                color: AppColors.isDark(context)
                                    ? AppColors.courseCardColor(
                                        context,
                                        color,
                                        customColorValue: color.toARGB32(),
                                      )
                                    : color,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${active.capacity} 个颜色，共 '
                      '${settings.courseColorSets.length} 套可选',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 通用开关卡片（设置页与二级设置页共用）。
Widget _buildSwitchCard(
  BuildContext context, {
  required String title,
  required String description,
  required bool value,
  required ValueChanged<bool> onChanged,
  bool enabled = true,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
    decoration: BoxDecoration(
      color: AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Semantics(
          label: title,
          toggled: value,
          enabled: enabled,
          child: Switch(
            value: value,
            onChanged: enabled ? onChanged : null,
            activeThumbColor: AppColors.accentDeep(context),
          ),
        ),
      ],
    ),
  );
}

/// 通用自定义控件卡片（设置页与二级设置页共用）。
Widget _buildSettingCard(
  BuildContext context, {
  required String title,
  required String description,
  required Widget child,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 14),
        child,
      ],
    ),
  );
}

/// 「午休 / 晚休格子」设置卡片：常驻细条，或只在有安排时出现。
///
/// 长空档（午休 12:15-14:00、晚休 18:15-19:00）现在可以画成一个带标题的
/// 格子；常驻会占掉一点空间，按需则保持满屏紧凑。常驻时的高度可调，默认
/// 半个小格——有安排时格子仍会按内容长高，这里的值只决定"空着时多高"。
Widget _buildBreakBandCard(BuildContext context) {
  final settings = AppScope.of(context).settings;
  final display = settings.scheduleBreakBandDisplay;
  final height = settings.scheduleBreakBandHeight;
  final divisions =
      ((ScheduleBreakBandMetrics.maxEmptyUnits -
                  ScheduleBreakBandMetrics.minEmptyUnits) /
              ScheduleBreakBandMetrics.emptyUnitStep)
          .round();
  return _buildSettingCard(
    context,
    title: '午休 / 晚休格子',
    description: display.description,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in ScheduleBreakBandDisplay.values)
              ChoiceChip(
                label: Text(option.label),
                selected: option == display,
                onSelected: (_) => settings.setScheduleBreakBandDisplay(option),
                selectedColor: AppColors.accent(
                  context,
                ).withValues(alpha: 0.18),
              ),
          ],
        ),
        // 高度只在「总是显示」下有意义：按需显示时格子由内容决定，
        // 不给一个"看起来能调其实没用"的滑杆。
        if (display == ScheduleBreakBandDisplay.always) ...[
          const SizedBox(height: 14),
          Text(
            '常驻高度',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: height,
                  min: ScheduleBreakBandMetrics.minEmptyUnits,
                  max: ScheduleBreakBandMetrics.maxEmptyUnits,
                  divisions: divisions,
                  label: _breakBandHeightLabel(height),
                  onChanged: settings.setScheduleBreakBandHeight,
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(
                  _breakBandHeightLabel(height),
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
        const SizedBox(height: 14),
        Text(
          '格子底色',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('使用不同色'),
              selected: settings.scheduleBreakBandTint,
              onSelected: (_) => settings.setScheduleBreakBandTint(true),
              selectedColor: AppColors.accent(context).withValues(alpha: 0.18),
            ),
            ChoiceChip(
              label: const Text('颜色一致'),
              selected: !settings.scheduleBreakBandTint,
              onSelected: (_) => settings.setScheduleBreakBandTint(false),
              selectedColor: AppColors.accent(context).withValues(alpha: 0.18),
            ),
          ],
        ),
      ],
    ),
  );
}

/// 格子高度文案：0.5 节 / 0.25 节，不显示无意义的尾零。
String _breakBandHeightLabel(double units) {
  final text = units.toStringAsFixed(2);
  return '${text.endsWith('0') ? text.substring(0, text.length - 1) : text} 节';
}

/// 「课表行高」设置卡片：模式（自适应 / 均分 / 自定义比例）+ 自定义模式下
/// 的倍率。
///
/// 行高决定每一节横格有多高，直接决定课程卡片能显示几行字，所以放在
/// 「时间轴与网格」里，和格子相关的开关挨在一起。
Widget _buildRowHeightCard(BuildContext context) {
  final settings = AppScope.of(context).settings;
  final mode = settings.scheduleRowHeightMode;
  final scale = settings.scheduleRowHeightScale;
  final divisions =
      ((ScheduleRowHeightScale.max - ScheduleRowHeightScale.min) /
              ScheduleRowHeightScale.step)
          .round();
  return _buildSettingCard(
    context,
    title: '课表行高',
    description: mode.description,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _rowHeightChips(context),
        // 倍率只在自定义模式下有意义：自适应模式自己算，不给它一个"看起来
        // 能调其实没用"的滑杆。
        if (mode == ScheduleRowHeightMode.custom) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: scale,
                  min: ScheduleRowHeightScale.min,
                  max: ScheduleRowHeightScale.max,
                  divisions: divisions,
                  label: '${scale.toStringAsFixed(1)}×',
                  onChanged: settings.setScheduleRowHeightScale,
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

/// 课表行高的三个选项：与「进度底色」「今天列描边」同一套 ChoiceChip 样式。
///
/// 用 Wrap 而不是 SegmentedButton：三个选项等宽排下来会把标签挤成两行，
/// Chip 则按内容宽度排列，窄屏上自动换行。
Widget _rowHeightChips(BuildContext context) {
  final settings = AppScope.of(context).settings;
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final mode in const [
        ScheduleRowHeightMode.even,
        ScheduleRowHeightMode.adaptive,
        ScheduleRowHeightMode.custom,
      ])
        ChoiceChip(
          label: Text(mode.label),
          selected: settings.scheduleRowHeightMode == mode,
          onSelected: (_) => settings.setScheduleRowHeightMode(mode),
          selectedColor: AppColors.accent(context).withValues(alpha: 0.18),
        ),
    ],
  );
}

/// 「当前时刻指示」二级设置页。
///
/// 进度横线、今天列全列底色、进度底色与列描边共同决定课表「今天」列如何
/// 标示当前时刻，收进同一页方便对照调整；入口在设置页的「当前时刻指示」卡片。
class TodayIndicatorSettingsPage extends StatelessWidget {
  const TodayIndicatorSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('当前时刻指示'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '今天列指示',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '共同决定「今天」列如何标示当前时刻，可自由组合。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSwitchCard(
                      context,
                      title: '进度横线',
                      description: '今天列上随时间下移的横线，标示当前时刻',
                      value: AppScope.of(context).settings.showNowIndicator,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowNowIndicator,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '今天列全列底色',
                      description: '在「今天」整列铺淡紫色高亮',
                      value: AppScope.of(context).settings.todayColumnTint,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setTodayColumnTint,
                    ),
                    const SizedBox(height: 16),
                    _buildSettingCard(
                      context,
                      title: '进度底色',
                      description: '从列顶铺到当前时刻，线下为裸色',
                      child: _progressFillChips(context),
                    ),
                    const SizedBox(height: 16),
                    _buildSettingCard(
                      context,
                      title: '今天列描边',
                      description: '今天列两侧的紫色描边，可跟随进度',
                      child: _edgeChips(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 进度底色的三个选项。
Widget _progressFillChips(BuildContext context) {
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final option in const [
        ('none', '无'),
        ('solid', '纯色'),
        ('gradient', '渐变'),
      ])
        ChoiceChip(
          label: Text(option.$2),
          selected:
              AppScope.of(context).settings.progressFillStyle == option.$1,
          onSelected: (_) =>
              AppScope.of(context).settings.setProgressFillStyle(option.$1),
          selectedColor: AppColors.accent(context).withValues(alpha: 0.18),
        ),
    ],
  );
}

/// 今天列描边的三个选项。
Widget _edgeChips(BuildContext context) {
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final option in const [
        ('on', '显示'),
        ('off', '隐藏'),
        ('follow', '跟随进度'),
      ])
        ChoiceChip(
          label: Text(option.$2),
          selected: AppScope.of(context).settings.todayColumnEdge == option.$1,
          onSelected: (_) =>
              AppScope.of(context).settings.setTodayColumnEdge(option.$1),
          selectedColor: AppColors.accent(context).withValues(alpha: 0.18),
        ),
    ],
  );
}

/// 「地点显示」二级设置页。
///
/// 两个与课程地点展示相关的选项收进同一页：课表卡片上的精简与详情页的补注。
class LocationDisplaySettingsPage extends StatelessWidget {
  const LocationDisplaySettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('地点显示'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '课程地点',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSwitchCard(
                      context,
                      title: '隐藏地点中的「江阴」',
                      description: '课表卡片去掉地点里的「江阴」二字',
                      value: AppScope.of(
                        context,
                      ).settings.hideJiangyinInSchedule,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setHideJiangyinInSchedule,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '详情页补注教学楼',
                      description: '罗马数字教室号后补注「南京 第 X 教学楼」',
                      value: AppScope.of(
                        context,
                      ).settings.showBuildingHintInDetail,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowBuildingHintInDetail,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 「底部导航栏」二级设置页。
///
/// 两个开关管两件事：导航条长什么样（悬浮胶囊 / 贴底一条），以及内容能不能
/// 从它下方穿过。后者只在悬浮样式下有意义——贴底一条本来就占布局空间。
class NavBarSettingsPage extends StatelessWidget {
  const NavBarSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        final settings = AppScope.of(context).settings;
        final style = settings.navBarStyle;
        // 均分模式要求「刚好一屏、不出滚动条」，内容必须停在导航栏上方——
        // 这时不允许把穿透打开（打开后最后几节会被胶囊永久压住且滑不上来）。
        final forceAboveNavBar =
            style == NavBarStyle.floating &&
            settings.scheduleRowHeightMode == ScheduleRowHeightMode.even;
        return Scaffold(
          appBar: AppBar(
            title: const Text('底部导航栏'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '导航条',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '底栏的形态与内容的关系。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSettingCard(
                      context,
                      title: '样式',
                      description: style.description,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final option in NavBarStyle.values)
                                ChoiceChip(
                                  label: Text(option.label),
                                  selected: option == style,
                                  onSelected: (_) =>
                                      settings.setNavBarStyle(option),
                                  selectedColor: AppColors.accent(
                                    context,
                                  ).withValues(alpha: 0.18),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    // 贴底一条本来就占底部空间，这一项只对悬浮样式有意义。
                    if (style == NavBarStyle.floating)
                      _buildSwitchCard(
                        context,
                        title: '内容延伸到导航栏下方',
                        description: forceAboveNavBar
                            ? '均分模式不出现滚动，内容必须停在导航栏上方。'
                            : '关闭后，课表最下方最低只到导航栏上方。',
                        value: settings.contentUnderNavBar,
                        onChanged: settings.setContentUnderNavBar,
                        enabled: !forceAboveNavBar,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class FeatureGuideSettingsPage extends StatefulWidget {
  const FeatureGuideSettingsPage({super.key});

  @override
  State<FeatureGuideSettingsPage> createState() =>
      _FeatureGuideSettingsPageState();
}

class _FeatureGuideSettingsPageState extends State<FeatureGuideSettingsPage> {
  bool _loaded = false;
  final Map<String, bool> _seen = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final store = AppScope.of(context).featureGuides;
    for (final feature in FeatureGuideStore.features) {
      _seen[feature.key] = await store.hasSeen(feature.key);
    }
    if (!mounted) return;
    setState(() => _loaded = true);
  }

  Future<void> _reset(String feature) async {
    await AppScope.of(context).featureGuides.reset(feature);
    if (!mounted) return;
    setState(() => _seen[feature] = false);
  }

  Future<void> _resetAll() async {
    await AppScope.of(context).featureGuides.resetAll();
    if (!mounted) return;
    setState(() {
      for (final feature in FeatureGuideStore.features) {
        _seen[feature.key] = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('使用引导'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + bottomSafePadding(context),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: _loaded ? _resetAll : null,
              child: const Text('全部重置'),
            ),
          ),
          const SizedBox(height: 12),
          for (final feature in FeatureGuideStore.features)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            feature.value,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            !_loaded
                                ? '读取中…'
                                : (_seen[feature.key] ?? false)
                                ? '已显示过'
                                : '尚未显示',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _loaded
                          ? () => _reset(feature.key)
                          : null,
                      child: const Text('重置'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 「应用中心」二级设置页。
///
/// 只放「布局」和「常用」两件事。布局在应用中心的编辑态里也能改，这里是为了
/// 让不习惯长按的人有个常规入口；两处读写同一个存档键。
class AppCenterSettingsPage extends StatelessWidget {
  const AppCenterSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        final settings = AppScope.of(context).settings;
        final layout = settings.appCenterLayout;
        final favorites = [
          for (final id in settings.appCenterFavorites)
            if (featureEntryById(id) != null) featureEntryById(id)!,
        ];
        return Scaffold(
          appBar: AppBar(
            title: const Text('应用中心'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '布局',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      layout.description,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final option in AppCenterLayout.values)
                          ChoiceChip(
                            label: Text(option.label),
                            selected: option == layout,
                            onSelected: (_) =>
                                settings.setAppCenterLayout(option),
                            selectedColor: AppColors.accent(
                              context,
                            ).withValues(alpha: 0.18),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: AppColors.divider(context),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      '常用',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      favorites.isEmpty
                          ? '还没有常用入口，在应用中心点「编辑」后点星标即可加入。'
                          : '常用入口固定显示在应用中心最上面，最多 ${SettingsRepository.maxAppCenterFavorites} 个。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    if (favorites.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in favorites)
                            InputChip(
                              label: Text(entry.data.label),
                              onDeleted: () {
                                final next = List<String>.of(
                                  settings.appCenterFavorites,
                                )..remove(entry.id);
                                settings.setAppCenterFavorites(next);
                              },
                              deleteIcon: const Icon(
                                Icons.close_rounded,
                                size: 16,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 「主题」二级设置页。
///
/// 包含三项外观设置：深浅色模式、主题色与提示条的弹出形态。
/// 主题色与提示条样式都写进主题（ColorScheme / snackBarTheme）全局生效，
/// 所有项都即时生效并持久化。
/// 后续再有主题相关的选项（字号等）也放进这一页。
class ThemeSettingsPage extends StatelessWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('主题'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '外观',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '更改后立即生效并记住选择；提示条颜色自动跟随深浅色主题取反。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSettingCard(
                      context,
                      title: '深浅色模式',
                      description: '默认跟随系统，随系统的深浅色设置自动切换。',
                      child: _themeModeChips(context),
                    ),
                    const SizedBox(height: 16),
                    _buildThemeColorCard(context),
                    const SizedBox(height: 16),
                    _buildSettingCard(
                      context,
                      title: '提示条样式',
                      description:
                          '应用内所有提示（保存结果、复制成功、开学日期同步'
                          '提醒等）统一使用同一种形态：Toast 悬浮在内容上方，'
                          'SnackBar 贴底并撑满宽度。',
                      child: _snackBarStyleChips(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 「主题色」卡片：预设色板 + 任意取色 + 恢复默认。
///
/// 数据管道已由 `themeSeedColor` 接通：选中即写入，app.dart 监听 settings
/// 后用这颗 seed 重建 ColorScheme，全局立即生效。只有一份 seed，浅色与深色
/// 主题各自 fromSeed 生成自己的方案。
Widget _buildThemeColorCard(BuildContext context) {
  final settings = AppScope.of(context).settings;
  final seed = settings.themeSeedColor;
  final isDefault = seed == null;
  final effectiveColor = isDefault ? AppColors.primary : Color(seed);
  final isPreset =
      !isDefault && themePresetColors.any((preset) => preset.value == seed);
  final currentLabel = isDefault
      ? '默认'
      : isPreset
      ? themePresetColors.firstWhere((preset) => preset.value == seed).label
      : '自定义';

  return _buildSettingCard(
    context,
    title: '主题色',
    description: '更改后立即生效并记住选择。',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '浅色与深色主题会基于同一颜色分别生成主题方案。',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _themeColorSwatch(
              context,
              color: AppColors.primary,
              label: '默认',
              selected: isDefault,
              onTap: () => settings.setThemeSeedColor(null),
            ),
            for (final preset in themePresetColors)
              _themeColorSwatch(
                context,
                color: Color(preset.value),
                label: preset.label,
                selected: seed == preset.value,
                onTap: () => settings.setThemeSeedColor(preset.value),
              ),
            ActionChip(
              avatar: const Icon(Icons.colorize_rounded, size: 16),
              label: const Text('自定义'),
              onPressed: () async {
                final picked = await showAppColorPicker(
                  context,
                  initial: effectiveColor,
                  title: '自定义主题色',
                );
                if (picked != null && context.mounted) {
                  await settings.setThemeSeedColor(picked.toARGB32());
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '当前：$currentLabel · '
          '#${effectiveColor.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 11.5,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

/// 单个圆形色块；勾选标记按底色亮度自动取黑/白，保证任何色值都看得清。
Widget _themeColorSwatch(
  BuildContext context, {
  required Color color,
  required String label,
  required bool selected,
  required VoidCallback onTap,
}) {
  final onColor = ThemeData.estimateBrightnessForColor(color) == Brightness.dark
      ? Colors.white
      : Colors.black87;
  return Tooltip(
    message: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: MotionSpec.durationOf(context, MotionSpec.micro),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? AppColors.textPrimary(context)
                : AppColors.divider(context),
            width: selected ? 2.5 : 1,
          ),
        ),
        child: selected
            ? Icon(Icons.check_rounded, size: 18, color: onColor)
            : null,
      ),
    ),
  );
}

/// 深浅色模式的三个选项。
Widget _themeModeChips(BuildContext context) {
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final option in const [
        ('light', '浅色'),
        ('dark', '暗色'),
        ('system', '跟随系统'),
      ])
        ChoiceChip(
          label: Text(option.$2),
          selected: AppScope.of(context).settings.themeMode == option.$1,
          onSelected: (_) =>
              AppScope.of(context).settings.setThemeMode(option.$1),
          selectedColor: AppColors.accent(context).withValues(alpha: 0.18),
        ),
    ],
  );
}

/// 提示条样式的两个选项。
Widget _snackBarStyleChips(BuildContext context) {
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      // floating = Toast：悬浮于内容上方的小条；fixed = SnackBar：贴底并撑满宽度。
      // 存储字段仍叫 floatingSnackBar（见 SettingsRepository），改名只动展示文案，
      // 免得动到已持久化的偏好键。
      for (final option in const [('floating', 'Toast'), ('fixed', 'SnackBar')])
        ChoiceChip(
          label: Text(option.$2),
          selected:
              AppScope.of(context).settings.floatingSnackBar ==
              (option.$1 == 'floating'),
          onSelected: (_) =>
              _applySnackBarStyle(context, option.$1 == 'floating'),
          selectedColor: AppColors.accent(context).withValues(alpha: 0.18),
        ),
    ],
  );
}

/// 切换提示条样式，并立刻用新样式弹一条。
///
/// 光改一个开关，用户没有任何办法知道「Toast」和「SnackBar」差在哪，只能
/// 等下次别处弹提示时碰运气。切完马上弹一条，样式差异当场可见。
Future<void> _applySnackBarStyle(BuildContext context, bool floating) async {
  final settings = AppScope.of(context).settings;
  final messenger = ScaffoldMessenger.of(context);
  await settings.setFloatingSnackBar(floating);
  AppToast.showOn(
    messenger,
    floating ? '提示：现在是 Toast，悬浮在内容上方' : '提示：现在是 SnackBar，贴底并撑满宽度',
    duration: const Duration(milliseconds: 2200),
  );
}

/// 「时间轴与网格」二级设置页。
///
/// 课表格子线条与时间标注：小节起止时间、网格横竖线。
class TimelineGridSettingsPage extends StatelessWidget {
  const TimelineGridSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('时间轴与网格'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '时间轴与网格',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '课表时间轴的标注与格子分隔线。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSwitchCard(
                      context,
                      title: '显示小节开始时间',
                      description: '时间轴每节上方显示上课时间（如 08:00）',
                      value: AppScope.of(context).settings.showSectionStartTime,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowSectionStartTime,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '显示小节末尾时间',
                      description: '时间轴每节下方显示下课时间（如 08:45）',
                      value: AppScope.of(context).settings.showSectionEndTime,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowSectionEndTime,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '网格竖线',
                      description: '显示课表格子之间的竖向分隔线',
                      value: AppScope.of(
                        context,
                      ).settings.showGridVerticalLines,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowGridVerticalLines,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '网格横线',
                      description: '显示课表格子之间的横向分隔线',
                      value: AppScope.of(
                        context,
                      ).settings.showGridHorizontalLines,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowGridHorizontalLines,
                    ),
                    const SizedBox(height: 16),
                    _buildBreakBandCard(context),
                    const SizedBox(height: 16),
                    _buildRowHeightCard(context),
                    const SizedBox(height: 16),
                    // 均分模式整表刚好一屏、没有滚动区间，这一项不生效：
                    // 与其留一个点了没反应的开关，不如直接禁用并说明。
                    _buildSwitchCard(
                      context,
                      title: '允许课表向上多滚动',
                      description:
                          AppScope.of(context).settings.scheduleRowHeightMode ==
                              ScheduleRowHeightMode.even
                          ? '均分模式刚好铺满一屏、不出现滚动，这一项不生效。'
                          : '末尾的课可以继续上滑到屏幕中部，给最后几节留出阅读空间。',
                      value: AppScope.of(context).settings.scheduleExtraScroll,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setScheduleExtraScroll,
                      enabled:
                          AppScope.of(context).settings.scheduleRowHeightMode !=
                          ScheduleRowHeightMode.even,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 「课程卡片」二级设置页。
///
/// 课程块的呈现行为：重叠错位、备注星标与节次行。
class CourseCardSettingsPage extends StatelessWidget {
  const CourseCardSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('课程卡片'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '课程卡片',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '课程块的呈现行为。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildCourseColorSchemeCard(context),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '重叠课程偏移',
                      description: '重叠的课程错位显示，避免互相遮挡',
                      value: AppScope.of(context).settings.overlapOffsetEnabled,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setOverlapOffsetEnabled,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '备注星标',
                      description: '有备注的课程卡片右上角显示星标',
                      value: AppScope.of(context).settings.showNoteStar,
                      onChanged: AppScope.of(context).settings.setShowNoteStar,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '显示节次',
                      description: '课程卡片底部显示「1-2节」；关闭后课程名可用空间更大',
                      value: AppScope.of(context).settings.showCardSectionRange,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowCardSectionRange,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '全角括号转半角',
                      description: '课表卡片把「（）」显示成「()」，同一行能多放几个字',
                      value: AppScope.of(
                        context,
                      ).settings.halfWidthBracketsInSchedule,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setHalfWidthBracketsInSchedule,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '使用缩写',
                      description:
                          '课表卡片、桌面小组件和课程提醒把高频课程显示为「毛概」「高数」等；详情、成绩与大纲仍显示全名',
                      value: AppScope.of(
                        context,
                      ).settings.useCourseAbbreviations,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setUseCourseAbbreviations,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 「课表同步」二级设置页。
///
/// 教务课表在开学前 1~2 周频繁变动，退补选结束后基本稳定。这里让用户决定应用
/// 何时自动更新课表：默认「不自动更新」——本地已有本学期课表时不主动联网打扰
/// 教务处；也可开启「启动时同步」或按 1/3/7 天的间隔更新。无论怎么设置，
/// 手动刷新（下拉、按钮）始终可用。
class ScheduleSyncSettingsPage extends StatelessWidget {
  const ScheduleSyncSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        final settings = AppScope.of(context).settings;
        return Scaffold(
          appBar: AppBar(
            title: const Text('课表同步'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '课表同步',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '默认本地已有本学期课表时不再自动更新；没有课表时会立即拉取。'
                      '随时可以下拉刷新或点按钮手动更新。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSwitchCard(
                      context,
                      title: '启动时同步',
                      description: '每次打开应用都联网更新一次课表',
                      value: settings.syncScheduleOnLaunch,
                      onChanged: settings.setSyncScheduleOnLaunch,
                    ),
                    const SizedBox(height: 16),
                    _buildSettingCard(
                      context,
                      title: '自动更新间隔',
                      description: '距上次同步超过所选间隔后，打开应用会自动更新课表',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in ScheduleSyncInterval.values)
                            ChoiceChip(
                              label: Text(option.label),
                              selected: settings.scheduleSyncInterval == option,
                              onSelected: (_) =>
                                  settings.setScheduleSyncInterval(option),
                              selectedColor: AppColors.accent(
                                context,
                              ).withValues(alpha: 0.18),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildSettingCard(
                      context,
                      title: '上次同步',
                      description: '手动或自动更新课表成功的时间',
                      child: Text(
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
            ],
          ),
        );
      },
    );
  }
}

/// 把「上次同步时间」格式化为本地时间的可读文本；为空时提示尚未同步。
String _formatLastSyncTime(DateTime? time) {
  if (time == null) return '尚未同步';
  final local = time.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.year}-$month-$day $hour:$minute';
}

/// 桌面设置页左侧的分组目录。
///
/// 固定在页面里，不随右侧正文滚走；点击后滚动到对应分组。当前分组依据
/// 正文滚动位置高亮，与点击跳转共用同一套 0..6 下标。
class _SettingsDirectory extends StatelessWidget {
  const _SettingsDirectory({
    required this.destinations,
    required this.activeIndex,
    required this.onSelected,
  });

  final List<_SettingsDestination> destinations;
  final int activeIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return DesktopPanel(
      elevated: true,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              '设置目录',
              style: TextStyle(
                color: secondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (var index = 0; index < destinations.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: _SettingsDirectoryItem(
                destination: destinations[index],
                selected: index == activeIndex,
                onTap: () => onSelected(index),
              ),
            ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Divider(
              height: 1,
              thickness: 1,
              color: AppColors.divider(context).withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 15, color: secondary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Ctrl+F 搜索设置',
                    style: TextStyle(color: secondary, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsDirectoryItem extends StatelessWidget {
  const _SettingsDirectoryItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _SettingsDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? AppColors.accentDeep(context)
        : AppColors.textSecondary(context);
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          hoverColor: AppColors.accentTint(
            context,
          ).withValues(alpha: AppColors.isDark(context) ? 0.14 : 0.5),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.accentTint(context)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(destination.icon, size: 18, color: ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected
                          ? AppColors.textPrimary(context)
                          : AppColors.textSecondary(context),
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
}
