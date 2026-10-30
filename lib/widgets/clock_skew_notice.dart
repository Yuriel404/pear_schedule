import 'app_text.dart';
import 'app_messages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';
import '../services/server_clock.dart';

/// 「设备时间异常」提示条的文案。
///
/// 一句话说清三件事：差多少（用户据此判断要不要管）、影响什么（公告的定时显示）、
/// 怎么修（系统设置里的自动对时 + 时区）。不提"校准""服务器时间"这类实现词——
/// 用户只需要知道去哪儿改。
String clockSkewNoticeText(Duration offset) =>
    '${ServerClock.describeOffset(offset)}，公告的定时显示可能不准。'
    '建议在系统设置里打开「自动设置时间」并检查时区。';

/// 弹一条「设备时间异常」提示条。
///
/// **只给「知道了」，不提供「不再提醒」**：偏差没修好，这条提示就不该被永久关掉；
/// 真嫌烦的用户去系统里把时间改对，它自然就不再出现。想安静回查的用户可以看
/// 设置页那条常驻警告卡（偏差回到阈值内会自己消失）。
///
/// 「每天最多一次」的频次控制由调用方负责（见 `RootPage._maybeShowClockSkewNotice`），
/// 这里只负责"此刻弹出来"。
void showClockSkewNotice(
  BuildContext context, {
  required Duration offset,
  AppDependencies? dependencies,
}) {
  final deps = dependencies ?? AppScope.maybeOf(context);
  final messenger = AppMessages.maybeOf(context);
  final text = clockSkewNoticeText(offset);
  // 提示是否真的发出过，日志是唯一凭证（SnackBar 自己不写日志）。
  deps?.diagnostics.addAction('设备时间异常提示', detail: text);
  if (messenger == null) return;
  messenger..show(
    text,
    duration: const Duration(seconds: 6),
    action: (
      label: '知道了',
      onPressed: () {
        deps?.diagnostics.addAction('确认设备时间异常提示', detail: '用户在提示条上点「知道了」');
      },
    ),
  );
}

/// 设置页的常驻警告卡：设备时间异常时显示，把时间改对后自动消失。
///
/// 与提示条分工：提示条每天最多一次、容易被划掉，这张卡是**状态展示**——只要
/// 偏差还在就一直在，用户日后自己回设置页也能看到当前差多少。
class ClockSkewWarningCard extends StatelessWidget {
  const ClockSkewWarningCard({super.key, required this.offset});

  /// 当前偏差（服务器时间 − 设备时间）。
  final Duration offset;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: AppColors.accent(context).withValues(alpha: 0.45),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: AppColors.accent(context),
              ),
              const SizedBox(width: 8),
              AppText(
                '设备时间异常',
                style: AppTypography.headline.copyWith(
                  color: AppColors.textPrimary(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppText(
            clockSkewNoticeText(offset),
            style: TextStyle(fontSize: 13, height: 1.45, color: textSecondary),
          ),
          const SizedBox(height: 8),
          AppText(
            '偏差由最近一次 CDN 响应的时间戳测得，只影响公告这类依赖时间的提示；'
            '系统时间改对后这张卡片会自动消失。',
            style: TextStyle(fontSize: 12, height: 1.45, color: textSecondary),
          ),
        ],
      ),
    );
  }
}
