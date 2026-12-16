import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_colors.dart';
import '../../app/app_scope.dart';
import '../../app/app_typography.dart';
import '../../app/deferred_navigation.dart';
import '../../models/agenda_entry.dart';
import '../../models/course_block_data.dart';
import '../../models/exam_entry.dart';
import '../../models/course_overlap_order.dart';
import '../../models/pomodoro.dart';
import '../../models/schedule_snapshot.dart';
import '../../views/agenda_page.dart' deferred as agenda_page;
import '../../views/exams_page.dart' deferred as exams_page;
import '../app_field.dart';
import '../app_toast.dart';
import '../course_code_link.dart';

/// 宽屏课表右侧的上下文面板。
///
/// 它有两种状态，和主课表保持同一套数据：
///
/// - 未选中课程：今日/本周待办 + 最近考试倒计时；
/// - 选中课程：课程信息 + 本周随堂笔记 + 大纲与完整详情入口。
///
/// 交互上刻意不做成弹窗：单击课程只切换右侧内容，主课表继续留在原处；
/// 完整详情由「双击卡片」或面板里的按钮进入。
class DesktopScheduleContextPanel extends StatefulWidget {
  const DesktopScheduleContextPanel({
    super.key,
    required this.course,
    required this.week,
    required this.onClearCourse,
    required this.onCourseUpdated,
    this.onOpenDetails,
    this.onClose,
    this.onStartFocus,
    this.peers = const <ScheduleSnapshot>[],
    this.visiblePeerIds = const <String>[],
    this.onPeersChanged,
  });

  /// 当前选中的课程；为空显示今日概览。
  final CourseBlockData? course;

  /// 当前展示的周次；为空表示整学期视图（此时读写共用备注）。
  final int? week;

  final VoidCallback onClearCourse;
  final ValueChanged<CourseBlockData> onCourseUpdated;

  /// 打开完整课程详情（由课表网格的第一个实例处理）。
  final VoidCallback? onOpenDetails;

  /// 收起整个上下文面板。
  final VoidCallback? onClose;

  /// 进入该课程的专注模式（联动番茄钟）。
  final VoidCallback? onStartFocus;

  /// 本机保存的同学课表，用于「课表叠加」勾选。
  final List<ScheduleSnapshot> peers;
  final List<String> visiblePeerIds;
  final ValueChanged<Set<String>>? onPeersChanged;

  @override
  State<DesktopScheduleContextPanel> createState() =>
      _DesktopScheduleContextPanelState();
}

class _DesktopScheduleContextPanelState
    extends State<DesktopScheduleContextPanel> {
  final TextEditingController _note = TextEditingController();
  String? _loadedIdentity;
  bool _saving = false;

  String get _courseIdentity {
    final course = widget.course;
    if (course == null) return '';
    return '${courseOrderIdentity(course)}|${widget.week ?? 'all'}';
  }

  @override
  void initState() {
    super.initState();
    _syncNote(force: true);
  }

  @override
  void didUpdateWidget(covariant DesktopScheduleContextPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_courseIdentity != _loadedIdentity) {
      _syncNote(force: true);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _syncNote({bool force = false}) {
    final course = widget.course;
    if (course == null) {
      _loadedIdentity = null;
      return;
    }
    final identity = _courseIdentity;
    if (!force && _loadedIdentity == identity) return;
    _loadedIdentity = identity;
    _note.text = course.noteForWeek(widget.week);
  }

  Future<void> _saveNote() async {
    final course = widget.course;
    if (course == null || _saving) return;
    setState(() => _saving = true);
    try {
      final updated = await AppScope.of(context).schedule.updateCourseNote(
        course,
        note: _note.text,
        weeks: widget.week == null ? null : {widget.week!},
      );
      if (!mounted) return;
      widget.onCourseUpdated(updated);
      AppToast.show(context, '笔记已保存');
    } catch (error) {
      if (!mounted) return;
      AppToast.show(context, '保存失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        border: Border(
          left: BorderSide(
            color: AppColors.divider(context).withValues(alpha: 0.82),
            width: 0.8,
          ),
        ),
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([
          dependencies.agenda,
          dependencies.exams,
          dependencies.pomodoro,
        ]),
        builder: (context, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context),
              Divider(
                height: 1,
                thickness: 1,
                color: AppColors.divider(context).withValues(alpha: 0.7),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
                  child: widget.course == null
                      ? _buildOverview(context)
                      : _buildCourse(context, widget.course!),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final hasCourse = widget.course != null;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          if (hasCourse)
            IconButton(
              tooltip: '返回今日概览',
              onPressed: widget.onClearCourse,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.only(left: 8, right: 2),
              icon: Icon(Icons.arrow_back_rounded, size: 19, color: secondary),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Icon(
                Icons.today_rounded,
                size: 18,
                color: AppColors.accentDeep(context),
              ),
            ),
          Expanded(
            child: Text(
              hasCourse ? '课程详情' : '今日概览',
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (widget.onClose != null)
            IconButton(
              tooltip: '收起上下文面板',
              onPressed: widget.onClose,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.keyboard_double_arrow_right_rounded,
                size: 20,
                color: secondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCourse(BuildContext context, CourseBlockData course) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final week = widget.week;
    final weekNote = week == null ? '整学期' : '第 $week 周';
    final sections = _sectionText(course);
    final weeksText = course.source == CourseDataSource.exam
        ? (course.examTimeText.isEmpty ? '考试安排' : course.examTimeText)
        : _weekText(course);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 4,
              height: 38,
              margin: const EdgeInsets.only(top: 2, right: 10),
              decoration: BoxDecoration(
                color: AppColors.accentDeep(context),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Expanded(
              child: Text(
                course.title,
                style: TextStyle(
                  color: primary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        if (course.sourceLabel.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.accentTint(context),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              course.sourceLabel,
              style: TextStyle(
                color: accent,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _ContextRow(icon: Icons.schedule_rounded, label: '时间', value: sections),
        _ContextRow(
          icon: Icons.date_range_rounded,
          label: '周次',
          value: weeksText,
        ),
        _ContextRow(
          icon: Icons.place_outlined,
          label: '教室',
          value: course.location.isEmpty ? '未填写' : course.location,
        ),
        _ContextRow(
          icon: Icons.person_outline_rounded,
          label: '教师',
          value: course.teacher.isEmpty ? '未填写' : course.teacher,
        ),
        if (course.courseCode.isNotEmpty) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              SizedBox(
                width: 60,
                child: Text(
                  '大纲',
                  style: TextStyle(color: secondary, fontSize: 12),
                ),
              ),
              Expanded(
                child: CourseCodeLink(
                  courseCode: course.courseCode,
                  courseName: course.title,
                  compact: false,
                  showLabel: true,
                  color: accent,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                '随堂笔记 · $weekNote',
                style: TextStyle(
                  color: primary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (week != null)
              Text('只记这一周', style: TextStyle(color: secondary, fontSize: 10.5)),
          ],
        ),
        const SizedBox(height: 8),
        AppTextField(
          controller: _note,
          hintText: '记录本节课的要点、作业或疑问…',
          maxLines: 4,
          minLines: 3,
          textInputAction: TextInputAction.newline,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : _saveNote,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accentButtonSurface(context),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.save_outlined, size: 16),
                label: Text(_saving ? '保存中…' : '保存笔记'),
              ),
            ),
            const SizedBox(width: 8),
            if (widget.onOpenDetails != null)
              OutlinedButton(
                onPressed: widget.onOpenDetails,
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Text('完整详情'),
              ),
          ],
        ),
        if (widget.onStartFocus != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: widget.onStartFocus,
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                minimumSize: const Size(0, 38),
              ),
              icon: const Icon(Icons.center_focus_strong_outlined, size: 17),
              label: const Text('开始专注 · 番茄钟'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          '双击课程卡片可打开完整详情，在那里编辑课程、颜色与周次备注。',
          style: AppType.caption.copyWith(color: secondary, height: 1.5),
        ),
      ],
    );
  }

  /// 右侧面板里的一行极简番茄钟：不离开当前上下文也能开始/暂停。
  Widget _buildPomodoroQuick(BuildContext context) {
    final pomodoro = AppScope.of(context).pomodoro;
    final running = pomodoro.status == PomodoroStatus.running;
    final idle = pomodoro.status == PomodoroStatus.idle;
    final accent = AppColors.accentDeep(context);
    final detail = switch (pomodoro.status) {
      PomodoroStatus.idle => '准备开始 ${pomodoro.phase.label}',
      PomodoroStatus.running => '${pomodoro.phase.label}中',
      PomodoroStatus.paused => '${pomodoro.phase.label}已暂停',
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 8, 9),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.55),
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.accentTint(context),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.timer_outlined, size: 18, color: accent),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '专注计时',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '${pomodoro.clockText} · $detail',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: running ? pomodoro.pause : pomodoro.start,
            style: TextButton.styleFrom(
              foregroundColor: accent,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(running ? '暂停' : (idle ? '开始' : '继续')),
          ),
          if (!idle)
            IconButton(
              tooltip: '重置番茄钟',
              onPressed: pomodoro.reset,
              icon: Icon(
                Icons.refresh_rounded,
                size: 16,
                color: AppColors.textSecondary(context),
              ),
              style: IconButton.styleFrom(
                fixedSize: const Size(28, 28),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOverview(BuildContext context) {
    final agenda = AppScope.of(context).agenda;
    final exams = AppScope.of(context).exams;
    final now = DateTime.now();
    final today = AgendaEntry.dayOnly(now);
    final weekEnd = today.add(const Duration(days: 7));
    final todayEntries = agenda
        .entriesBetween(today, today)
        .where((entry) => !entry.done)
        .toList();
    final weekEntries =
        agenda
            .entriesBetween(today.add(const Duration(days: 1)), weekEnd)
            .where((entry) => !entry.done)
            .toList()
          ..sort(_compareAgenda);
    final upcomingExams = exams.sortedExams
        .where((exam) {
          final start = exam.timeRange?.start;
          return start != null && start.isAfter(now);
        })
        .take(2)
        .toList();
    final secondary = AppColors.textSecondary(context);
    final primary = AppColors.textPrimary(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${today.month} 月 ${today.day} 日 ${_weekdayLabel(today)}',
          style: TextStyle(
            color: primary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '不离开课表，顺手看一眼今天的安排。',
          style: AppType.caption.copyWith(color: secondary),
        ),
        const SizedBox(height: 14),
        _buildPomodoroQuick(context),
        const SizedBox(height: 18),
        _sectionTitle(
          context,
          '今日待办',
          actionLabel: '打开日程',
          onAction: () => unawaited(
            pushDeferredPage(
              context,
              load: agenda_page.loadLibrary,
              path: '/agenda',
              builder: () => agenda_page.AgendaPage(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (todayEntries.isEmpty)
          _emptyHint(context, '今天没有待办，给自己留一点空白。')
        else
          for (final entry in todayEntries.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _AgendaRow(entry: entry, showDay: false),
            ),
        if (todayEntries.length > 4)
          _moreHint(context, '还有 ${todayEntries.length - 4} 条，打开日程查看'),
        const SizedBox(height: 18),
        _sectionTitle(context, '本周安排'),
        const SizedBox(height: 6),
        if (weekEntries.isEmpty)
          _emptyHint(context, '接下来一周还没有安排。')
        else
          for (final entry in weekEntries.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _AgendaRow(entry: entry, showDay: true, today: today),
            ),
        if (weekEntries.length > 4)
          _moreHint(context, '本周还有 ${weekEntries.length - 4} 条安排'),
        const SizedBox(height: 18),
        _sectionTitle(
          context,
          '考试倒计时',
          actionLabel: '全部考试',
          onAction: () => unawaited(
            pushDeferredPage(
              context,
              load: exams_page.loadLibrary,
              path: '/exams',
              builder: () => exams_page.ExamsPage(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (upcomingExams.isEmpty)
          _emptyHint(context, '近期没有安排考试。')
        else
          for (final exam in upcomingExams)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _ExamRow(exam: exam, today: today),
            ),
        const SizedBox(height: 18),
        _sectionTitle(context, '课表叠加'),
        const SizedBox(height: 4),
        if (widget.peers.isEmpty)
          _emptyHint(context, '还没有保存同学课表。可在「工具箱 → 课表协作」里添加，之后再从这里勾选叠加。')
        else ...[
          Text(
            '勾选后以半透明斜纹叠加到主课表，方便对照冲突与共同空闲。',
            style: AppType.caption.copyWith(color: secondary, height: 1.45),
          ),
          const SizedBox(height: 6),
          for (final peer in widget.peers)
            _PeerOverlayRow(
              peer: peer,
              selected: widget.visiblePeerIds.contains(peer.id),
              onChanged: (value) {
                final next = {...widget.visiblePeerIds};
                if (value) {
                  next.add(peer.id);
                } else {
                  next.remove(peer.id);
                }
                widget.onPeersChanged?.call(next);
              },
            ),
        ],
        const SizedBox(height: 8),
        Text(
          '点击左侧课程卡片，这里会切换到课程详情与随堂笔记。',
          style: AppType.caption.copyWith(color: secondary, height: 1.5),
        ),
      ],
    );
  }

  Widget _sectionTitle(
    BuildContext context,
    String title, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accentDeep(context),
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(actionLabel),
          ),
      ],
    );
  }

  Widget _emptyHint(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 12,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _moreHint(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 11,
          height: 1.5,
        ),
      ),
    );
  }

  String _sectionText(CourseBlockData course) {
    final start = course.startSection + 1;
    final end = course.startSection + course.sectionCount;
    if (course.source == CourseDataSource.exam &&
        course.examTimeText.isNotEmpty) {
      return course.examTimeText;
    }
    return course.sectionCount <= 1 ? '第 $start 节' : '第 $start–$end 节';
  }

  String _weekText(CourseBlockData course) {
    final weeks = [...course.activeWeeks]..sort();
    if (weeks.isEmpty) return '暂无周次信息';
    final ranges = <String>[];
    var start = weeks.first;
    var previous = weeks.first;
    for (var i = 1; i < weeks.length; i++) {
      if (weeks[i] == previous + 1) {
        previous = weeks[i];
      } else {
        ranges.add(start == previous ? '$start' : '$start–$previous');
        start = previous = weeks[i];
      }
    }
    ranges.add(start == previous ? '$start' : '$start–$previous');
    final text = '第 ${ranges.join('、')} 周';
    return course.weeksUnconfirmed ? '$text（待确认）' : text;
  }

  int _compareAgenda(AgendaEntry a, AgendaEntry b) {
    final dateA = a.date ?? DateTime(9999);
    final dateB = b.date ?? DateTime(9999);
    final byDate = dateA.compareTo(dateB);
    if (byDate != 0) return byDate;
    return (a.startMinute ?? 9999).compareTo(b.startMinute ?? 9999);
  }
}

class _ContextRow extends StatelessWidget {
  const _ContextRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: secondary),
          ),
          const SizedBox(width: 7),
          SizedBox(
            width: 34,
            child: Text(
              label,
              style: TextStyle(color: secondary, fontSize: 12, height: 1.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: primary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AgendaRow extends StatelessWidget {
  const _AgendaRow({required this.entry, required this.showDay, this.today});

  final AgendaEntry entry;
  final bool showDay;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final date = entry.date;
    final dayLabel = showDay && date != null
        ? '${date.month}/${date.day} 周${_weekdayShort(date)}'
        : '';
    final time = _timeLabel(entry);
    final meta = [
      if (dayLabel.isNotEmpty) dayLabel,
      if (time.isNotEmpty) time,
    ].join('  ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 5),
            decoration: BoxDecoration(
              color: entry.isTodo ? secondary : accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: primary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: secondary, fontSize: 10.5),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamRow extends StatelessWidget {
  const _ExamRow({required this.exam, required this.today});

  final ExamEntry exam;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final start = exam.timeRange?.start;
    final days = start == null
        ? null
        : DateTime(start.year, start.month, start.day).difference(today).inDays;
    final countdown = switch (days) {
      null => '时间待确认',
      0 => '今天',
      1 => '明天',
      _ => '$days 天后',
    };
    final timeText = exam.examTime.isEmpty ? '时间待确认' : exam.examTime;
    final room = exam.examRoom.isEmpty ? '考场待确认' : exam.examRoom;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.55),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  exam.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: primary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  countdown,
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$timeText  ·  $room',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: secondary, fontSize: 11, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _PeerOverlayRow extends StatelessWidget {
  const _PeerOverlayRow({
    required this.peer,
    required this.selected,
    required this.onChanged,
  });

  final ScheduleSnapshot peer;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => onChanged(!selected),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: Checkbox(
                value: selected,
                onChanged: (value) => onChanged(value ?? false),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                peer.displayOwner,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: primary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${peer.courses.length} 门课',
              style: TextStyle(color: secondary, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}

String _weekdayLabel(DateTime date) {
  const labels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return labels[date.weekday - 1];
}

String _weekdayShort(DateTime date) {
  const labels = ['一', '二', '三', '四', '五', '六', '日'];
  return labels[date.weekday - 1];
}

String _timeLabel(AgendaEntry entry) {
  if (entry.isTodo) {
    final minute = entry.startMinute;
    if (minute == null) return '';
    return '${_clock(minute)} 前';
  }
  if (entry.allDay) return '全天';
  final start = entry.startMinute;
  final end = entry.endMinute;
  if (start == null) return '';
  if (end == null) return _clock(start);
  return '${_clock(start)}–${_clock(end)}';
}

String _clock(int minute) {
  final normalized = minute % 1440;
  final h = (normalized ~/ 60).toString().padLeft(2, '0');
  final m = (normalized % 60).toString().padLeft(2, '0');
  return '$h:$m';
}
