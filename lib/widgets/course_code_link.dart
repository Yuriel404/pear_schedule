import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_category_catalog.dart';
import '../services/course_outline_service.dart';
import '../views/course_outline_page.dart';

/// 统一的课程编号链接。
///
/// 调用方有编号时直接使用；没有时先查本地课表 / 成绩 / 考试，再按课程名从
/// 课程总库的 2 MB 索引中反查唯一编号。索引只在确实缺编号时请求一次，并在
/// [CourseOutlineService] 内缓存。
class CourseCodeLink extends StatefulWidget {
  const CourseCodeLink({
    super.key,
    this.courseCode = '',
    this.courseName = '',
    this.compact = false,
    this.showLabel = true,
    this.lookupByName = true,
    this.color,
    this.service,
    this.placeholder,
  });

  final String courseCode;
  final String courseName;

  /// 紧凑样式：只显示编号和书本图标，供课表卡片、列表小字使用。
  final bool compact;
  final bool showLabel;
  final bool lookupByName;
  final Color? color;
  final CourseOutlineService? service;
  final String? placeholder;

  @override
  State<CourseCodeLink> createState() => _CourseCodeLinkState();
}

class _CourseCodeLinkState extends State<CourseCodeLink> {
  String _resolvedCode = '';
  bool _lookupStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveCode();
  }

  @override
  void didUpdateWidget(CourseCodeLink oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.courseCode != widget.courseCode ||
        oldWidget.courseName != widget.courseName ||
        oldWidget.lookupByName != widget.lookupByName) {
      _resolvedCode = '';
      _lookupStarted = false;
      _resolveCode();
    }
  }

  void _resolveCode() {
    final supplied = widget.courseCode.trim();
    if (supplied.isNotEmpty) {
      if (_resolvedCode != supplied) {
        _resolvedCode = supplied;
      }
      return;
    }
    if (widget.courseName.trim().isEmpty) return;

    final local = resolveLocalCourseCode(context, widget.courseName);
    if (local != null && local.isNotEmpty) {
      if (_resolvedCode != local) {
        _resolvedCode = local;
      }
      return;
    }
    if (!widget.lookupByName || _lookupStarted) return;

    _lookupStarted = true;
    final service =
        widget.service ??
        AppScope.maybeOf(context)?.courseOutlines ??
        CourseOutlineService.shared;
    unawaited(_lookupRemote(service, widget.courseName));
  }

  Future<void> _lookupRemote(
    CourseOutlineService service,
    String courseName,
  ) async {
    try {
      final code = await service.codeForName(courseName);
      if (!mounted || code == null || code.isEmpty) return;
      setState(() => _resolvedCode = code);
    } catch (_) {
      // 反查失败时只隐藏链接，不影响课程信息本身。
    }
  }

  void _openOutline() {
    final code = _resolvedCode;
    if (code.isEmpty) return;
    final service =
        widget.service ??
        AppScope.maybeOf(context)?.courseOutlines ??
        CourseOutlineService.shared;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CourseOutlinePage(
          courseCode: code,
          courseName: widget.courseName,
          service: service,
        ),
        settings: const RouteSettings(name: '/course-outline'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_resolvedCode.isEmpty) {
      final placeholder = widget.placeholder?.trim() ?? '';
      if (placeholder.isEmpty) return const SizedBox.shrink();
      return Text(
        placeholder,
        style: TextStyle(
          fontSize: widget.compact ? 10.5 : 13,
          color: AppColors.textSecondary(context),
        ),
      );
    }
    final color = widget.color ?? AppColors.primaryDeep;
    final label = widget.showLabel && !widget.compact
        ? '课程编号 $_resolvedCode'
        : _resolvedCode;
    return Tooltip(
      message: '查看课程大纲',
      child: Semantics(
        button: true,
        link: true,
        label: '课程编号 $_resolvedCode，查看课程大纲',
        child: TextButton(
          onPressed: _openOutline,
          style: TextButton.styleFrom(
            foregroundColor: color,
            minimumSize: Size.zero,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            textStyle: TextStyle(
              fontSize: widget.compact ? 10.5 : 13,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.underline,
              decorationColor: color,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.menu_book_outlined,
                size: widget.compact ? 13 : 16,
                color: color,
              ),
              SizedBox(width: widget.compact ? 3 : 5),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

/// 本地课程名 → 编号。同一名称对应多个编号时不猜。
String? resolveLocalCourseCode(BuildContext context, String courseName) {
  final dependencies = AppScope.maybeOf(context);
  if (dependencies == null) return null;
  final normalized = normalizeCourseName(courseName);
  if (normalized.isEmpty) return null;

  final codes = <String>{};
  void add(String name, String code) {
    if (normalizeCourseName(name) == normalized && code.trim().isNotEmpty) {
      codes.add(code.trim());
    }
  }

  for (final course in dependencies.schedule.scheduleCourses) {
    add(course.title, course.courseCode);
  }
  for (final score in dependencies.scores.scores) {
    add(score.courseName, score.courseCode);
  }
  for (final exam in dependencies.exams.exams) {
    add(exam.courseName, exam.courseCode);
  }
  return codes.length == 1 ? codes.single : null;
}
