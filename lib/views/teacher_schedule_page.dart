import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../viewmodels/teacher_schedule_view_model.dart';
import '../widgets/course_query_widgets.dart';

/// 查找教师课表（蹭课查询）：**按教师**。
///
/// 与「查询上课地点」（按课程名 / 院系）是两个独立入口、两个独立页面：
/// 起点不同——一个是你知道老师名字，一个是你知道课程名——输入与追问都不同，
/// 所以各自成页，不再挤在一个页面的两个标签里。
///
/// 两边结果的形状是一样的（别人的课落在哪一周哪一节、要不要蹭），因此结果
/// 面板、列表项、只读课表、周次筛选与详情弹窗共用，见
/// [course_query_widgets.dart]。
class TeacherSchedulePage extends StatefulWidget {
  const TeacherSchedulePage({super.key});

  @override
  State<TeacherSchedulePage> createState() => _TeacherSchedulePageState();
}

class _TeacherSchedulePageState extends State<TeacherSchedulePage> {
  late final TeacherScheduleViewModel viewModel = AppScope.of(
    context,
  ).teacherSchedule;

  @override
  void initState() {
    super.initState();
    viewModel.prepare();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final hint = viewModel.blockedHint;
        return Scaffold(
          appBar: AppBar(
            title: const Text('查找教师课表'),
            backgroundColor: Colors.transparent,
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (hint != null) QueryHintBanner(message: hint),
                Expanded(child: _TeacherSearchPane(viewModel: viewModel)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 搜索教师（本地名单）→ 选中后一次 GET 拉该教师本学期全部课程。
class _TeacherSearchPane extends StatelessWidget {
  const _TeacherSearchPane({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: queryTextController(viewModel.teacherQuery),
            decoration: querySearchDecoration(
              context,
              hintText: '搜索教师姓名或工号',
              hasValue: viewModel.teacherQuery.isNotEmpty,
              onClear: viewModel.clearTeacherQuery,
            ),
            onChanged: viewModel.updateTeacherQuery,
          ),
          const SizedBox(height: 10),
          _DirectorySyncRow(viewModel: viewModel),
          const SizedBox(height: 10),
          Expanded(
            child: viewModel.selectedTeacher == null
                ? _TeacherSearchResults(viewModel: viewModel)
                : CourseQueryResultPanel(
                    viewModel: viewModel,
                    title: '${viewModel.selectedTeacher!.name} 的课表',
                    isLoading: viewModel.isLoadingTeacherCourses,
                    errorMessage: viewModel.teacherCoursesError,
                    blocks: viewModel.blocksOfTeacherCourses(
                      viewModel.visibleTeacherCourses,
                    ),
                    emptyMessage: '该教师本学期没有查询到排课记录',
                    onBack: viewModel.clearSelection,
                    listBuilder: (context) =>
                        _TeacherCourseList(viewModel: viewModel),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 教师名单的同步状态与手动同步入口。
///
/// 主动同步必须回显结果（成功条数 / 失败原因），loading 态天然防重复提交。
class _DirectorySyncRow extends StatelessWidget {
  const _DirectorySyncRow({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final status = viewModel.hasDirectoryCache
        ? '教师名单已就绪，共 ${viewModel.totalTeacherCount} 名'
        : viewModel.directoryHint ?? '正在准备教师名单…';
    return Row(
      children: [
        Expanded(
          child: Text(
            status,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
        const SizedBox(width: 10),
        TextButton.icon(
          onPressed: viewModel.isSyncingDirectory
              ? null
              : () {
                  AppScope.of(context).diagnostics.addAction('同步教师名单');
                  unawaited(viewModel.syncDirectory());
                },
          icon: viewModel.isSyncingDirectory
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primaryDeep,
                  ),
                )
              : const Icon(Icons.sync_rounded, size: 18),
          label: Text(viewModel.isSyncingDirectory ? '同步中' : '同步名单'),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primaryDeep,
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }
}

/// 教师搜索结果：名单常驻内存，过滤全在本地，输入即时刷新。
class _TeacherSearchResults extends StatelessWidget {
  const _TeacherSearchResults({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final results = viewModel.teacherResults;
    if (viewModel.teacherQuery.trim().isEmpty) {
      return const QueryPlaceholderPanel(message: '输入教师姓名或工号开始搜索');
    }
    if (!viewModel.hasDirectoryCache) {
      return QueryPlaceholderPanel(
        message: viewModel.directoryHint ?? '教师名单尚未同步完成',
      );
    }
    if (results.isEmpty) {
      return const QueryPlaceholderPanel(message: '没有匹配的教师，换个关键词试试');
    }
    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (context, index) =>
          Divider(height: 1, color: AppColors.divider(context)),
      itemBuilder: (context, index) {
        final teacher = results[index];
        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.placeholderTint(context),
            child: Text(
              teacher.name.substring(0, 1),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryDeep,
              ),
            ),
          ),
          title: Text(
            teacher.name,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          subtitle: Text(
            '工号 ${teacher.id}',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded, size: 18),
          onTap: () {
            AppScope.of(context).diagnostics.addAction(
              '查询教师课表',
              detail: '${teacher.name}（${teacher.id}）',
            );
            unawaited(viewModel.loadTeacherCourses(teacher));
          },
        );
      },
    );
  }
}

/// 教师课表的列表视图。
class _TeacherCourseList extends StatelessWidget {
  const _TeacherCourseList({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final entries = viewModel.visibleTeacherCourses;
    return ListView.builder(
      // 水平方向不额外内缩：条目左右边界与页面其余内容对齐（结果区已不再
      // 套外层卡片，多出来的 10px 会让条目比头部缩进一截）。
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final slots = entry.slots;
        final first = slots.isEmpty ? null : slots.first;
        ConflictLookup lookup;
        if (first == null) {
          lookup = (dayIndex, startSection, sectionCount) => null;
        } else {
          lookup = (dayIndex, startSection, sectionCount) =>
              viewModel.conflictingOwnCourse(
                dayIndex: dayIndex,
                startSection: startSection,
                sectionCount: sectionCount,
                weeks: entry.activeWeeks,
              );
        }
        return CourseQueryLessonTile(
          title: entry.displayName,
          location: entry.displayLocation,
          teacher: entry.teacher,
          timeText: first == null
              ? '时间待定'
              : '${scheduleDays[first.dayIndex]}  '
                    '${sectionRangeLabel(first.startSection, first.sectionCount)}',
          weeksText: entry.hasKnownWeeks
              ? formatWeeksLabel(entry.activeWeeks)
              : '周次未知',
          extraText: entry.classNames.isEmpty
              ? null
              : '上课班级 ${entry.classNames.join('、')}',
          hasSlot: first != null,
          dayIndex: first?.dayIndex ?? 0,
          startSection: first?.startSection ?? 0,
          sectionCount: first?.sectionCount ?? 1,
          conflictLookup: lookup,
        );
      },
    );
  }
}
