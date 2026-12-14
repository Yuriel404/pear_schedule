import 'package:flutter/material.dart';

import 'app_sheet.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../models/agenda_entry.dart';
import '../models/agenda_recurrence.dart';
import '../models/course_block_data.dart';

/// 编辑弹层的结果。
class AgendaEditorResult {
  const AgendaEditorResult._({this.entry, this.deleted = false});

  const AgendaEditorResult.save(AgendaEntry entry) : this._(entry: entry);

  const AgendaEditorResult.delete() : this._(deleted: true);

  final AgendaEntry? entry;
  final bool deleted;
}

/// 打开日程 / 待办的编辑弹层。
///
/// 返回 null 表示用户取消（含下拉关闭），此时调用方不应写入任何数据。
Future<AgendaEditorResult?> showAgendaEditor(
  BuildContext context, {
  required AgendaEntry initial,
  List<CourseBlockData> courseOptions = const [],
  bool allowDelete = false,
}) {
  return showAppSheet<AgendaEditorResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _AgendaEditorSheet(
      initial: initial,
      courseOptions: courseOptions,
      allowDelete: allowDelete,
    ),
  );
}

class _AgendaEditorSheet extends StatefulWidget {
  const _AgendaEditorSheet({
    required this.initial,
    required this.courseOptions,
    required this.allowDelete,
  });

  final AgendaEntry initial;
  final List<CourseBlockData> courseOptions;
  final bool allowDelete;

  @override
  State<_AgendaEditorSheet> createState() => _AgendaEditorSheetState();
}

class _AgendaEditorSheetState extends State<_AgendaEditorSheet> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late final TextEditingController _location;
  late AgendaEntryKind _kind;
  late DateTime? _date;
  late int? _startMinute;
  late int? _endMinute;
  late bool _allDay;
  late String _courseKey;
  late String _courseTitle;
  late Set<int> _reminders;
  late AgendaRepeatPreset _repeat;
  late final TextEditingController _customRule;
  String? _error;

  // 切到待办时把日程的草稿暂存起来，切回日程原样恢复。
  // 以前直接清空结束时刻，点错一下类型再切回来，填好的时间就没了。
  int? _stashEventStart;
  int? _stashEventEnd;
  bool _stashAllDay = false;

  bool get _isTodo => _kind == AgendaEntryKind.todo;

  /// 有没有确定的时刻。全天日程与没有截止时刻的待办算不出提醒时间，
  /// 因此不给提醒选项，而不是给一个会被忽略的开关。
  bool get _hasTimeAnchor =>
      _date != null && _startMinute != null && (_isTodo || !_allDay);

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _title = TextEditingController(text: initial.title);
    _note = TextEditingController(text: initial.note);
    _location = TextEditingController(text: initial.location);
    _kind = initial.kind;
    _date = initial.date;
    _startMinute = initial.startMinute;
    _endMinute = initial.endMinute;
    _allDay = initial.allDay;
    _courseKey = initial.courseKey;
    _courseTitle = initial.courseTitle;
    _reminders = {...initial.reminderOffsets};
    _repeat = AgendaRepeat.presetOf(initial.rrule, initial.date ?? _date ?? DateTime.now());
    _customRule = TextEditingController(
      text: _repeat == AgendaRepeatPreset.custom ? (initial.rrule ?? '') : '',
    );
    if (initial.kind == AgendaEntryKind.event) {
      _stashEventStart = initial.startMinute;
      _stashEventEnd = initial.endMinute;
      _stashAllDay = initial.allDay;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _location.dispose();
    _customRule.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.88;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppRadius.large),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.divider(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.allowDelete ? '编辑' : '新建',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: AppColors.textPrimary(context),
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      if (widget.allowDelete)
                        IconButton(
                          tooltip: '删除',
                          onPressed: _confirmDelete,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    children: [
                      _buildKindSwitch(),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _title,
                        autofocus: !widget.allowDelete,
                        textInputAction: TextInputAction.done,
                        maxLength: 60,
                        style: TextStyle(color: AppColors.textPrimary(context)),
                        decoration: _fieldDecoration(context, '标题'),
                        onSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 4),
                      if (_isTodo)
                        ..._buildTodoFields()
                      else
                        ..._buildEventFields(),
                      if (_date != null) ...[
                        const SizedBox(height: 8),
                        _buildRepeatRow(),
                      ],
                      const SizedBox(height: 8),
                      _buildCourseRow(),
                      if (!_isTodo) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _location,
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                          ),
                          decoration: _fieldDecoration(context, '地点'),
                        ),
                      ],
                      if (_hasTimeAnchor) ...[
                        const SizedBox(height: 12),
                        _buildReminderRow(),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _note,
                        minLines: 2,
                        maxLines: 4,
                        maxLength: 500,
                        style: TextStyle(color: AppColors.textPrimary(context)),
                        decoration: _fieldDecoration(context, '备注'),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _submit,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text('保存'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKindSwitch() {
    return SegmentedButton<AgendaEntryKind>(
      segments: const [
        ButtonSegment(
          value: AgendaEntryKind.event,
          icon: Icon(Icons.event_rounded, size: 18),
          label: Text('日程'),
        ),
        ButtonSegment(
          value: AgendaEntryKind.todo,
          icon: Icon(Icons.check_circle_outline_rounded, size: 18),
          label: Text('待办'),
        ),
      ],
      selected: {_kind},
      showSelectedIcon: false,
      onSelectionChanged: (value) {
        final next = value.first;
        if (next == _kind) return;
        setState(() {
          _kind = next;
          if (next == AgendaEntryKind.todo) {
            // 日程转待办：保留日期，把开始时刻当作截止时刻，结束时刻暂存。
            _stashEventStart = _startMinute;
            _stashEventEnd = _endMinute;
            _stashAllDay = _allDay;
            _endMinute = null;
            _allDay = false;
          } else {
            // 切回日程：恢复刚才的东西，没有草稿时按开始时刻补一小时。
            _startMinute = _stashEventStart ?? _startMinute;
            _allDay = _stashAllDay;
            _endMinute =
                _stashEventEnd ??
                (_startMinute == null
                    ? null
                    : (_startMinute! + 60).clamp(0, 24 * 60));
          }
          _error = null;
        });
      },
    );
  }

  List<Widget> _buildEventFields() {
    return [
      const SizedBox(height: 8),
      _SheetRow(
        label: '日期',
        value: _date == null ? '未选择' : _formatDate(context, _date!),
        onTap: _pickDate,
      ),
      _SheetRow(
        label: '全天',
        value: _allDay ? '是' : '否',
        trailing: Switch.adaptive(
          value: _allDay,
          onChanged: (value) => setState(() {
            _allDay = value;
            if (value) {
              _startMinute = null;
              _endMinute = null;
            } else {
              _startMinute ??= 8 * 60;
              _endMinute ??= 9 * 60;
            }
          }),
        ),
      ),
      if (!_allDay) ...[
        _SheetRow(
          label: '开始',
          value: _startMinute == null
              ? '未设置'
              : AgendaEntry.formatMinute(_startMinute!),
          onTap: () => _pickTime(isStart: true),
        ),
        _SheetRow(
          label: '结束',
          value: _endMinute == null
              ? '未设置'
              : _endMinute! > 24 * 60
              ? '次日 ${AgendaEntry.formatMinute(_endMinute! - 24 * 60)}'
              : AgendaEntry.formatMinute(_endMinute!),
          onTap: () => _pickTime(isStart: false),
        ),
      ],
    ];
  }

  List<Widget> _buildTodoFields() {
    return [
      _SheetRow(
        label: '截止日期',
        value: _date == null ? '不设日期' : _formatDate(context, _date!),
        onTap: _pickDate,
        onClear: _date == null ? null : () => setState(() => _date = null),
      ),
      _SheetRow(
        label: '截止时刻',
        value: _startMinute == null
            ? '当天内'
            : AgendaEntry.formatMinute(_startMinute!),
        onTap: _pickTimeForTodo,
        onClear: _startMinute == null
            ? null
            : () => setState(() => _startMinute = null),
      ),
    ];
  }

  /// 把预设与自定义输入折成 RRULE 文本；不重复时返回 null。
  String? _resolvedRule() {
    if (_repeat == AgendaRepeatPreset.none) return null;
    if (_repeat == AgendaRepeatPreset.custom) {
      final text = _customRule.text.trim();
      return text.isEmpty ? null : text;
    }
    final date = _date;
    if (date == null) return null;
    return AgendaRepeat.ruleOf(_repeat, date);
  }

  /// 重复规则。只在有日期时出现：没有锚点算不出「每周几」。
  Widget _buildRepeatRow() {
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<AgendaRepeatPreset>(
            initialValue: _repeat,
            isExpanded: true,
            decoration: _fieldDecoration(context, '重复'),
            items: [
              for (final preset in AgendaRepeatPreset.values)
                DropdownMenuItem(
                  value: preset,
                  child: Text(AgendaRepeat.labelOf(preset)),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() => _repeat = value);
            },
          ),
        ),
        if (_repeat == AgendaRepeatPreset.custom) ...[
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _customRule,
              style: TextStyle(color: AppColors.textPrimary(context)),
              decoration: _fieldDecoration(context, '如 FREQ=WEEKLY;INTERVAL=2'),
            ),
          ),
        ],
      ],
    );
  }

  /// 提醒选择：可多选，点一下加上，再点一下去掉。
  Widget _buildReminderRow() {
    final options = <(int, String)>[
      (0, '准点'),
      (5, '提前 5 分钟'),
      (15, '提前 15 分钟'),
      (30, '提前 30 分钟'),
      (60, '提前 1 小时'),
      (1440, '提前 1 天'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '提醒',
          style: TextStyle(
            fontSize: 12.5,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              FilterChip(
                label: Text(option.$2),
                selected: _reminders.contains(option.$1),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _reminders.add(option.$1);
                    } else {
                      _reminders.remove(option.$1);
                    }
                  });
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildCourseRow() {
    final options = widget.courseOptions;
    // 没有任何课程可选、也没关联过课程时不显示这一行；已关联但课程列表为空
    // （例如未登录）时仍要显示，否则用户无法解除关联。
    if (options.isEmpty && _courseKey.isEmpty && _courseTitle.isEmpty) {
      return const SizedBox.shrink();
    }
    return _SheetRow(
      label: '关联课程',
      value: _courseTitle.isEmpty ? '不关联' : _courseTitle,
      onTap: _pickCourse,
      onClear: _courseKey.isEmpty && _courseTitle.isEmpty
          ? null
          : () => setState(() {
              _courseKey = '';
              _courseTitle = '';
            }),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final initial = _date ?? AgendaEntry.dayOnly(now);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
      helpText: '选择日期',
    );
    if (picked == null || !mounted) return;
    setState(() => _date = AgendaEntry.dayOnly(picked));
  }

  Future<void> _pickTime({required bool isStart}) async {
    final raw = (isStart ? _startMinute : _endMinute) ?? 8 * 60;
    // 结束时刻可能带次日偏移（> 1440），选择器只接受 0..1439。
    final initialMinute = raw % (24 * 60);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: initialMinute ~/ 60,
        minute: initialMinute % 60,
      ),
      helpText: isStart ? '选择开始时间' : '选择结束时间',
    );
    if (picked == null || !mounted) return;
    final minute = picked.hour * 60 + picked.minute;
    setState(() {
      if (isStart) {
        _startMinute = minute;
        final end = _endMinute;
        if (end == null || end <= minute) {
          _endMinute = (minute + 60).clamp(0, 24 * 60);
        }
      } else {
        // 选的结束时刻不晚于开始时刻时按次日处理，例如 22:30 到 01:00
        // 存成 start = 1350、end = 1500，不再强行把开始时间往前拽。
        final start = _startMinute ?? 0;
        _endMinute = minute <= start ? minute + 24 * 60 : minute;
      }
      _error = null;
    });
  }

  Future<void> _pickTimeForTodo() async {
    final initialMinute = _startMinute ?? 20 * 60;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: initialMinute ~/ 60,
        minute: initialMinute % 60,
      ),
      helpText: '选择截止时刻',
    );
    if (picked == null || !mounted) return;
    setState(() => _startMinute = picked.hour * 60 + picked.minute);
  }

  Future<void> _pickCourse() async {
    final selected = await showAppSheet<_CourseOption>(
      context: context,
      backgroundColor: Colors.transparent,
      // 用 Material 而不是带底色的 Container：ListTile 的点击水波画在最近的
      // Material 上，隔着 DecoratedBox 会看不见（调试模式会直接断言失败）。
      builder: (context) => Material(
        color: AppColors.card(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: AppColors.divider(context),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final course in widget.courseOptions)
                      ListTile(
                        title: Text(course.title),
                        subtitle: course.location.isEmpty
                            ? null
                            : Text(course.location),
                        onTap: () =>
                            Navigator.of(context).pop(_CourseOption(course)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _courseKey = _courseIdentityOf(selected.course);
      _courseTitle = selected.course.title;
    });
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条内容？'),
        content: const Text('删除后不能恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).pop(const AgendaEditorResult.delete());
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请输入标题');
      return;
    }
    if (!_isTodo && _date == null) {
      setState(() => _error = '请选择日期');
      return;
    }
    final entry = AgendaEntry(
      id: widget.initial.id,
      kind: _kind,
      title: title,
      note: _note.text.trim(),
      location: _isTodo ? '' : _location.text.trim(),
      date: _date,
      // 全天日程与待办都不带结束时刻；待办的开始时刻就是截止时刻。
      startMinute: (!_isTodo && _allDay) ? null : _startMinute,
      endMinute: (_isTodo || _allDay) ? null : _endMinute,
      allDay: _isTodo ? false : _allDay,
      done: widget.initial.done,
      courseKey: _courseKey,
      courseTitle: _courseTitle,
      createdAt: widget.initial.createdAt,
      completedAt: widget.initial.completedAt,
      // 编辑不改这些字段，但要原样带回去：重建对象时漏掉就等于把它们清空了。
      deadline: widget.initial.deadline,
      rrule: _resolvedRule(),
      exdates: widget.initial.exdates,
      updatedAt: widget.initial.updatedAt,
      version: widget.initial.version,
      reminderOffsets: _hasTimeAnchor
          ? (_reminders.toList()..sort())
          : const <int>[],
    );
    Navigator.of(context).pop(AgendaEditorResult.save(entry));
  }

  InputDecoration _fieldDecoration(BuildContext context, String hint) {
    return InputDecoration(
      hintText: hint,
      counterText: '',
      filled: true,
      fillColor: AppColors.cardSoft(context),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      hintStyle: TextStyle(color: AppColors.textSecondary(context)),
    );
  }

  static String _formatDate(BuildContext context, DateTime date) {
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')} '
        '周${weekdays[date.weekday - 1]}';
  }
}

class _CourseOption {
  const _CourseOption(this.course);

  final CourseBlockData course;
}

/// 与 `courseKeyOf` 保持同一口径：课程号优先，否则「课名|教师」。
///
/// 这里不 import `course_adjustment.dart` 只为拿一个三行函数，会把整个调整
/// 模型拖进编辑弹层所在的分块；口径必须一致，所以用注释固定规则。
String _courseIdentityOf(CourseBlockData course) {
  final code = course.courseCode.trim();
  if (code.isNotEmpty) return 'code:$code';
  return 'name:${course.title.trim()}|${course.teacher.trim()}';
}

/// 弹层里的一行设置项。
class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.label,
    required this.value,
    this.onTap,
    this.onClear,
    this.trailing,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
            if (trailing != null)
              trailing!
            else if (onTap != null)
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textSecondary(context),
              ),
            if (onClear != null)
              IconButton(
                tooltip: '清除',
                onPressed: onClear,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppColors.textSecondary(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
