import 'package:flutter/material.dart';

import 'app_sheet.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../models/agenda_entry.dart';
import '../models/course_block_data.dart';

/// 从单日视图点课程卡片时弹出的操作面板。
///
/// 只保留一个「添加」入口：点开编辑器后，顶部可以在待办与日程之间切换。
/// 这与 Google 日历的做法一致（同一个创建流程里选类型），也避免在面板上
/// 摆两个按钮让用户先做一次语义判断。
Future<void> showAgendaCourseSheet(
  BuildContext context, {
  required CourseBlockData course,
  required String timeText,
  required void Function(AgendaEntryKind kind) onAdd,
}) {
  return showAppSheet<void>(
    context: context,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (context) {
      final accent = AppColors.accentDeep(context);
      return Container(
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.large),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: AppColors.divider(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: AppColors.courseCardColor(
                          context,
                          course.color,
                          colorSet: AppScope.of(
                            context,
                          ).settings.activeCourseColorSet,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        course.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    timeText,
                    if (course.location.isNotEmpty) course.location,
                    if (course.teacher.isNotEmpty) course.teacher,
                  ].join('  '),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onAdd(AgendaEntryKind.todo);
                    },
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('添加'),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '默认添加待办，在下一步可以切成日程。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(foregroundColor: accent),
                    child: const Text('关闭'),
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
