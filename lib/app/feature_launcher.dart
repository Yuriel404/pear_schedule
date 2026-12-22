import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/external_link_service.dart';
import '../views/campus_tools_page.dart';
import '../views/schedule_share_page.dart';
import '../views/semester_report_page.dart';
import '../views/share_code_page.dart';
import '../views/webvpn_page.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/dorm_energy_consent.dart';
import 'account_navigation.dart';
import 'app_scope.dart';
import 'deferred_navigation.dart';
import 'evaluation_navigation.dart';
import 'feature_entries.dart';
import '../views/background_settings_page.dart'
    deferred as background_settings_page;
import '../views/calculator_page.dart' deferred as calculator_page;
import '../views/classroom_schedule_page.dart'
    deferred as classroom_schedule_page;
import '../views/common_links_page.dart' deferred as common_links_page;
import '../views/course_location_page.dart' deferred as course_location_page;
import '../views/course_selection_page.dart' deferred as course_selection_page;
import '../views/custom_courses_page.dart' deferred as custom_courses_page;
import '../views/agenda_page.dart' deferred as agenda_page;
import '../views/dorm_energy_page.dart' deferred as dorm_energy_page;
import '../views/employment_info_page.dart' deferred as employment_info_page;
import '../views/exams_page.dart' deferred as exams_page;
import '../views/experiment_page.dart' deferred as experiment_page;
import '../views/free_classrooms_page.dart' deferred as free_classrooms_page;
import '../views/ilibrary_page.dart' deferred as ilibrary_page;
import '../views/jwc_notices_page.dart' deferred as jwc_notices_page;
import '../views/lost_found_page.dart' deferred as lost_found_page;
import '../views/mentor_info_page.dart' deferred as mentor_info_page;
import '../views/pomodoro_page.dart' deferred as pomodoro_page;
import '../views/scores_page.dart' deferred as scores_page;
import '../views/settings_page.dart' deferred as settings_page;
import '../views/teacher_schedule_page.dart' deferred as teacher_schedule_page;
import '../views/zxzx_consult_page.dart' deferred as zxzx_consult_page;

/// 应用中心各入口的统一打开逻辑。
///
/// 应用中心与桌面侧边栏固定应用共用这一份分发：登录态拦截、延迟加载、
/// 研究生限制和 Web 端降级都只维护一处。入口数据来自 [featureEntries]。

void openFeatureEntry(BuildContext context, FeatureEntry entry) {
  final label = entry.data.label;
  final appScope = AppScope.of(context);
  final viewModel = appScope.apps;
  final diagnostics = appScope.diagnostics;
  // 每次点击只记一条：进入页面记为操作，被拦截则把原因一起记下来，
  // 这样“点了没反应”的反馈能直接从日志里看出来。
  void opened() => diagnostics.addAction('打开 $label');
  void blocked(String reason) =>
      diagnostics.addAction('打开 $label', detail: reason, isError: true);

  // 失物招领与师生服务平台跑在 ehall 上：接口不带 CORS 头、登录态又是
  // ehall 域的 Cookie，浏览器里直连不了（同源代理的白名单也没有放行它们）。
  // Web 端直接把人送到学校官方页面，由那边自己完成 CAS 登录。
  if (kIsWeb) {
    final webUrl = featureWebUrl(label);
    if (webUrl != null) {
      diagnostics.addAction('打开 $label', detail: 'Web 端改为打开官方页面');
      unawaited(() async {
        final ok = await ExternalLinkService().open(Uri.parse(webUrl));
        if (ok) return;
        if (!context.mounted) return;
        AppToast.show(context, '没有打开官方页面，请允许浏览器打开新标签页');
      }());
      return;
    }
  }

  if (label == '成绩学分') {
    if (!viewModel.isLoggedIn && !viewModel.hasScoresCache) {
      blocked('未登录且无缓存，已提示先登录');
      _showLoginRequired(context);
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: scores_page.loadLibrary,
        path: '/scores',
        label: label,
        diagnostics: diagnostics,
        builder: () => scores_page.ScoresPage(),
      ),
    );
    return;
  }

  if (label == '教学评价') {
    // 评教走本科强智教务会话，没有可离线展示的缓存，必须已登录。
    if (!viewModel.isLoggedIn) {
      blocked('未登录，已提示先登录');
      _showLoginRequired(context);
      return;
    }
    if (viewModel.isGraduateAccount) {
      blocked('研究生账号暂未接入');
      AppToast.show(context, '研究生系统暂未接入教学评价');
      return;
    }
    opened();
    unawaited(openEvaluationOverview(context, diagnostics: diagnostics));
    return;
  }

  if (label == '宿舍电费') {
    // Web 端不提供该功能：江阴接口的跨域预检返回 405，南京侧依赖一卡通会话，
    // 且充值页只接受在支付客户端内打开。这里直接说明，不进入页面，也不展示授权声明。
    if (kIsWeb) {
      blocked('Web 端不支持，已提示');
      unawaited(
        showAppDialog<void>(
          context: context,
          icon: Icons.bolt_outlined,
          title: '宿舍电费',
          content: const Text('宿舍电费需要在手机端使用，网页版暂不提供查询与充值。'),
          actions: [
            AppDialogAction(
              label: '知道了',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
      return;
    }
    // 首次进入先展示授权与免责声明：该功能会使用统一身份认证凭据访问一卡通，
    // 并把充值导向外部收款页面。不同意就不进入，其余功能不受影响。
    final rememberedCampus = viewModel.defaultDormEnergyCampus;
    unawaited(() async {
      final accepted = await ensureDormEnergyDisclaimer(context);
      if (!accepted || !context.mounted) return;
      opened();
      await pushDeferredPage(
        context,
        load: dorm_energy_page.loadLibrary,
        path: '/dorm-energy',
        label: label,
        diagnostics: diagnostics,
        builder: () =>
            dorm_energy_page.DormEnergyPage(initialCampus: rememberedCampus),
      );
    }());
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
        label: label,
        diagnostics: diagnostics,
        builder: () => ilibrary_page.ILibraryPage(),
      ),
    );
    return;
  }

  if (label == '选课情况汇总') {
    // 与成绩学分同一套拦截：需要教务成绩，未登录时只允许看缓存。
    if (!viewModel.isLoggedIn && !viewModel.hasScoresCache) {
      blocked('未登录且无缓存，已提示先登录');
      _showLoginRequired(context);
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: course_selection_page.loadLibrary,
        path: '/course-selection',
        label: label,
        diagnostics: diagnostics,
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
        label: label,
        diagnostics: diagnostics,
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
        label: label,
        diagnostics: diagnostics,
        builder: () => custom_courses_page.CustomCoursesPage(),
      ),
    );
    return;
  }

  if (label == '日程') {
    // 日程与待办是纯本地数据，不要求登录，也不受 Web 端跨域限制。
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: agenda_page.loadLibrary,
        path: '/agenda',
        label: label,
        diagnostics: diagnostics,
        builder: () => agenda_page.AgendaPage(),
      ),
    );
    return;
  }

  if (label == '番茄钟') {
    // 纯本地计时，不要求登录，也不受 Web 端跨域限制。
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: pomodoro_page.loadLibrary,
        path: '/pomodoro',
        label: label,
        diagnostics: diagnostics,
        builder: () => pomodoro_page.PomodoroPage(),
      ),
    );
    return;
  }

  if (label == '计算器') {
    // 资源随包发布，运行时不联网；不要求登录，也不受 Web 端跨域限制。
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: calculator_page.loadLibrary,
        path: '/calculator',
        label: label,
        diagnostics: diagnostics,
        builder: () => calculator_page.CalculatorPage(),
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
        label: label,
        diagnostics: diagnostics,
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
        label: label,
        diagnostics: diagnostics,
        builder: () => zxzx_consult_page.ZxzxConsultPage(),
      ),
    );
    return;
  }

  if (label == '地图校历') {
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
        label: label,
        diagnostics: diagnostics,
        builder: () => common_links_page.CommonLinksPage(),
      ),
    );
    return;
  }

  if (label == '教务通知') {
    // 教务通知镜像同样是公开数据，不需要登录，也不受账号类型限制。
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: jwc_notices_page.loadLibrary,
        path: '/jwc-notices',
        label: label,
        diagnostics: diagnostics,
        builder: () => jwc_notices_page.JwcNoticesPage(),
      ),
    );
    return;
  }

  if (label == '就业信息') {
    // 91job 是公开数据，不需要登录，也不受账号类型限制。
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: employment_info_page.loadLibrary,
        path: '/employment-info',
        label: label,
        diagnostics: diagnostics,
        builder: () => employment_info_page.EmploymentInfoPage(),
      ),
    );
    return;
  }

  if (label == '导师信息') {
    // 导师目录是公开页面，不需要登录，也不受账号类型限制。
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: mentor_info_page.loadLibrary,
        path: '/mentor-info',
        label: label,
        diagnostics: diagnostics,
        builder: () => mentor_info_page.MentorInfoPage(),
      ),
    );
    return;
  }

  if (label == '实验系统') {
    if (!viewModel.isLoggedIn) {
      blocked('未登录，已提示先登录');
      _showLoginRequired(context);
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: experiment_page.loadLibrary,
        path: '/experiment',
        label: label,
        diagnostics: diagnostics,
        builder: () => experiment_page.ExperimentPage(),
      ),
    );
    return;
  }

  if (label == '考试安排') {
    if (!viewModel.isLoggedIn && !viewModel.hasExamsCache) {
      blocked('未登录且无缓存，已提示先登录');
      _showLoginRequired(context);
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: exams_page.loadLibrary,
        path: '/exams',
        label: label,
        diagnostics: diagnostics,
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
        label: label,
        diagnostics: diagnostics,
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
      _showLoginRequired(context);
      return;
    }
    if (viewModel.isGraduateAccount) {
      blocked('研究生账号暂未接入');
      AppToast.show(context, '研究生系统暂未接入教师课表');
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: teacher_schedule_page.loadLibrary,
        path: '/teacher-schedule',
        label: label,
        diagnostics: diagnostics,
        builder: () => teacher_schedule_page.TeacherSchedulePage(),
      ),
    );
    return;
  }

  if (label == '课程查询') {
    // 与「教师课表」同一套拦截：两个接口都要已登录的本科教务会话。
    if (!viewModel.isLoggedIn) {
      blocked('未登录，已提示先登录');
      _showLoginRequired(context);
      return;
    }
    if (viewModel.isGraduateAccount) {
      blocked('研究生账号暂未接入');
      AppToast.show(context, '研究生系统暂未接入上课地点查询');
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: course_location_page.loadLibrary,
        path: '/course-location',
        label: label,
        diagnostics: diagnostics,
        builder: () => course_location_page.CourseLocationPage(),
      ),
    );
    return;
  }

  if (label == '教室课表') {
    if (!viewModel.isLoggedIn) {
      blocked('未登录，已提示先登录');
      _showLoginRequired(context);
      return;
    }
    if (!viewModel.hasSemesterStartDate) {
      blocked('未设置开学日期，已提示先设置');
      AppToast.show(context, '请先设置开学日期');
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: classroom_schedule_page.loadLibrary,
        path: '/classroom-schedule',
        label: label,
        diagnostics: diagnostics,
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

  if (label == '分享码') {
    opened();
    unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ShareCodePage())),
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
      _showLoginRequired(context);
      return;
    }
    if (!viewModel.hasSemesterStartDate) {
      blocked('未设置开学日期，已提示先设置');
      AppToast.show(context, '请先设置开学日期');
      return;
    }
    opened();
    unawaited(
      pushDeferredPage(
        context,
        load: free_classrooms_page.loadLibrary,
        path: '/free-classrooms',
        label: label,
        diagnostics: diagnostics,
        builder: () => free_classrooms_page.FreeClassroomsPage(),
      ),
    );
    return;
  }

  blocked('入口未接入');
  AppToast.show(context, '$label 入口已预留');
}

/// 未登录拦截的统一提示：先关掉上一条再弹，并给一个「去登录」跳转。
///
/// 此前是裸 SnackBar，不带跳转、也不关上一条；连点几个入口就会排队，
/// 用户也不知道该去哪登录。这里切到「个人」tab（登录页所在 tab）。
void _showLoginRequired(BuildContext context) {
  AppToast.show(
    context,
    '请先在登录页连接教务系统',
    duration: const Duration(seconds: 4),
    action: SnackBarAction(
      label: '去登录',
      onPressed: () => unawaited(openAccountDestination(context)),
    ),
  );
}
