import 'package:flutter/material.dart';

import 'app_sheet.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import 'detail_row.dart';

/// 详情面板里的一行信息。
class CourseDetailRowData {
  const CourseDetailRowData(this.label, this.value, {this.valueWidget});

  final String label;
  final String value;
  final Widget? valueWidget;
}

/// 只读课程详情的数据。
class CourseDetailSheetData {
  const CourseDetailSheetData({
    required this.title,
    required this.color,
    required this.rows,
    this.badgeLabel,
    this.customColorValue,
  });

  final String title;

  /// 与课表卡片同一个色值，弹层里用同一抹颜色做标识。
  final Color color;
  final List<CourseDetailRowData> rows;

  /// 右上角小标签（如「蹭课」）。
  final String? badgeLabel;
  final int? customColorValue;
}

/// 课程详情弹层：骨架与主课表那份保持一致（透明底、圆角 32、拖拽条、
/// 「课程详情」标题、浅色信息卡 + 颜色块 + 信息行）。
///
/// 不直接复用 `ScheduleGrid._showCourseDetails`：那份挂在 `ScheduleViewModel`
/// 上，带编辑 / 删除 / 重叠排序，用于别人的课会改到学生自己的课表。这里只照
/// 搬视觉，数据全部由调用方传入。
Future<void> showCourseDetailSheet(
  BuildContext context,
  CourseDetailSheetData data,
) {
  return showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (context) {
      // 高度随内容自适应，最多占屏 88%，内容不多时不留大片空白。
      final maxSheetHeight = MediaQuery.of(context).size.height * 0.88;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppRadius.large),
            ),
          ),
          child: SafeArea(
            top: false,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                const SizedBox(height: 12),
                Text(
                  '课程详情',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.cardSoft(context),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: AppColors.courseCardColor(
                                context,
                                data.color,
                                colorSet: AppScope.of(
                                  context,
                                ).settings.activeCourseColorSet,
                                customColorValue: data.customColorValue,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              data.title,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: AppColors.textPrimary(context),
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                          if (data.badgeLabel != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.card(context),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                data.badgeLabel!,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accentDeep(context),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      for (final row in data.rows)
                        DetailRow(
                          label: row.label,
                          value: row.valueWidget == null ? row.value : null,
                          valueWidget: row.valueWidget,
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
