import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/experiment_task.dart';
import '../services/session_exception.dart';
import '../services/syjx_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/list_skeleton.dart';
import '../widgets/semester_selector.dart';

/// 实验系统（只读）。
///
/// 只展示实验教学管理系统里的实验安排，不提供选课、预约、报名、修改
/// 任何数据的能力。接口契约见 `docs/实验教学管理系统接口.md`。
class ExperimentPage extends StatefulWidget {
  const ExperimentPage({super.key});

  @override
  State<ExperimentPage> createState() => _ExperimentPageState();
}

class _ExperimentPageState extends State<ExperimentPage> {
  late final SyjxService _service;
  final Map<String, ExperimentSnapshot> _cache = {};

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
    // didChangeDependencies 处于 build 阶段，这里只登记首帧后的加载。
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('实验系统'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => _load(semester: _semester, force: true),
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

    final tasks = snapshot.tasks;
    final scheduled = tasks.where((t) => t.scheduled).toList();
    final unscheduled = tasks.where((t) => !t.scheduled).toList();
    final groups = _groupByDate(scheduled);

    return RefreshIndicator(
      onRefresh: () => _load(semester: _semester, force: true),
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + bottomSafePadding(context)),
        children: [
          _buildHeader(context, snapshot, scheduled),
          const SizedBox(height: 12),
          if (scheduled.isEmpty && unscheduled.isEmpty)
            _Placeholder(
              icon: Icons.event_available_outlined,
              title: '这个学期没有实验',
              detail: '实验教学管理系统里没有查到本学期的实验任务。',
              onRetry: () => _load(semester: _semester, force: true),
            ),
          for (final group in groups.entries) ...[
            _buildDateHeader(context, group.key, group.value.first),
            const SizedBox(height: 8),
            for (final task in group.value) ...[
              _ExperimentCard(task: task),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 6),
          ],
          if (unscheduled.isNotEmpty) ...[
            const SizedBox(height: 6),
            _buildSectionTitle(context, '待排课', '${unscheduled.length} 项'),
            const SizedBox(height: 8),
            for (final task in unscheduled) ...[
              _ExperimentCard(task: task, muted: true),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  /// 按日期分组，组内保持服务端给出的先后顺序。
  Map<DateTime, List<ExperimentTask>> _groupByDate(List<ExperimentTask> tasks) {
    final groups = <DateTime, List<ExperimentTask>>{};
    for (final task in tasks) {
      final date = task.date!;
      final key = DateTime(date.year, date.month, date.day);
      groups.putIfAbsent(key, () => <ExperimentTask>[]).add(task);
    }
    return Map.fromEntries(
      groups.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ExperimentSnapshot snapshot,
    List<ExperimentTask> scheduled,
  ) {
    final done = scheduled.where((t) => t.action.contains('完成')).length;
    final upcoming = snapshot.upcoming.length;
    final accent = AppColors.accentDeep(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SemesterSelector(
          value: snapshot.semesters.map((s) => s.value).toList(growable: false),
          selected: snapshot.semester,
          onChanged: (value) => _load(semester: value),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: AppColors.cardSoft(context),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              _Metric(
                label: '已排定',
                value: '${scheduled.length}',
                accent: accent,
              ),
              _divider(context),
              _Metric(label: '待进行', value: '$upcoming', accent: accent),
              _divider(context),
              _Metric(label: '已完成', value: '$done', accent: accent),
            ],
          ),
        ),
        if (_loading)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _buildProgress(context),
          ),
      ],
    );
  }

  Widget _divider(BuildContext context) => Container(
    width: 1,
    height: 28,
    color: AppColors.divider(context),
  );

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

  Widget _buildDateHeader(
    BuildContext context,
    DateTime date,
    ExperimentTask sample,
  ) {
    final today = DateTime.now();
    final isToday = date.year == today.year &&
        date.month == today.month &&
        date.day == today.day;
    final weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final weekday = weekdayNames[date.weekday - 1];
    final accent = AppColors.accentDeep(context);

    return Padding(
      padding: const EdgeInsets.only(left: 2, top: 4),
      child: Row(
        children: [
          Text(
            '${date.month}月${date.day}日',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: isToday ? accent : AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            weekday,
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          if (sample.week > 0) ...[
            const SizedBox(width: 8),
            Text(
              '第${sample.week}周',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          if (isToday) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '今天',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title, String trailing) {
    return Row(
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
    );
  }
}

class _ExperimentCard extends StatelessWidget {
  const _ExperimentCard({required this.task, this.muted = false});

  final ExperimentTask task;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final done = task.action.contains('完成');
    final pending = !task.scheduled;
    final secondary = AppColors.textSecondary(context);
    final primary = AppColors.textPrimary(context);
    final isPast = task.date != null &&
        task.date!.isBefore(
          DateTime.now().subtract(const Duration(days: 1)),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: muted ? AppColors.cardSoft(context) : AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 60,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.scheduled ? task.startTime : '--:--',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: pending || isPast ? secondary : primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  task.scheduled ? task.endTime : '待排课',
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        task.name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: pending ? secondary : primary,
                          height: 1.25,
                        ),
                      ),
                    ),
                    if (done)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: accent,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    if (task.place.isNotEmpty)
                      _Info(
                        icon: Icons.location_on_outlined,
                        text: task.place,
                        color: secondary,
                      ),
                    if (task.period.isNotEmpty)
                      _Info(
                        icon: Icons.schedule_outlined,
                        text: task.period,
                        color: secondary,
                      ),
                    if (task.teacher.isNotEmpty)
                      _Info(
                        icon: Icons.person_outline_rounded,
                        text: task.teacher,
                        color: secondary,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _courseLine(task),
                  style: TextStyle(fontSize: 12, color: secondary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (task.reportDue.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '报告截止 ${task.reportDue}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: secondary.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _courseLine(ExperimentTask task) {
    final code = task.courseCode.isEmpty ? '' : '${task.courseCode} · ';
    final hours = task.hours.isEmpty ? '' : ' · ${task.hours} 学时';
    return '$code${task.courseName}$hours';
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 3),
        Text(text, style: TextStyle(fontSize: 12, color: color)),
      ],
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
              fontSize: 11.5,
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
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(24, 80, 24, 24 + bottomSafePadding(context)),
      children: [
        Icon(icon, size: 44, color: AppColors.textSecondary(context)),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary(context),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: AppColors.textSecondary(context),
          ),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: 18),
          Center(
            child: FilledButton.tonal(
              onPressed: onRetry,
              child: const Text('重新加载'),
            ),
          ),
        ],
      ],
    );
  }
}
