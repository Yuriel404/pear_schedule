import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';

/// 「提醒方式」卡片：弹窗（打开应用时贴脸提醒）与系统通知分别给开关。
///
/// 这两层是独立的，用户可能有四种组合里的任意一种：
/// - 都要（默认）：后台发现 → 通知栏提醒 → 进 App 再确认一次；
/// - 只要弹窗：不想被通知栏打扰，进 App 自己看；
/// - 只要通知：不想被弹窗打断，看通知栏就够；
/// - 都不要：数据照常同步，变动只体现在考试 / 成绩页里。
class AlertChannelCard extends StatelessWidget {
  const AlertChannelCard({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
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
          Text(
            '提醒方式',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '有新的考试或成绩时，用哪种方式告诉你。两项可以分别开关：'
            '关掉通知只是不再往通知栏推，关掉弹窗只是不再打断你当前的操作，'
            '数据本身照常同步，考试 / 成绩页面随时能看到。',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),
          _buildSwitchRow(
            context,
            title: '打开应用时弹窗提醒',
            subtitle: '进入 App 后直接把新考试 / 新成绩摆到眼前',
            value: settings.alertPopupEnabled,
            onChanged: (value) {
              AppScope.of(context).settings.setAlertPopupEnabled(value);
            },
          ),
          const SizedBox(height: 8),
          _buildSwitchRow(
            context,
            title: '发送系统通知',
            subtitle: '没打开 App 时也能在通知栏看到（Android 13+ 还需系统通知权限）',
            value: settings.alertNotificationEnabled,
            onChanged: (value) {
              AppScope.of(context).settings.setAlertNotificationEnabled(value);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchRow(
    BuildContext context, {
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.primaryDeep,
          ),
        ],
      ),
    );
  }
}
