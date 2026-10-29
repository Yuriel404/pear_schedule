import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../widgets/app_page.dart';
import '../app/app_scope.dart';
import '../app/deferred_navigation.dart';
import '../viewmodels/apps_view_model.dart';
import '../models/quick_entry_data.dart';
import '../widgets/build_info_dialog.dart';
// 下面这些页面只有点进去才用得到，改成 deferred 导入：Web 端 dart2js 会把它们
// 切到独立 chunk，首屏的 main.dart.js 因此少下一块（移动端无 chunk，loadLibrary
// 立即完成，行为不变）。跳转统一走 pushDeferredPage。
//
// 例外：`campus_tools_page` 没有 deferred——`settings_page` 里也直接引用了它，
// 而同一个库不能既被延迟导入又被普通导入，所以它留在主 chunk 里。
import 'background_settings_page.dart' deferred as background_settings_page;
import 'campus_tools_page.dart';
import 'classroom_schedule_page.dart' deferred as classroom_schedule_page;
import 'common_links_page.dart' deferred as common_links_page;
import 'course_location_page.dart' deferred as course_location_page;
import 'course_selection_page.dart' deferred as course_selection_page;
import 'custom_courses_page.dart' deferred as custom_courses_page;
import 'exams_page.dart' deferred as exams_page;
import 'free_classrooms_page.dart' deferred as free_classrooms_page;
import 'scores_page.dart' deferred as scores_page;
import 'settings_page.dart' deferred as settings_page;
import 'teacher_schedule_page.dart' deferred as teacher_schedule_page;

class AppsPage extends StatefulWidget {
  const AppsPage({super.key});
  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  late final AppsViewModel viewModel = AppScope.of(context).apps;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final groups = [
          (
            '教务',
            [
              const QuickEntryData('成绩查询', Icons.query_stats_rounded),
              if (!viewModel.isGraduateAccount) ...[
                const QuickEntryData('选课情况汇总', Icons.checklist_rounded),
                const QuickEntryData('考试安排', Icons.fact_check_outlined),
                const QuickEntryData('空闲教室', Icons.meeting_room_outlined),
                const QuickEntryData('教室课表', Icons.view_week_outlined),
                const QuickEntryData('教师课表', Icons.person_search_outlined),
                const QuickEntryData('课程查询', Icons.place_outlined),
              ],
            ],
          ),
          (
            '课程',
            const [
              QuickEntryData('自定义课程', Icons.edit_calendar_outlined),
              QuickEntryData('课表背景', Icons.wallpaper_rounded),
            ],
          ),
          (
            '校园',
            const [
              QuickEntryData('校园工具', Icons.explore_rounded),
              QuickEntryData('常用链接', Icons.link_rounded),
            ],
          ),
        ];
        final pageChildren = <Widget>[
          for (final (title, entries) in groups) ...[
            MiuixSmallTitle(
              title,
              insideMargin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            ),
            MiuixCard(
              child: Column(
                children: [
                  for (final entry in entries)
                    MiuixArrowPreference(
                      title: entry.label,
                      summary: _subtitle(entry.label),
                      startAction: Icon(
                        entry.icon,
                        color: MiuixTheme.of(context).colors.primary,
                      ),
                      onClick: () => _handleTap(context, entry.label),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ];

        return AppPage(
          title: '应用',
          showBack: false,
          maxContentWidth: 720,
          actions: [
            Tooltip(
              message: '设置',
              child: GestureDetector(
                onLongPress: () => _showBuildInfo(context),
                child: MiuixIconButton(
                  onPressed: () => _handleTap(context, '设置'),
                  child: const Icon(Icons.settings_outlined),
                ),
              ),
            ),
          ],
          scrollable: true,
          content: (contentPadding) => ListView(
            padding: contentPadding + const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: pageChildren,
          ),
        );
      },
    );
  }

  String? _subtitle(String label) => switch (label) {
    '成绩查询' when viewModel.scores.isNotEmpty => '${viewModel.scores.length} 条',
    '考试安排' when viewModel.exams.isNotEmpty => '${viewModel.exams.length} 场',
    '自定义课程' when viewModel.customCourses.isNotEmpty =>
      '${viewModel.customCourses.length} 门',
    '课表背景' when viewModel.hasScheduleBackground => '已设置',
    _ => null,
  };

  Future<void> _showBuildInfo(BuildContext context) async {
    final scope = AppScope.of(context);
    scope.diagnostics.addAction('长按「设置」', detail: '查看构建信息');
    final info = await scope.buildInfo.load();
    if (!context.mounted) return;
    await showBuildInfoDialog(context, info);
  }

  void _handleTap(BuildContext context, String label) {
    // 每次点击只记一条：进入页面记为操作，被拦截则把原因一起记下来，
    // 这样“点了没反应”的反馈能直接从日志里看出来。
    final diagnostics = AppScope.of(context).diagnostics;
    void opened() => diagnostics.addAction('打开 $label');
    void blocked(String reason) =>
        diagnostics.addAction('打开 $label', detail: reason, isError: true);

    if (label == '成绩查询') {
      if (!viewModel.isLoggedIn && !viewModel.hasScoresCache) {
        blocked('未登录且无缓存，已提示先登录');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先登录教务系统')));
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: scores_page.loadLibrary,
          path: '/scores',
          builder: () => scores_page.ScoresPage(),
        ),
      );
      return;
    }

    if (label == '选课情况汇总') {
      // 与成绩查询同一套拦截：需要教务成绩，未登录时只允许看缓存。
      if (!viewModel.isLoggedIn && !viewModel.hasScoresCache) {
        blocked('未登录且无缓存，已提示先登录');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先登录教务系统')));
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: course_selection_page.loadLibrary,
          path: '/course-selection',
          builder: () => course_selection_page.CourseSelectionPage(),
        ),
      );
      return;
    }

    if (label == '课表背景') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: background_settings_page.loadLibrary,
          path: '/schedule-background',
          builder: () => background_settings_page.BackgroundSettingsPage(),
        ),
      );
      return;
    }

    if (label == '自定义课程') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: custom_courses_page.loadLibrary,
          path: '/custom-courses',
          builder: () => custom_courses_page.CustomCoursesPage(),
        ),
      );
      return;
    }

    if (label == '校园工具') {
      opened();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const CampusToolsPage(),
          settings: const RouteSettings(name: '/campus-tools'),
        ),
      );
      return;
    }

    if (label == '常用链接') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: common_links_page.loadLibrary,
          path: '/common-links',
          builder: () => common_links_page.CommonLinksPage(),
        ),
      );
      return;
    }

    if (label == '考试安排') {
      if (viewModel.isGraduateAccount) {
        blocked('研究生账号暂未接入');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('研究生系统暂未接入考试安排')));
        return;
      }
      if (!viewModel.isLoggedIn && !viewModel.hasExamsCache) {
        blocked('未登录且无缓存，已提示先登录');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先登录教务系统')));
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: exams_page.loadLibrary,
          path: '/exams',
          builder: () => exams_page.ExamsPage(),
        ),
      );
      return;
    }

    if (label == '设置') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: settings_page.loadLibrary,
          path: '/settings',
          builder: () => settings_page.SettingsPage(),
        ),
      );
      return;
    }

    if (label == '教师课表') {
      // 该功能必须登录才能查（接口要教务会话），但页面本身可以在未登录时打开
      // 并给出提示——这里只是省掉一次必然失败的请求。
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先登录教务系统')));
        return;
      }
      if (viewModel.isGraduateAccount) {
        blocked('研究生账号暂未接入');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('研究生系统暂未接入教师课表')));
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: teacher_schedule_page.loadLibrary,
          path: '/teacher-schedule',
          builder: () => teacher_schedule_page.TeacherSchedulePage(),
        ),
      );
      return;
    }

    if (label == '课程查询') {
      // 与「教师课表」同一套拦截：两个接口都要已登录的本科教务会话。
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先登录教务系统')));
        return;
      }
      if (viewModel.isGraduateAccount) {
        blocked('研究生账号暂未接入');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('研究生系统暂未接入上课地点查询')));
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: course_location_page.loadLibrary,
          path: '/course-location',
          builder: () => course_location_page.CourseLocationPage(),
        ),
      );
      return;
    }

    if (label == '教室课表') {
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先登录教务系统')));
        return;
      }
      if (!viewModel.hasSemesterStartDate) {
        blocked('未设置开学日期，已提示先设置');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先设置开学日期')));
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: classroom_schedule_page.loadLibrary,
          path: '/classroom-schedule',
          builder: () => classroom_schedule_page.ClassroomSchedulePage(),
        ),
      );
      return;
    }

    if (label == '空闲教室') {
      if (!viewModel.isLoggedIn) {
        blocked('未登录，已提示先登录');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先登录教务系统')));
        return;
      }
      if (!viewModel.hasSemesterStartDate) {
        blocked('未设置开学日期，已提示先设置');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请先设置开学日期')));
        return;
      }
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: free_classrooms_page.loadLibrary,
          path: '/free-classrooms',
          builder: () => free_classrooms_page.FreeClassroomsPage(),
        ),
      );
      return;
    }

    blocked('入口未接入');
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label 入口已预留')));
  }
}
