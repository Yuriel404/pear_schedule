import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/course_week_change_copy.dart';
import '../views/week_change_settings_page.dart';

/// 课表页顶部的「下周课表变化」卡片。
///
/// 只在**有变化**或**数据不可用且用户能修**时出现：
/// 一条天天挂在课表顶上、写着「本周没有变化」的横幅，三天就会被用户关掉。
/// 想主动确认「有没有变化」时，设置页的状态行给结论。
class CourseWeekChangeCard extends StatelessWidget {
  const CourseWeekChangeCard({super.key});

  @override
  Widget build(BuildContext context) {
    final reminder = AppScope.of(context).weekChangeReminder;
    return ListenableBuilder(
      listenable: reminder,
      builder: (context, _) {
        if (!reminder.showCard) return const SizedBox.shrink();
        final diff = reminder.diff;
        if (diff == null) return const SizedBox.shrink();

        final summary = weekChangeSummary(diff);
        final body = summary.isEmpty ? weekChangeStatusText(diff) : summary;

        // accentTint 已保证深色下是深底，文字与图标按主题前景走即可。
        final background = AppColors.accentTint(context);
        final iconColor = AppColors.isDark(context)
            ? AppColors.accent(context)
            : AppColors.accentDeep(context);

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.campaign_outlined,
                  size: 18,
                  color: iconColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      weekChangeCardHeadline(diff),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => unawaited(
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const WeekChangeSettingsPage(),
                      settings: const RouteSettings(
                        name: '/settings/week-change',
                      ),
                    ),
                  ),
                ),
                child: const Text('详情', style: TextStyle(fontSize: 12)),
              ),
              IconButton(
                tooltip: '知道了',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () => unawaited(reminder.dismissCard()),
              ),
            ],
          ),
        );
      },
    );
  }
}
