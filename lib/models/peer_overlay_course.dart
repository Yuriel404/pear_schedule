import 'package:flutter/material.dart';

/// 主课表上叠加显示的一门「同学的课」。
///
/// 只保留渲染需要的字段：同学快照里本来就没有教师、教室、颜色，这里也不补，
/// 免得让叠加层看起来和真实课程一样完整。
@immutable
class PeerOverlayCourse {
  const PeerOverlayCourse({
    required this.owner,
    required this.title,
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
  });

  /// 同学昵称，用作卡片角标，也用来分配叠加色。
  final String owner;
  final String title;

  /// 0 = 周一。
  final int dayIndex;

  /// 0 = 第 1 节。
  final int startSection;
  final int sectionCount;

  /// 同一个人在叠加层里用同一个色相，换周次也不会跳色。
  double get hue => (owner.hashCode.abs() % 360).toDouble();
}
