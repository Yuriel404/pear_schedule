import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/course_block_data.dart';
import '../models/teacher_ref.dart';
import '../viewmodels/teacher_schedule_view_model.dart';
import '../widgets/app_empty_hint.dart';
import '../widgets/app_field.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/course_query_widgets.dart';

/// 教师课表查询（蹭课查询）：**按教师**。
///
/// 与「课程查询」（按课程名 / 院系）是两个独立入口、两个独立页面：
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
            title: const Text('教师课表查询'),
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
class _TeacherSearchPane extends StatefulWidget {
  const _TeacherSearchPane({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  State<_TeacherSearchPane> createState() => _TeacherSearchPaneState();
}

class _TeacherSearchPaneState extends State<_TeacherSearchPane> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.viewModel.teacherQuery,
  );

  @override
  void didUpdateWidget(covariant _TeacherSearchPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.viewModel.teacherQuery;
    if (_controller.text == query) return;
    _controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            style: AppFieldMetrics.textStyle(context),
            decoration: querySearchDecoration(
              context,
              hintText: '搜索教师姓名',
              hasValue: viewModel.teacherQuery.isNotEmpty,
              onClear: viewModel.clearTeacherQuery,
            ),
            onChanged: viewModel.updateTeacherQuery,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          ),
          const SizedBox(height: 10),
          _DirectorySyncRow(viewModel: viewModel),
          const SizedBox(height: 10),
          Expanded(
            child: AppRefreshView(
              onRefresh: viewModel.syncDirectory,
              child: _TeacherSearchResults(viewModel: viewModel),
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
        if (AppRefreshView.showExplicitRefreshAction) ...[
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
                      color: AppColors.accentDeep(context),
                    ),
                  )
                : const Icon(Icons.sync_rounded, size: 18),
            label: Text(viewModel.isSyncingDirectory ? '同步中' : '同步名单'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accentDeep(context),
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ],
    );
  }
}

/// 教师条目副标题：院系（查过这位老师的课表之后才有）+ 教务编号。
///
/// 院系来自课表结果里的「教师所在院系」列，查过一次就记在名单缓存里；
/// 没查过就只显示编号，不凭空编一个院系出来。
String _teacherSubtitle(
  TeacherScheduleViewModel viewModel,
  TeacherRef teacher,
) {
  final department = viewModel.departmentNameOfTeacher(teacher);
  final id = '教务编号 ${teacher.displayId}';
  return department == null ? id : '$department  $id';
}

/// 教师搜索结果：名单常驻内存，过滤全在本地，输入即时刷新。
class _TeacherSearchResults extends StatelessWidget {
  const _TeacherSearchResults({required this.viewModel});

  final TeacherScheduleViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final results = viewModel.teacherResults;
    if (viewModel.teacherQuery.trim().isEmpty) {
      return _scrollableHint('输入教师姓名开始搜索');
    }
    if (!viewModel.hasDirectoryCache) {
      return _scrollableHint(viewModel.directoryHint ?? '教师名单尚未同步完成');
    }
    if (results.isEmpty) {
      return _scrollableHint('没有匹配的教师，换个关键词试试');
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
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
                color: AppColors.accentDeep(context),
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
            _teacherSubtitle(viewModel, teacher),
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
            // 结果是**独立子页面**：搜索页永远只做搜索，换一个老师靠系统返回键。
            // 早先是"结果盖在同一页的搜索框下面"，那时再输入姓名也不会回到
            // 搜索列表（界面只看有没有选中教师），看起来就像查完一个就卡住了。
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _TeacherScheduleResultPage(teacher: teacher),
                settings: const RouteSettings(name: '/teacher-schedule/result'),
              ),
            );
          },
        );
      },
    );
  }

  Widget _scrollableHint(String message) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 16),
        AppEmptyHint(message: message),
      ],
    );
  }
}

/// 教师课表结果：**独立的子页面**。
///
/// 刻意不放在搜索页里切换一块区域——结果态下搜索框还挂在顶上，用户会以为能
/// 继续输入换人，但那时输入任何内容都不会回到搜索列表（界面只看「有没有选中
/// 教师」），看起来就像查完一个老师就卡住了、只能退出重进。
///
/// 做成子页面后边界清楚：搜索页永远只做搜索，换一个老师用系统返回键回去再选。
class _TeacherScheduleResultPage extends StatefulWidget {
  const _TeacherScheduleResultPage({required this.teacher});

  final TeacherRef teacher;

  @override
  State<_TeacherScheduleResultPage> createState() =>
      _TeacherScheduleResultPageState();
}

class _TeacherScheduleResultPageState
    extends State<_TeacherScheduleResultPage> {
  late final TeacherScheduleViewModel viewModel = AppScope.of(
    context,
  ).teacherSchedule;

  @override
  void initState() {
    super.initState();
    // 每次进入都拉一次：换教师、或改了周次 / 学期后回来都是当前这份结果。
    // 请求带版本号，中途返回再进别人不会串台。
    unawaited(viewModel.loadTeacherCourses(widget.teacher));
    // 第一次看蹭课结果时引导一次「列表 / 课表」切换（高亮 + 按钮自己变一次），
    // 之后不再出现。
    unawaited(viewModel.maybeStartViewSwitchHint());
  }

  @override
  Widget build(BuildContext context) {
    final teacher = widget.teacher;
    return Scaffold(
      appBar: AppBar(
        title: const Text('教师课表'),
        backgroundColor: Colors.transparent,
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: viewModel.isLoadingTeacherCourses
                  ? null
                  : () =>
                        unawaited(viewModel.loadTeacherCourses(widget.teacher)),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: SafeArea(
        // 结果面板**刻意不带左右内缩**：它原本是搜索页里的一块区域，缩进由
        // 搜索页的 Padding(16) 提供。这里它自己就是一整页，缩进必须在这里补上，
        // 否则标题、周次筛选、冲突筛选、列表与课表会一路贴到屏幕左右边缘。
        // 数值与搜索页保持一致，两个页面看起来才是同一套边距。
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: ListenableBuilder(
            listenable: viewModel,
            builder: (context, child) {
              return AppRefreshView(
                onRefresh: () => viewModel.loadTeacherCourses(widget.teacher),
                child: CourseQueryResultPanel(
                  viewModel: viewModel,
                  // 「机械工程学院 任杰老师 课表」；院系未知时退回「任杰老师 课表」。
                  title: viewModel.resultTitleFor(teacher),
                  isLoading: viewModel.isLoadingTeacherCourses,
                  errorMessage: viewModel.teacherCoursesError,
                  blocks: viewModel.blocksOfTeacherCourses(
                    viewModel.visibleTeacherCourses,
                  ),
                  // 空态把「谁 + 哪个学期 + 哪一周」写清楚：否则用户分不清是
                  // 这位老师真没课，还是被周次 / 学期条件筛掉了。
                  emptyMessage: viewModel.emptyCoursesMessageFor(teacher),
                  listBuilder: (context) =>
                      _TeacherCourseList(viewModel: viewModel),
                ),
              );
            },
          ),
        ),
      ),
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
      physics: const AlwaysScrollableScrollPhysics(),
      // 水平方向不额外内缩：条目左右边界与页面其余内容对齐（结果区已不再
      // 套外层卡片，多出来的 10px 会让条目比头部缩进一截）。
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final slots = entry.slots;
        final first = slots.isEmpty ? null : slots.first;
        final entryBlocks = first == null
            ? const <CourseBlockData>[]
            : viewModel.blocksOfTeacherCourses([entry]);
        final block = entryBlocks.isEmpty ? null : entryBlocks.first;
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
          courseCode: entry.courseCodeForDisplay,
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
          onTap: block == null
              ? null
              : () => showCourseQueryDetails(
                  context,
                  viewModel: viewModel,
                  block: block,
                ),
          conflictLookup: lookup,
        );
      },
    );
  }
}
