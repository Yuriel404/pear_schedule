import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/course_block_data.dart';
import '../services/course_category_catalog.dart';
import '../services/pe_course_location.dart';

/// 详情类界面里体育课地点下方的整行备注。
///
/// 只在确信是体育课时出现；映射库异步加载完成后会自动刷新一次。
class PeCourseLocationNote extends StatelessWidget {
  const PeCourseLocationNote({super.key, required this.course});

  final CourseBlockData course;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: CourseCategoryCatalog.revision,
      builder: (context, _, _) {
        if (!isConfirmedPeCourse(course)) return const SizedBox.shrink();
        final accent = AppColors.accentDeep(context);
        final secondary = AppColors.textSecondary(context);
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.help_outline_rounded,
                  size: 15,
                  color: accent,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  peCourseLocationNotice,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                    color: secondary,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
