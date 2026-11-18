import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/background_image_transform.dart';
import '../models/course_block_data.dart';
import 'schedule_grid.dart';

/// 分享图的画布宽度（逻辑像素），导出时按 3 倍放大即 1080 宽。
const double kScheduleShareWidth = 360;

const double _kPadding = 14;

/// 生成分享图用的课表卡片：学期 + 周次（+ 姓名学号）+ 整张课表，右下角压一枚
/// 「梨课程」水印。
///
/// 刻意只画课表本体：顶部那张学期卡片、底部导航条都不进图——分享出去的是
/// 「一张课表」，不是「一张 App 截图」。背景与身份信息都由用户在导出弹窗里
/// 勾选后传进来，本组件不替用户决定。画布尺寸固定，导出前由调用方锁死字号
/// 缩放（见 `SchedulePage._shareScheduleImage`），换设备出来的图一致。
class ScheduleShareCard extends StatelessWidget {
  const ScheduleShareCard({
    super.key,
    required this.semester,
    required this.weekLabel,
    this.identity,
    required this.days,
    required this.headerDates,
    required this.times,
    required this.endTimes,
    required this.courses,
    required this.currentWeek,
    this.backgroundImageBytes,
    this.backgroundVideoPath,
    this.backgroundImageOpacity = 0.32,
    this.backgroundImageTransform = BackgroundImageTransform.identity,
  });

  final String semester;
  final String weekLabel;

  /// 姓名学号；为空表示用户选择不印。
  final String? identity;
  final List<String> days;
  final List<String>? headerDates;
  final List<String> times;
  final List<String> endTimes;
  final List<CourseBlockData> courses;
  final int? currentWeek;
  final Uint8List? backgroundImageBytes;
  final String? backgroundVideoPath;
  final double backgroundImageOpacity;
  final BackgroundImageTransform backgroundImageTransform;

  /// 课表本体高度：表头 + 每节固定 46，让整周 12 节一次排完（不出滚动条）。
  double get _gridHeight => 52 + times.length * 46;

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final subtitleColor = AppColors.textSecondary(context);
    return Container(
      width: kScheduleShareWidth,
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(
        _kPadding,
        _kPadding,
        _kPadding,
        _kPadding - 2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            semester,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            // 周次与身份信息同一行：不印时只剩周次，横排不会空一格。
            identity == null || identity!.trim().isEmpty
                ? weekLabel
                : '$weekLabel · ${identity!.trim()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: subtitleColor),
          ),
          const SizedBox(height: 10),
          Stack(
            children: [
              SizedBox(
                height: _gridHeight,
                child: ScheduleGrid(
                  days: days,
                  headerDates: headerDates,
                  highlightedDayIndex: null,
                  times: times,
                  endTimes: endTimes,
                  courses: courses,
                  currentWeek: currentWeek,
                  // 背景由用户在导出弹窗里勾选；视频背景在截图里画不出来，
                  // 会自然退回底下的纯色。
                  backgroundImageBytes: backgroundImageBytes,
                  backgroundVideoPath: backgroundVideoPath,
                  backgroundImageOpacity: backgroundImageOpacity,
                  backgroundImageTransform: backgroundImageTransform,
                  onRefresh: () async {},
                ),
              ),
              Positioned(
                right: 6,
                bottom: 5,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.surface.withValues(alpha: 0.82),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: AppColors.accentDeep(
                          context,
                        ).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      '梨课程',
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.1,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accentDeep(
                          context,
                        ).withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
