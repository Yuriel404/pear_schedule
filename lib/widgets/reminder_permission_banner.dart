import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';

/// 精确闹钟被系统拒绝时的引导条。
///
/// Android 14 起 `SCHEDULE_EXACT_ALARM` 默认拒绝，没有它只能排非精确闹钟，
/// 提醒最多可能晚十几分钟。这条提示只在「确实被拒」且「用户没关过」时出现，
/// 关掉后本机不再提示。
class ReminderPermissionBanner extends StatelessWidget {
  const ReminderPermissionBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: dependencies.exactAlarmNoticeVisible,
      builder: (context, visible, _) {
        if (!visible) return const SizedBox.shrink();
        final accent = AppColors.accentDeep(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Material(
            color: accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.alarm_off_rounded,
                    size: 18,
                    color: accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '提醒可能延迟',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '系统未允许精确闹钟，提醒最多可能晚十几分钟。',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                        Row(
                          children: [
                            TextButton(
                              onPressed: () =>
                                  dependencies.requestExactAlarmPermission(),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                minimumSize: const Size(0, 32),
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text('去设置'),
                            ),
                            const SizedBox(width: 4),
                            TextButton(
                              onPressed: () =>
                                  dependencies.dismissExactAlarmNotice(),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                minimumSize: const Size(0, 32),
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: AppColors.textSecondary(
                                  context,
                                ),
                              ),
                              child: const Text('知道了'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
