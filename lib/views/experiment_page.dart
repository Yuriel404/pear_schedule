import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../models/experiment_task.dart';
import '../services/session_exception.dart';
import '../services/syjx_service.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/list_skeleton.dart';
import '../widgets/semester_selector.dart';

/// 实验系统（只读）。
///
/// 按「学期 → 课程 → 实验」组织：课程卡收起时能一屏看完全部课程，
/// 展开后显示该课每个实验的时间、地点与报告截止日期。
/// 只展示实验教学管理系统里的数据，不提供选课、预约、报名等写操作。
/// 接口契约见 `docs/实验教学管理系统接口.md`。
class ExperimentPage extends StatefulWidget {
  const ExperimentPage({super.key, this.embedded = false});

  /// 嵌入桌面「大纲/实验」模块时隐藏自己的 AppBar，由外层提供标题区。
  final bool embedded;

  @override
  State<ExperimentPage> createState() => ExperimentPageState();
}

class ExperimentPageState extends State<ExperimentPage> {
  late final SyjxService _service;
  final Map<String, ExperimentSnapshot> _cache = {};

  /// 已展开的课程，键是「课程号|课程名」。
  final Set<String> _expanded = {};

  bool _started = false;
  bool _loading = true;
  String? _error;
  ExperimentSnapshot? _snapshot;
  String? _semester;
  int _progressDone = 0;
  int _progressTotal = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final scope = AppScope.of(context);
    _service = SyjxService(
      sessionPersistence: scope.sessionPersistence,
      diagnostics: scope.diagnostics,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load({String? semester, bool force = false}) async {
    final cached = semester == null ? null : _cache[semester];
    if (cached != null && !force) {
      setState(() {
        _snapshot = cached;
        _semester = cached.semester;
        _loading = false;
        _error = null;
        _expanded
          ..clear()
          ..addAll(_defaultExpanded(cached));
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _progressDone = 0;
      _progressTotal = 0;
    });
    try {
      final snapshot = await _service.fetch(
        semester: semester,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _progressDone = done;
            _progressTotal = total;
          });
        },
      );
      if (!mounted) return;
      _cache[snapshot.semester] = snapshot;
      setState(() {
        _snapshot = snapshot;
        _semester = snapshot.semester;
        _loading = false;
        _expanded
          ..clear()
          ..addAll(_defaultExpanded(snapshot));
      });
    } on SessionExpiredException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '读取失败：$error';
        _loading = false;
      });
    }
  }

  /// 默认展开第一门未完成的课程。全都完成时不展开，避免一屏撑满。
  Set<String> _defaultExpanded(ExperimentSnapshot snapshot) {
    for (final course in snapshot.courses) {
      if (!course.finished) return {_courseKey(course)};
    }
    return {};
  }

  static String _courseKey(ExperimentCourse course) =>
      '${course.code}|${course.name}';

  /// 供外层模块页的刷新按钮调用。
  void reload() => unawaited(_load(semester: _semester, force: true));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: widget.embedded ? Colors.transparent : null,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('实验系统'),
              backgroundColor: Colors.transparent,
              actions: [
                if (AppRefreshView.showExplicitRefreshAction)
                  IconButton(
                    tooltip: '刷新',
                    onPressed: _loading ? null : reload,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
              ],
            ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _snapshot == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          _buildProgress(context),
          const SizedBox(height: 16),
          const ListSkeleton(),
        ],
      );
    }

    final error = _error;
    if (error != null && _snapshot == null) {
      return _Placeholder(
        icon: Icons.science_outlined,
        title: '暂时读不到实验安排',
        detail: error,
        onRetry: () => _load(semester: _semester, force: true),
      );
    }

    final snapshot = _snapshot;
    if (snapshot == null) {
      return _Placeholder(
        icon: Icons.science_outlined,
        title: '暂无数据',
        detail: '还没有读取到实验安排。',
        onRetry: () => _load(force: true),
      );
    }

    final unfinished = snapshot.unfinishedCourses;
    final finished = snapshot.finishedCourses;

    return AppRefreshView(
      onRefresh: () => _load(semester: _semester, force: true),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          14,
          4,
          14,
          16 + bottomSafePadding(context),
        ),
        children: [
          _buildHeader(context, snapshot, unfinished, finished),
          const SizedBox(height: 10),
          if (unfinished.isEmpty && finished.isEmpty)
            _Placeholder(
              icon: Icons.event_available_outlined,
              title: '这个学期没有实验',
              detail: '实验教学管理系统里没有查到本学期的实验任务。',
              onRetry: () => _load(semester: _semester, force: true),
              inline: true,
            ),
          if (unfinished.isNotEmpty) ...[
            _buildSectionTitle(context, '未完成', '${unfinished.length} 门'),
            const SizedBox(height: 8),
            for (final course in unfinished) ...[
              _buildCourseCard(context, course),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 8),
          ],
          if (finished.isNotEmpty) ...[
            _buildSectionTitle(context, '已完成', '${finished.length} 门'),
            const SizedBox(height: 8),
            for (final course in finished) ...[
              _buildCourseCard(context, course, muted: true),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ExperimentSnapshot snapshot,
    List<ExperimentCourse> unfinished,
    List<ExperimentCourse> finished,
  ) {
    final accent = AppColors.accentDeep(context);
    final upcoming = snapshot.upcoming.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SemesterSelector(
          value: snapshot.semesters.map((s) => s.value).toList(growable: false),
          selected: snapshot.semester,
          onChanged: (value) => _load(semester: value),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.cardSoft(context),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              _Metric(
                label: '未完成课程',
                value: '${unfinished.length}',
                accent: accent,
              ),
              _divider(context),
              _Metric(
                label: '已完成课程',
                value: '${finished.length}',
                accent: accent,
              ),
              _divider(context),
              _Metric(label: '待进行实验', value: '$upcoming', accent: accent),
            ],
          ),
        ),
        if (_loading)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _buildProgress(context),
          ),
      ],
    );
  }

  Widget _divider(BuildContext context) =>
      Container(width: 1, height: 28, color: AppColors.divider(context));

  Widget _buildProgress(BuildContext context) {
    final text = _progressTotal > 0
        ? '正在读取课程 $_progressDone/$_progressTotal'
        : '正在连接实验系统';
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.accentDeep(context),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(
    BuildContext context,
    String title,
    String trailing,
  ) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const Spacer(),
          Text(
            trailing,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCourseCard(
    BuildContext context,
    ExperimentCourse course, {
    bool muted = false,
  }) {
    final key = _courseKey(course);
    final secondary = AppColors.textSecondary(context);

    return Container(
      decoration: BoxDecoration(
        color: muted ? AppColors.cardSoft(context) : AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey<String>('course-$key'),
          initiallyExpanded: _expanded.contains(key),
          onExpansionChanged: (expanded) {
            setState(() {
              if (expanded) {
                _expanded.add(key);
              } else {
                _expanded.remove(key);
              }
            });
          },
          tilePadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          shape: const Border(),
          collapsedShape: const Border(),
          iconColor: secondary,
          collapsedIconColor: secondary,
          title: Text(
            course.name,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                for (final part in course.metaParts)
                  Text(
                    part,
                    style: TextStyle(fontSize: 11.5, color: secondary),
                  ),
              ],
            ),
          ),
          children: [
            for (var i = 0; i < course.tasks.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 14,
                  color: AppColors.divider(context).withValues(alpha: 0.4),
                ),
              _ExperimentRow(
                task: course.tasks[i],
                showDate:
                    i == 0 ||
                    !_sameDay(course.tasks[i - 1].date, course.tasks[i].date),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 左侧时间轴只在同一天的第一条显示日期。
  static bool _sameDay(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

class _ExperimentRow extends StatelessWidget {
  const _ExperimentRow({required this.task, required this.showDate});

  final ExperimentTask task;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final primary = AppColors.textPrimary(context);
    final done = task.action.contains('完成');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 左列让给日期，做时间轴：列表按上课时间排序，日期从上往下递增。
        // 系统给的项目编号不能改，改放到标题后面，标明它是「编号」不是「顺序」。
        SizedBox(
          width: 42,
          child: showDate && task.shortDate.isNotEmpty
              ? Text(
                  task.shortDate,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: primary,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      task.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: primary,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (task.index.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      '[${task.index}]',
                      style: TextStyle(fontSize: 11, color: secondary),
                    ),
                  ],
                  if (task.action.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    _StatusChip(label: task.action, done: done),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                task.scheduleDateLine.isEmpty ? '未排课' : task.scheduleDateLine,
                style: TextStyle(fontSize: 12, color: primary),
              ),
              if (task.scheduleWeekLine.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  task.scheduleWeekLine,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ],
              if (task.place.isNotEmpty)
                _KeyValueRow(label: '地点', value: task.place),
              if (task.teacher.isNotEmpty)
                _KeyValueRow(label: '教师', value: task.teacher),
              if (task.reportDue.isNotEmpty)
                _KeyValueRow(label: '提交截止', value: task.reportDue),
            ],
          ),
        ),
      ],
    );
  }
}

/// `地点 基础实验楼103` 这样的小标签行，标签用次要色，值用正文色。
/// 键值行：标签固定列宽并右对齐，值左对齐。
///
/// 这样「地点」「教师」「提交截止」的冒号排成一列，三个值也排成一列，
/// 竖着扫比逐行找标签快。标签宽度按最长的一条（提交截止：）取值。
class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  static const double _labelWidth = 60;

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _labelWidth,
            child: Text(
              '$label：',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11.5, color: secondary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 操作列的小状态标签，例如 `已选`、`完成`、`未开课`。
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final color = done ? accent : secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: accent,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    required this.detail,
    this.onRetry,
    this.inline = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? onRetry;

  /// 为 true 时不自己建滚动视图，用于夹在已有列表里的场合。
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final content = AppEmptyState(
      icon: icon,
      title: title,
      message: detail,
      variant: AppEmptyStateVariant.plain,
      actions: <Widget>[
        if (onRetry != null)
          FilledButton.tonal(onPressed: onRetry, child: const Text('重新加载')),
      ],
    );
    // 作为整页正文时自己带滚动视图（顶部留出与页头一致的距离）；
    // 夹在列表里时只排内容——列表已经在滚动，再套一层视口会因高度无界报错。
    if (inline) return content;
    return ListView(
      padding: EdgeInsets.fromLTRB(24, 80, 24, 24 + bottomSafePadding(context)),
      children: [content],
    );
  }
}
