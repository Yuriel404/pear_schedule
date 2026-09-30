import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../viewmodels/apps_view_model.dart';
import '../models/quick_entry_data.dart';
import '../widgets/build_info_dialog.dart';
import 'background_settings_page.dart';
import 'campus_tools_page.dart';
import 'common_links_page.dart';
import 'custom_courses_page.dart';
import 'exams_page.dart';
import 'free_classrooms_page.dart';
import 'scores_page.dart';
import 'settings_page.dart';
import 'teacher_schedule_page.dart';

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
        final cards = [
          const QuickEntryData(
            '成绩查询',
            Icons.query_stats_rounded,
            Color(0xFFDCCFFF),
          ),
          const QuickEntryData(
            '自定义课程',
            Icons.edit_calendar_outlined,
            Color(0xFFE4D8FF),
          ),
          const QuickEntryData(
            '校园工具',
            Icons.explore_rounded,
            Color(0xFFE7E0FF),
          ),
          const QuickEntryData('常用链接', Icons.link_rounded, Color(0xFFE8E1FF)),
          const QuickEntryData(
            '课表背景',
            Icons.wallpaper_rounded,
            Color(0xFFE8DDFF),
          ),
          if (!viewModel.isGraduateAccount)
            const QuickEntryData(
              '考试安排',
              Icons.fact_check_outlined,
              Color(0xFFD6CCFF),
            ),
          if (!viewModel.isGraduateAccount)
            const QuickEntryData(
              '空闲教室',
              Icons.meeting_room_outlined,
              Color(0xFFF1E7FF),
            ),
          if (!viewModel.isGraduateAccount)
            const QuickEntryData(
              '查找教师课表',
              Icons.person_search_outlined,
              Color(0xFFDCCFFF),
            ),
          const QuickEntryData(
            '设置',
            Icons.settings_outlined,
            Color(0xFFE3D6FF),
          ),
        ];
        final titleColor = AppColors.textPrimary(context);
        final subtitleColor = AppColors.textSecondary(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '应用中心',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: titleColor,
                ),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final maxExtent = constraints.maxWidth >= 1100
                        ? 250.0
                        : constraints.maxWidth >= 760
                        ? 230.0
                        : 220.0;
                    final estimatedCount = constraints.maxWidth < 520
                        ? 2
                        : math.max(
                            2,
                            ((constraints.maxWidth + 16) / (maxExtent + 16))
                                .floor(),
                          );
                    final aspectRatio = constraints.maxWidth >= 760
                        ? 1.34
                        : 1.04;

                    return GridView.builder(
                      itemCount: cards.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: estimatedCount,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 16,
                        childAspectRatio: aspectRatio,
                      ),
                      itemBuilder: (context, index) {
                        final card = cards[index];
                        final iconBackground = AppColors.appIconBackground(
                          context,
                          card.tint,
                        );
                        final iconColor = AppColors.appIconForeground(
                          context,
                          card.tint,
                        );

                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(26),
                            onTap: () => _handleTap(context, card.label),
                            // 隐藏入口：长按「设置」卡片查看构建信息，不影响正常点击。
                            onLongPress: card.label == '设置'
                                ? () => _showBuildInfo(context)
                                : null,
                            child: Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: AppColors.card(context),
                                borderRadius: BorderRadius.circular(26),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      color: iconBackground,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Icon(card.icon, color: iconColor),
                                  ),
                                  const Spacer(),
                                  Text(
                                    card.label,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _subtitle(card.label),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: subtitleColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _subtitle(String label) {
    switch (label) {
      case '成绩查询':
        return viewModel.scores.isEmpty
            ? '登录后按学期查看成绩'
            : viewModel.isLoggedIn
            ? '已同步 ${viewModel.scores.length} 条'
            : '缓存 ${viewModel.scores.length} 条';
      case '课表背景':
        return viewModel.hasScheduleBackground ? '已设置背景图片' : '自定义背景';
      case '自定义课程':
        return viewModel.customCourses.isEmpty
            ? '添加本地课程'
            : '已添加 ${viewModel.customCourses.length} 门';
      case '校园工具':
        return '校园日历与校园地图';
      case '常用链接':
        return '常用链接入口';
      case '考试安排':
        if (viewModel.isGraduateAccount) {
          return '研究生暂未接入';
        }
        return viewModel.exams.isEmpty
            ? '查看考试安排'
            : viewModel.isLoggedIn
            ? '已同步 ${viewModel.exams.length} 场'
            : '缓存 ${viewModel.exams.length} 场';
      case '空闲教室':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        if (!viewModel.hasSemesterStartDate) {
          return '设置开学日期后可用';
        }
        return '空闲教室查询';
      case '查找教师课表':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        return '按教师或课程名蹭课查询';
      case '设置':
        return '常用设置';
      default:
        return '功能入口预留';
    }
  }

  /// 长按「设置」卡片的隐藏入口：展示本机安装版本的构建信息。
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
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ScoresPage()));
      return;
    }

    if (label == '课表背景') {
      opened();
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const BackgroundSettingsPage()),
      );
      return;
    }

    if (label == '自定义课程') {
      opened();
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const CustomCoursesPage()),
      );
      return;
    }

    if (label == '校园工具') {
      opened();
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const CampusToolsPage()));
      return;
    }

    if (label == '常用链接') {
      opened();
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const CommonLinksPage()));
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
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ExamsPage()));
      return;
    }

    if (label == '设置') {
      opened();
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
      return;
    }

    if (label == '查找教师课表') {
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
        ).showSnackBar(const SnackBar(content: Text('研究生系统暂未接入教师课表查询')));
        return;
      }
      opened();
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const TeacherSchedulePage()),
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
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const FreeClassroomsPage()),
      );
      return;
    }

    blocked('入口未接入');
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label 入口已预留')));
  }
}
