import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/quick_entry_data.dart';

/// 入口在什么条件下显示。
///
/// 以前这些条件写成列表里的 `if (...)`，加一个功能就要动一次列表，
/// 与 UI 重构撞在同一个文件里。抽出来之后，条件表达更清楚，冲突也更小。
enum FeatureEntryKind {
  /// 所有账号都显示。
  always,

  /// 研究生账号隐藏（本科专有功能）。
  undergraduateOnly,

  /// Web 端隐藏（只有移动端/桌面端才有）。
  nativeOnly,

  /// 依赖内嵌网页视图，只有 Android 与 iOS 有实现。
  mobileWebView,
}

/// 应用页的一个功能入口。
class FeatureEntry {
  const FeatureEntry({
    required this.id,
    required this.data,
    this.kind = FeatureEntryKind.always,
    this.webUrl,
  });

  /// 稳定标识：应用中心的「常用」收藏按它存档。
  ///
  /// **不要用中文 label 当键**：文案随时会改，一改所有已存的收藏就全部失配。
  /// 一旦发布就不能再改这里的值，改了等于把老用户的收藏清空。
  final String id;

  final QuickEntryData data;
  final FeatureEntryKind kind;

  /// Web 端改为打开的学校官方页面（null 表示该功能在 Web 端照常可用）。
  ///
  /// 依赖 ehall 的两个功能在浏览器里直连不了：接口不带 CORS 头，且登录态
  /// 是 ehall 域的 Cookie。与其在网页里摆一个必然失败的列表，不如把用户
  /// 送到官方入口，由学校页面自己完成 CAS 登录。
  final String? webUrl;
}

/// 失物招领的官方入口：ehall2 门户的服务页。
///
/// 不能用微应用内部页 `.../swzlxt/mobile/lostFound/index.html`——那个页面
/// 靠外部门户注入上下文与参数，浏览器直接打开是缺参数的空壳。门户的服务
/// 路由按 `wid` 定位，才是能独立打开的形态。
const String lostFoundPortalUrl =
    'https://ehall2.njust.edu.cn/index.html#/ServiceShow'
    '?isMobile=2&wid=854314152415199232';

/// 师生服务平台的官方入口：ehall 旧门户的微应用首页。
const String zxzxPortalUrl =
    'https://ehall.njust.edu.cn/publicappnew/sys/zxzxapp/index.do';

/// 「有哪些功能」的唯一清单。
///
/// 加功能只改这里，页面只负责渲染；UI 重构时也不需要搬动业务列表。
/// 副标题与点击行为仍留在页面，因为它们依赖登录态与延迟加载。
const featureEntries = <FeatureEntry>[
  FeatureEntry(
    id: 'scores',
    data: QuickEntryData('成绩学分', Icons.query_stats_rounded),
  ),
  FeatureEntry(
    id: 'evaluation',
    data: QuickEntryData('教学评价', Icons.rate_review_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    id: 'course-selection',
    data: QuickEntryData('选课情况汇总', Icons.checklist_rounded),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    id: 'custom-courses',
    data: QuickEntryData('自定义课程', Icons.edit_calendar_outlined),
  ),
  FeatureEntry(
    id: 'agenda',
    data: QuickEntryData('日程', Icons.event_note_rounded),
  ),
  FeatureEntry(
    id: 'pomodoro',
    data: QuickEntryData('番茄钟', Icons.timer_outlined),
  ),
  FeatureEntry(
    id: 'calculator',
    data: QuickEntryData('计算器', Icons.calculate_outlined),
    kind: FeatureEntryKind.mobileWebView,
  ),
  FeatureEntry(
    id: 'library',
    data: QuickEntryData('i图书馆', Icons.local_library_outlined),
  ),
  FeatureEntry(
    id: 'dorm-energy',
    data: QuickEntryData('宿舍电费', Icons.bolt_rounded),
  ),
  FeatureEntry(
    id: 'lost-found',
    data: QuickEntryData('失物招领', Icons.volunteer_activism_outlined),
    webUrl: lostFoundPortalUrl,
  ),
  FeatureEntry(
    id: 'zxzx',
    data: QuickEntryData('师生服务平台', Icons.support_agent_rounded),
    webUrl: zxzxPortalUrl,
  ),
  FeatureEntry(
    id: 'campus-tools',
    data: QuickEntryData('地图校历', Icons.explore_rounded),
  ),
  FeatureEntry(
    id: 'common-links',
    data: QuickEntryData('常用链接', Icons.link_rounded),
  ),
  FeatureEntry(
    id: 'jwc-notices',
    data: QuickEntryData('教务通知', Icons.campaign_outlined),
  ),
  FeatureEntry(
    id: 'employment-info',
    data: QuickEntryData('就业信息', Icons.work_outline_rounded),
  ),
  FeatureEntry(
    id: 'webvpn',
    data: QuickEntryData('WebVPN', Icons.travel_explore_rounded),
  ),
  FeatureEntry(
    id: 'share',
    data: QuickEntryData('课表协作', Icons.group_work_outlined),
  ),
  FeatureEntry(
    id: 'share-code',
    data: QuickEntryData('分享码', Icons.qr_code_2_rounded),
  ),
  FeatureEntry(
    id: 'background',
    data: QuickEntryData('课表背景', Icons.wallpaper_rounded),
  ),
  // 学期报告只由本地课表推算，不读成绩、不发请求，研究生同样可用。
  FeatureEntry(
    id: 'semester-report',
    data: QuickEntryData('学期报告', Icons.emoji_events_outlined),
  ),
  FeatureEntry(
    id: 'experiment',
    data: QuickEntryData('实验系统', Icons.science_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
    // 实验系统是 syjx 域，同源代理白名单没有它，Web 端只能去官方页面。
    webUrl: 'https://syjx.njust.edu.cn/',
  ),
  FeatureEntry(
    id: 'exams',
    data: QuickEntryData('考试安排', Icons.fact_check_outlined),
  ),
  FeatureEntry(
    id: 'free-classrooms',
    data: QuickEntryData('空闲教室', Icons.meeting_room_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    id: 'classroom-schedule',
    data: QuickEntryData('教室课表', Icons.view_week_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    id: 'teacher-schedule',
    data: QuickEntryData('教师课表', Icons.person_search_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    id: 'course-location',
    data: QuickEntryData('课程查询', Icons.place_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    id: 'mentor-info',
    data: QuickEntryData('导师信息', Icons.school_outlined),
    // 数据来自导师信息镜像，该站对所有响应带 Access-Control-Allow-Origin，
    // 所以 Web 端也在应用内渲染，不再跳到研究生院页面。
  ),
  FeatureEntry(
    id: 'settings',
    data: QuickEntryData('设置', Icons.settings_outlined),
  ),
];

/// 该入口是否适合固定到桌面左侧栏。
///
/// 已经有固定入口的不再重复出现：空教室和大纲/实验是侧栏固定模块，
/// 设置常驻侧栏底部；其余应用都可由用户按需添加。
bool isSidebarPinnable(FeatureEntry entry) {
  return entry.id != 'free-classrooms' &&
      entry.id != 'experiment' &&
      entry.id != 'settings';
}

/// 当前账号与平台上是否显示某个入口。
bool isFeatureVisible(FeatureEntry entry, {required bool isGraduate}) {
  switch (entry.kind) {
    case FeatureEntryKind.always:
      return true;
    case FeatureEntryKind.undergraduateOnly:
      return !isGraduate;
    case FeatureEntryKind.nativeOnly:
      return !kIsWeb;
    case FeatureEntryKind.mobileWebView:
      return !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);
  }
}

/// 该功能在 Web 端应打开的官方页面；null 表示 Web 端照常进 App 内页面。
String? featureWebUrl(String label) {
  for (final entry in featureEntries) {
    if (entry.data.label == label) return entry.webUrl;
  }
  return null;
}

/// 按稳定 id 找入口；找不到返回 null。
///
/// 「常用」收藏只存 id，渲染时要按 id 反查回真实入口，存档里出现了不认识
/// 的 id（例如某个功能被删掉）就自然被跳过，不会报错。
FeatureEntry? featureEntryById(String id) {
  for (final entry in featureEntries) {
    if (entry.id == id) return entry;
  }
  return null;
}
