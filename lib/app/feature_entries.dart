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
}

/// 应用页的一个功能入口。
class FeatureEntry {
  const FeatureEntry({required this.data, this.kind = FeatureEntryKind.always});

  final QuickEntryData data;
  final FeatureEntryKind kind;
}

/// 「有哪些功能」的唯一清单。
///
/// 加功能只改这里，页面只负责渲染；UI 重构时也不需要搬动业务列表。
/// 副标题与点击行为仍留在页面，因为它们依赖登录态与延迟加载。
const featureEntries = <FeatureEntry>[
  FeatureEntry(data: QuickEntryData('成绩查询', Icons.query_stats_rounded)),
  FeatureEntry(
    data: QuickEntryData('选课情况汇总', Icons.checklist_rounded),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(data: QuickEntryData('自定义课程', Icons.edit_calendar_outlined)),
  FeatureEntry(data: QuickEntryData('馆藏检索', Icons.local_library_outlined)),
  FeatureEntry(
    data: QuickEntryData('失物招领', Icons.volunteer_activism_outlined),
    kind: FeatureEntryKind.nativeOnly,
  ),
  FeatureEntry(
    data: QuickEntryData('师生服务平台', Icons.support_agent_rounded),
    kind: FeatureEntryKind.nativeOnly,
  ),
  FeatureEntry(data: QuickEntryData('校园工具', Icons.explore_rounded)),
  FeatureEntry(data: QuickEntryData('常用链接', Icons.link_rounded)),
  FeatureEntry(data: QuickEntryData('WebVPN', Icons.travel_explore_rounded)),
  FeatureEntry(data: QuickEntryData('课表协作', Icons.group_work_outlined)),
  FeatureEntry(data: QuickEntryData('课表背景', Icons.wallpaper_rounded)),
  FeatureEntry(
    data: QuickEntryData('学期报告', Icons.emoji_events_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    data: QuickEntryData('考试安排', Icons.fact_check_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    data: QuickEntryData('空闲教室', Icons.meeting_room_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    data: QuickEntryData('教室课表', Icons.view_week_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    data: QuickEntryData('教师课表', Icons.person_search_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(
    data: QuickEntryData('课程查询', Icons.place_outlined),
    kind: FeatureEntryKind.undergraduateOnly,
  ),
  FeatureEntry(data: QuickEntryData('设置', Icons.settings_outlined)),
];

/// 当前账号与平台上是否显示某个入口。
bool isFeatureVisible(FeatureEntry entry, {required bool isGraduate}) {
  switch (entry.kind) {
    case FeatureEntryKind.always:
      return true;
    case FeatureEntryKind.undergraduateOnly:
      return !isGraduate;
    case FeatureEntryKind.nativeOnly:
      return !kIsWeb;
  }
}
