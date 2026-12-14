import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/course_outline_service.dart';
import '../views/course_outline_page.dart';

/// 统一的课程编号链接。
///
/// 只使用调用方明确提供的课程编号，不按课程名从本人课表、成绩或考试记录
/// 反推。编号为空时只显示调用方提供的占位文案，避免把同名课程张冠李戴。
class CourseCodeLink extends StatelessWidget {
  const CourseCodeLink({
    super.key,
    this.courseCode = '',
    this.courseName = '',
    this.compact = false,
    this.showLabel = true,
    this.showIcon = true,
    this.color,
    this.service,
    this.placeholder,
  });

  final String courseCode;
  final String courseName;

  /// 紧凑样式：只显示编号（默认带书本图标），供列表小字使用。
  final bool compact;
  final bool showLabel;

  /// 是否在编号前显示书本图标。
  ///
  /// 成绩页把编号紧跟在教师名后面，一行里已经有文字信息，再加图标会显得
  /// 拥挤，因此那里传 `false`；其它列表保持图标作为「可打开大纲」的提示。
  final bool showIcon;
  final Color? color;
  final CourseOutlineService? service;
  final String? placeholder;

  void _openOutline(BuildContext context) {
    final code = courseCode.trim();
    if (code.isEmpty) return;
    final outlineService =
        service ??
        AppScope.maybeOf(context)?.courseOutlines ??
        CourseOutlineService.shared;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CourseOutlinePage(
          courseCode: code,
          courseName: courseName,
          service: outlineService,
        ),
        settings: const RouteSettings(name: '/course-outline'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final code = courseCode.trim();
    if (code.isEmpty) {
      final placeholder = this.placeholder?.trim() ?? '';
      if (placeholder.isEmpty) return const SizedBox.shrink();
      return Text(
        placeholder,
        style: TextStyle(
          fontSize: compact ? 10.5 : 13,
          color: AppColors.textSecondary(context),
        ),
      );
    }

    final color = this.color ?? AppColors.accentDeep(context);
    final label = showLabel && !compact ? '课程编号 $code' : code;
    return Tooltip(
      message: '查看课程大纲',
      child: Semantics(
        button: true,
        link: true,
        label: '课程编号 $code，查看课程大纲',
        child: TextButton(
          onPressed: () => _openOutline(context),
          style: TextButton.styleFrom(
            foregroundColor: color,
            minimumSize: Size.zero,
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontSize: compact ? 10.5 : 13,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.underline,
              decorationColor: color,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 详情行已经有「课程编号」标签，不再重复放书本图标；紧凑列表
              // 默认保留小图标，帮助用户识别这里可以打开课程大纲。
              if (showIcon && (compact || showLabel)) ...[
                Icon(
                  Icons.menu_book_outlined,
                  size: compact ? 13 : 16,
                  color: color,
                ),
                SizedBox(width: compact ? 3 : 5),
              ],
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}
