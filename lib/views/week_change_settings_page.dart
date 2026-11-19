import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_week_change.dart';
import '../services/course_week_change_copy.dart';
import '../widgets/bottom_safe_area.dart';

/// 「周次变化提醒」设置页。
///
/// 总开关关闭时**不计算**：不读课表、不套本地调整、不显示卡片、不发通知，
/// 并撤下已经发出去的通知。已记录的播报指纹保留，重开时不会把旧变化再推一遍。
class WeekChangeSettingsPage extends StatelessWidget {
  const WeekChangeSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    final settings = dependencies.settingsRepository;
    final reminder = dependencies.weekChangeReminder;

    return ListenableBuilder(
      listenable: Listenable.merge([settings, reminder]),
      builder: (context, _) {
        final enabled = settings.weekChangeReminderEnabled;
        final baseline = settings.weekChangeBaseline;
        final diff = reminder.diff;

        return Scaffold(
          appBar: AppBar(
            title: const Text('周次变化提醒'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              _Panel(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: enabled,
                    onChanged: (value) => unawaited(_setEnabled(context, value)),
                    title: const Text('启用周次变化提醒'),
                    subtitle: const Text(
                      '每周对比下一周与基准周，提醒新开课、结课与调课。'
                      '关闭后不计算、不显示、不通知。',
                    ),
                  ),
                  if (enabled) ...[
                    const SizedBox(height: 4),
                    Text(
                      '对比基准',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<CourseWeekBaseline>(
                      segments: const [
                        ButtonSegment(
                          value: CourseWeekBaseline.current,
                          label: Text('本周'),
                        ),
                        ButtonSegment(
                          value: CourseWeekBaseline.previous,
                          label: Text('上一周'),
                        ),
                      ],
                      selected: {baseline},
                      showSelectedIcon: false,
                      onSelectionChanged: (selection) => unawaited(
                        settings.setWeekChangeBaseline(selection.first),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      baseline == CourseWeekBaseline.current
                          ? '与刚上完的那一周比（下一周 - 1）。'
                          : '跳过本周，与上上周比（下一周 - 2）。'
                                '本周临时加的课不会被当成新开课。',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: settings.weekChangeSystemNotification,
                      onChanged: (value) => unawaited(
                        settings.setWeekChangeSystemNotification(value),
                      ),
                      title: const Text('系统通知'),
                      subtitle: const Text(
                        '只在目标周开始前 24 小时内发一条。关闭后只在 App 内提示。',
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              _Panel(
                title: '当前状态',
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          diff == null
                              ? '尚未计算（重新打开开关或等待课表就绪）'
                              : weekChangeStatusText(diff),
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      if (enabled)
                        IconButton(
                          tooltip: '重新计算',
                          icon: const Icon(Icons.refresh_rounded, size: 20),
                          onPressed: () => unawaited(
                            reminder.refresh(allowNotification: false),
                          ),
                        ),
                    ],
                  ),
                  if (diff != null && diff.hasChanges) ...[
                    const SizedBox(height: 10),
                    _ChangeList(diff: diff),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              _Panel(
                title: '判定规则',
                children: [
                  _Rule('新开课', '这门课下一周有、基准周没有。'),
                  _Rule('已结课', '这门课基准周有、下一周没有。'),
                  _Rule('有调整', '同一门课两边都有，但时间、地点或次数变了。'),
                  _Rule(
                    '下周没课',
                    '上一周有课、下一周整周没课时，只提示「下周没有排课」；'
                        '不推系统通知，也不会推「全部结课」。',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '提醒只描述课表差异，不判断你是否需要去上课；'
                '本地调整（自己改的时间地点）也会计入对比，并在明细里标注。',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _setEnabled(BuildContext context, bool value) async {
    final dependencies = AppScope.of(context);
    await dependencies.settingsRepository.setWeekChangeReminderEnabled(value);
    // 设置监听会防抖重算，但开关是明确的用户动作，立刻给结果。
    await dependencies.weekChangeReminder.refresh(allowNotification: false);
  }
}

class _ChangeList extends StatelessWidget {
  const _ChangeList({required this.diff});

  final CourseWeekDiff diff;

  @override
  Widget build(BuildContext context) {
    final sections = weekChangeCardSections(diff);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < sections.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          Text(
            sections[index].total > sections[index].items.length
                ? '${sections[index].title}（${sections[index].total}）'
                : sections[index].title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 4),
          for (final item in sections[index].items)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  if (item.detail.isNotEmpty)
                    Text(
                      item.detail,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                ],
              ),
            ),
          if (sections[index].hiddenCount > 0)
            Text(
              '还有 ${sections[index].hiddenCount} 项',
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary(context),
              ),
            ),
        ],
      ],
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule(this.label, this.text);

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: AppColors.textSecondary(context),
          ),
          children: [
            TextSpan(
              text: '$label  ',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary(context),
              ),
            ),
            TextSpan(text: text),
          ],
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 10),
          ],
          for (var index = 0; index < children.length; index += 1) ...[
            if (index > 0) const SizedBox(height: 8),
            children[index],
          ],
        ],
      ),
    );
  }
}
