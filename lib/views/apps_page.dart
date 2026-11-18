import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/feature_entries.dart';
import '../services/external_link_service.dart';
import 'schedule_share_page.dart';
import 'semester_report_page.dart';
import 'webvpn_page.dart';
import '../app/deferred_navigation.dart';
import '../viewmodels/apps_view_model.dart';
import '../models/quick_entry_data.dart';
import '../widgets/build_info_dialog.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/text_fit.dart';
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
import 'ilibrary_page.dart' deferred as ilibrary_page;
import 'lost_found_page.dart' deferred as lost_found_page;
import 'scores_page.dart' deferred as scores_page;
import 'settings_page.dart' deferred as settings_page;
import 'teacher_schedule_page.dart' deferred as teacher_schedule_page;
import 'zxzx_consult_page.dart' deferred as zxzx_consult_page;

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
        // 图标底色/前景统一走 AppColors，卡片本身不再携带各自的色值。
        // 功能清单在 feature_entries.dart 里维护：加功能不用改这个文件。
        final cards = [
          for (final entry in featureEntries)
            if (isFeatureVisible(
              entry,
              isGraduate: viewModel.isGraduateAccount,
            ))
              entry.data,
        ];
        final titleColor = AppColors.textPrimary(context);
        final subtitleColor = AppColors.textSecondary(context);
        final iconBackground = AppColors.appIconBackground(context);
        final iconColor = AppColors.appIconForeground(context);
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
                    // 卡片观感上按固定比例长；但文字需要更多高度时必须让位给文字：
                    // 副标题在窄屏会折成两行（「校园日历与校园地图」在 360dp 上就是
                    // 两行），系统字体放大后行高也会变。以前写死比例，这些情况下
                    // 卡片底部就会把文字挤出去（RenderFlex overflow）。
                    final preferredAspectRatio = constraints.maxWidth >= 760
                        ? 1.34
                        : 1.04;
                    const crossAxisSpacing = 16.0;
                    final tileWidth =
                        (constraints.maxWidth -
                            crossAxisSpacing * (estimatedCount - 1)) /
                        estimatedCount;
                    final tileHeight = math.max(
                      tileWidth / preferredAspectRatio,
                      _cardContentMinHeight(
                        context,
                        cards: cards,
                        tileWidth: tileWidth,
                      ),
                    );

                    return GridView.builder(
                      itemCount: cards.length,
                      // 悬浮导航条不占布局空间，网格要自己把最后一行顶上来，
                      // 否则滚到底时最后一排卡片会被压在胶囊下面。
                      padding: EdgeInsets.only(
                        bottom: floatingNavBarInset(context),
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: estimatedCount,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: crossAxisSpacing,
                        mainAxisExtent: tileHeight,
                      ),
                      itemBuilder: (context, index) {
                        final card = cards[index];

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
                              padding: const EdgeInsets.all(_cardPadding),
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
                                    maxLines: _maxCardLabelLines,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: _cardTextGap),
                                  Text(
                                    _subtitle(card.label),
                                    maxLines: _maxCardSubtitleLines,
                                    overflow: TextOverflow.ellipsis,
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
      case '成绩学分':
        return viewModel.scores.isEmpty
            ? '登录后按学期查看成绩'
            : viewModel.isLoggedIn
            ? '已同步 ${viewModel.scores.length} 条'
            : '缓存 ${viewModel.scores.length} 条';
      case '选课情况汇总':
        return viewModel.isLoggedIn ? '按课程性质汇总已修课程' : '登录后可用';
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
      case 'WebVPN':
        return '校外访问校内资源';
      case '课表协作':
        return '和同学互换课表，找共同空闲';
      case 'i图书馆':
        return '馆藏查询与研讨室预约';
      case '失物招领':
        return '看看最近丢了什么、捡到什么';
      case '师生服务平台':
        return '向部门提问，查常见问题';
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
      case '教室课表':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        if (!viewModel.hasSemesterStartDate) {
          return '设置开学日期后可用';
        }
        return '查看教室正在上什么课';
      case '教师课表':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        return '按教师姓名查其课表';
      case '学期报告':
        return '看看这学期的难度与数据';
      case '课程查询':
        if (!viewModel.isLoggedIn) {
          return '登录后可用';
        }
        return '查询课程上课时间和地点';
      case '设置':
        return '常用设置';
      default:
        return '功能入口预留';
    }
  }

  /// 卡片内容所需的最小高度：图标固定，文字按实测算行（含系统字体缩放）。
  ///
  /// 取「最长的那张卡」来定高度，卡片于是跟着变高，而不是把文字挤出卡片底部。
  /// 与 [text_fit] 处理课表卡片同一个思路：先量后画。
  double _cardContentMinHeight(
    BuildContext context, {
    required List<QuickEntryData> cards,
    required double tileWidth,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    // 与卡片里 Text 的真实字体对齐：Text 会把 style 合并到 DefaultTextStyle 上。
    final baseStyle = DefaultTextStyle.of(context).style;
    final labelStyle = baseStyle.merge(
      const TextStyle(fontWeight: FontWeight.w700),
    );
    final subtitleStyle = baseStyle.merge(const TextStyle(fontSize: 13));
    final labelLineHeight = measureLineHeight(
      style: labelStyle,
      textScaler: scaler,
      textDirection: textDirection,
    );
    final subtitleLineHeight = measureLineHeight(
      style: subtitleStyle,
      textScaler: scaler,
      textDirection: textDirection,
    );
    final textWidth = tileWidth - _cardPadding * 2;
    var maxTextHeight = 0.0;
    for (final card in cards) {
      final labelLines = measureNeededLines(
        text: card.label,
        style: labelStyle,
        maxWidth: textWidth,
        textScaler: scaler,
        textDirection: textDirection,
      ).clamp(1, _maxCardLabelLines);
      final subtitleLines = measureNeededLines(
        text: _subtitle(card.label),
        style: subtitleStyle,
        maxWidth: textWidth,
        textScaler: scaler,
        textDirection: textDirection,
      ).clamp(1, _maxCardSubtitleLines);
      maxTextHeight = math.max(
        maxTextHeight,
        labelLines * labelLineHeight +
            _cardTextGap +
            subtitleLines * subtitleLineHeight,
      );
    }
    return _cardPadding * 2 +
        _cardIconExtent +
        _cardIconTextGap +
        maxTextHeight;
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

    // 失物招领与师生服务平台跑在 ehall 上：接口不带 CORS 头、登录态又是
    // ehall 域的 Cookie，浏览器里直连不了（同源代理的白名单也没有放行它们）。
    // Web 端直接把人送到学校官方页面，由那边自己完成 CAS 登录。
    if (kIsWeb) {
      final webUrl = featureWebUrl(label);
      if (webUrl != null) {
        final messenger = ScaffoldMessenger.of(context);
        diagnostics.addAction('打开 $label', detail: 'Web 端改为打开官方页面');
        unawaited(() async {
          final ok = await ExternalLinkService().open(Uri.parse(webUrl));
          if (ok) return;
          messenger.showSnackBar(
            const SnackBar(content: Text('没有打开官方页面，请允许浏览器打开新标签页')),
          );
        }());
        return;
      }
    }

    if (label == '成绩学分') {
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

    if (label == 'i图书馆') {
      // 图书馆相关的工具收在一个入口下：馆藏查询 + 研讨室预约。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: ilibrary_page.loadLibrary,
          path: '/library',
          builder: () => ilibrary_page.ILibraryPage(),
        ),
      );
      return;
    }

    if (label == '选课情况汇总') {
      // 与成绩学分同一套拦截：需要教务成绩，未登录时只允许看缓存。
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

    if (label == '失物招领') {
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: lost_found_page.loadLibrary,
          path: '/lost-found',
          builder: () => lost_found_page.LostFoundPage(),
        ),
      );
      return;
    }

    if (label == '师生服务平台') {
      // 与失物招领同为 ehall 旧门户的微应用，需要已登录的统一身份认证会话；
      // 未登录时进页面由页面自己给出提示。
      opened();
      unawaited(
        pushDeferredPage(
          context,
          load: zxzx_consult_page.loadLibrary,
          path: '/zxzx-consult',
          builder: () => zxzx_consult_page.ZxzxConsultPage(),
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

    if (label == '课表协作') {
      opened();
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const ScheduleSharePage()),
        ),
      );
      return;
    }

    if (label == 'WebVPN') {
      opened();
      unawaited(
        Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const WebVpnPage())),
      );
      return;
    }

    if (label == '学期报告') {
      // 纯本地计算，用缓存课表也能生成，不要求登录。
      opened();
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SemesterReportPage()),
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

/// 卡片内边距，与卡片 `Container` 的 padding 共用同一个值。
const double _cardPadding = 18;

/// 卡片图标块的边长。
const double _cardIconExtent = 52;

/// 图标与文字块之间至少留出的空隙。
const double _cardIconTextGap = 8;

/// 卡片标题与副标题之间的间距。
const double _cardTextGap = 6;

/// 标题最多显示几行。
const int _maxCardLabelLines = 2;

/// 副标题最多显示几行。
///
/// 行数上限是兜底：宽度与字体缩放都在正常范围内时，卡片会自己变高把文字放下；
/// 只有到了极端字号才会用省略号收场，任何情况下都不让文字溢出卡片。
const int _maxCardSubtitleLines = 2;
