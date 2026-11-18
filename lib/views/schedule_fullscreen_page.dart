import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/background_image_transform.dart';
import '../models/course_block_data.dart';
import '../models/peer_overlay_course.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/schedule_grid.dart';

/// 全屏课表：只有课表本体，外加一条极窄的「周次 + 退出」条。
///
/// 做成独立路由，而不是「就地隐藏顶部卡片和底部导航条」：底部导航条属于
/// RootPage，就地隐藏得额外维护一条跨页状态；新路由天然把两者都盖住，
/// 系统返回键也直接可用。参数由课表页算好后整份传进来（就是它此刻正在画的
/// 那一份数据），全屏页自己不去重算，避免两处口径分叉——**课表页新增字段时
/// 记得同步传进来**。
class ScheduleFullscreenPage extends StatelessWidget {
  const ScheduleFullscreenPage({
    super.key,
    required this.weekLabel,
    required this.buildCourses,
    required this.headerDates,
    required this.currentWeek,
    required this.backgroundImageBytes,
    required this.backgroundVideoPath,
    required this.backgroundImageOpacity,
    required this.backgroundImageTransform,
    required this.peerOverlayCourses,
    required this.onRefresh,
    this.onEmptySlotLongPress,
  });

  final String weekLabel;

  /// 每次重建都向课表页要一份「当前该显示的课」，而不是传一份快照：
  /// 全屏页里下拉刷新照样能刷出新课，不会留着旧数据。
  final List<CourseBlockData> Function() buildCourses;
  final List<String>? headerDates;
  final int? currentWeek;
  final Uint8List? backgroundImageBytes;
  final String? backgroundVideoPath;
  final double backgroundImageOpacity;
  final BackgroundImageTransform backgroundImageTransform;
  final List<PeerOverlayCourse> peerOverlayCourses;
  final Future<void> Function() onRefresh;
  final FutureOr<void> Function(int dayIndex, int startSection)?
  onEmptySlotLongPress;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scheduleGridBackground(context),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 极窄的控制条：不放学期、不放学号，只留「这是第几周」和出口。
            // 课表网格的表头就是星期与日期，把周次放在这里最省空间也不误事。
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      weekLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '退出全屏',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.fullscreen_exit_rounded,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: ListenableBuilder(
                    listenable: AppScope.of(context).schedule,
                    builder: (context, _) => ScheduleGrid(
                      days: scheduleDays,
                      headerDates: headerDates,
                      times: scheduleTimes,
                      endTimes: scheduleEndTimes,
                      courses: buildCourses(),
                      // 没有胶囊挡着了，只让出系统导航栏那一条。
                      bottomScrollPadding: bottomSafePadding(context) + 4,
                      currentWeek: currentWeek,
                      backgroundImageBytes: backgroundImageBytes,
                      backgroundVideoPath: backgroundVideoPath,
                      backgroundImageOpacity: backgroundImageOpacity,
                      backgroundImageTransform: backgroundImageTransform,
                      peerOverlayCourses: peerOverlayCourses,
                      onEmptySlotLongPress: onEmptySlotLongPress,
                      onRefresh: onRefresh,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
