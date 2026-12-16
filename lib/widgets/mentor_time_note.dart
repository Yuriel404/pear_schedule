import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 把镜像里的时间格式化成「2026年12月9日」。
///
/// 年份早于 2000 视为没有取到（镜像缺字段时解析结果是零值），显示「未知」而不是
/// 「1970年1月1日」。
String formatMentorDate(DateTime time) {
  final local = time.toLocal();
  if (local.year < 2000) return '未知';
  return '${local.year}年${local.month}月${local.day}日';
}

/// 「抓取日期 X　更新日期 Y」一行说明。
///
/// 两个日期含义不同，不能只留一个：
/// - 抓取日期取 `generatedAt`，是镜像生成这批数据的时间，全站一致；
/// - 更新日期取这一页 JSON 的 `fetchedAt`，是这条内容最后一次变化的时间，镜像在
///   内容没变时沿用旧值。
///
/// 两者相差很远说明这条内容已经很久没变过，而不是数据出了问题。
class MentorTimeNote extends StatelessWidget {
  const MentorTimeNote({
    super.key,
    required this.generatedAt,
    required this.fetchedAt,
    this.color,
    this.fontSize = 11,
  });

  /// 镜像生成时间。
  final DateTime generatedAt;

  /// 这一页内容最后一次变化的时间。
  final DateTime fetchedAt;

  final Color? color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Text(
      '抓取日期 ${formatMentorDate(generatedAt)}'
      '　更新日期 ${formatMentorDate(fetchedAt)}',
      style: TextStyle(
        fontSize: fontSize,
        height: 1.4,
        color: color ?? AppColors.textSecondary(context),
      ),
    );
  }
}
