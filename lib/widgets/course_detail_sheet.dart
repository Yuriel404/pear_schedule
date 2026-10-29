import 'app_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../app/app_colors.dart';
import 'detail_row.dart';

/// 详情面板里的一行信息。
class CourseDetailRowData {
  const CourseDetailRowData(this.label, this.value);

  final String label;
  final String value;
}

/// 只读课程详情的数据。
class CourseDetailSheetData {
  const CourseDetailSheetData({
    required this.title,
    required this.color,
    required this.rows,
    this.badgeLabel,
  });

  final String title;

  /// 与课表卡片同一个色值，弹层里用同一抹颜色做标识。
  final Color color;
  final List<CourseDetailRowData> rows;

  /// 右上角小标签（如「蹭课」）。
  final String? badgeLabel;
}

/// 课程详情抽屉。颜色标识沿用对应课表卡片。
Future<void> showCourseDetailSheet(
  BuildContext context,
  CourseDetailSheetData data,
) {
  return showAppBottomSheet<void>(
    context: context,

    builder: (context) {
      // 高度随内容自适应，最多占屏 88%，内容不多时不留大片空白。
      return SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(
            MiuixBottomSheetDefaults.insideMargin.width,
            12,
            MiuixBottomSheetDefaults.insideMargin.width,
            20,
          ),
          children: [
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
                          color: AppColors.courseCardColor(context, data.color),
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
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDeep,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final row in data.rows)
                    DetailRow(label: row.label, value: row.value),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
