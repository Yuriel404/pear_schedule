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
    this.color,
    this.service,
    this.placeholder,
  });

  final String courseCode;
  final String courseName;

  /// 紧凑样式：只显示编号，供列表小字使用。
  final bool compact;
  final bool showLabel;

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
          // 编号本身就是可点的大纲入口，不再在它前面放书本图标。
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}
