import 'package:flutter/material.dart';

import 'app_sheet.dart';
import 'agenda_editor_sheet.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../models/agenda_entry.dart';
import '../models/course_block_data.dart';
import '../services/agenda_natural_language_parser.dart';
import '../viewmodels/agenda_view_model.dart';

/// 统一创建面板的返回：确认创建时带解析结果；点「手动填写」时 manual 为真。
class AgendaQuickAddOutcome {
  const AgendaQuickAddOutcome({this.result, this.manual = false});

  final AgendaQuickParseResult? result;
  final bool manual;
}

/// 打开全产品共用的创建面板。
///
/// 默认走自然语言快速输入，底部「手动填写」进入完整编辑器；课程上下文可带
/// 默认类型、默认日期与关联课名，避免日程页与课程详情出现两套创建体验。
Future<AgendaQuickAddOutcome?> showAgendaQuickAddSheet(
  BuildContext context, {
  DateTime? now,
  AgendaEntryKind initialKind = AgendaEntryKind.event,
  DateTime? defaultDate,
  String courseTitle = '',
}) {
  return showAppSheet<AgendaQuickAddOutcome>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (context) => _AgendaQuickAddSheet(
      now: now ?? DateTime.now(),
      initialKind: initialKind,
      defaultDate: defaultDate,
      courseTitle: courseTitle,
    ),
  );
}

/// 把解析结果变成可写入的草稿，并保留课程关联。
AgendaEntry buildAgendaDraftFromQuickResult(
  AgendaViewModel viewModel,
  AgendaQuickParseResult result, {
  String courseKey = '',
  String courseTitle = '',
}) {
  if (result.isTodo) {
    return viewModel
        .draftTodo(
          date: result.date,
          dueMinute: result.startMinute,
          courseKey: courseKey,
          courseTitle: courseTitle,
        )
        .copyWith(title: result.title, location: result.location);
  }
  return viewModel
      .draftEvent(
        date: result.date,
        startMinute: result.startMinute,
        courseKey: courseKey,
        courseTitle: courseTitle,
      )
      .copyWith(
        title: result.title,
        endMinute: result.endMinute,
        allDay: result.allDay,
        location: result.location,
      );
}

/// 所有“新建日程 / 待办”入口的统一实现。
///
/// 先打开快速创建面板；确认则返回解析后的草稿，点手动填写则打开完整编辑器
/// 并返回编辑结果。调用方只负责写入仓库和提示，不再各自拼一套入口。
Future<AgendaEntry?> pickAgendaCreationEntry(
  BuildContext context, {
  AgendaEntryKind initialKind = AgendaEntryKind.event,
  DateTime? defaultDate,
  String courseKey = '',
  String courseTitle = '',
  List<CourseBlockData> courseOptions = const [],
}) async {
  final outcome = await showAgendaQuickAddSheet(
    context,
    now: DateTime.now(),
    initialKind: initialKind,
    defaultDate: defaultDate,
    courseTitle: courseTitle,
  );
  if (outcome == null || !context.mounted) return null;
  final agenda = AppScope.of(context).agenda;
  final result = outcome.result;

  if (outcome.manual) {
    final draft = result != null
        ? buildAgendaDraftFromQuickResult(
            agenda,
            result,
            courseKey: courseKey,
            courseTitle: courseTitle,
          )
        : initialKind == AgendaEntryKind.todo
        ? agenda.draftTodo(
            date: defaultDate,
            courseKey: courseKey,
            courseTitle: courseTitle,
          )
        : agenda.draftEvent(
            date: defaultDate,
            courseKey: courseKey,
            courseTitle: courseTitle,
          );
    final editor = await showAgendaEditor(
      context,
      initial: draft,
      courseOptions: courseOptions,
    );
    return editor?.entry;
  }

  if (result == null) return null;
  return buildAgendaDraftFromQuickResult(
    agenda,
    result,
    courseKey: courseKey,
    courseTitle: courseTitle,
  );
}

class _AgendaQuickAddSheet extends StatefulWidget {
  const _AgendaQuickAddSheet({
    required this.now,
    required this.initialKind,
    required this.defaultDate,
    required this.courseTitle,
  });

  final DateTime now;
  final AgendaEntryKind initialKind;
  final DateTime? defaultDate;
  final String courseTitle;

  @override
  State<_AgendaQuickAddSheet> createState() => _AgendaQuickAddSheetState();
}

class _AgendaQuickAddSheetState extends State<_AgendaQuickAddSheet> {
  static const _parser = AgendaNaturalLanguageParser();
  static const _examples = [
    '明天下午3点 开会 @图书馆302',
    '周五 14:30-16:00 组会',
    '待办 下周一 交实验报告',
  ];
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  final TextEditingController _input = TextEditingController();
  AgendaQuickParseResult? _result;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _update(String value) {
    setState(() {
      var parsed = _parser.parse(
        value,
        now: widget.now,
        defaultKind: widget.initialKind,
      );
      final defaultDate = widget.defaultDate;
      if (parsed != null && !parsed.matchedDate && defaultDate != null) {
        parsed = parsed.withDate(AgendaEntry.dayOnly(defaultDate));
      }
      _result = parsed;
    });
  }

  void _useExample(String example) {
    _input.value = TextEditingValue(
      text: example,
      selection: TextSelection.collapsed(offset: example.length),
    );
    _update(example);
  }

  void _submit() {
    final result = _result;
    if (result == null) return;
    Navigator.of(context).pop(AgendaQuickAddOutcome(result: result));
  }

  void _openManual() {
    Navigator.of(
      context,
    ).pop(AgendaQuickAddOutcome(result: _result, manual: true));
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.navSelected(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          color: AppColors.card(context),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.large),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppColors.divider(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '快速创建',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded, color: secondary),
                      ),
                    ],
                  ),
                  Text(
                    '像发消息一样写下安排，日期、时间、地点会自动识别。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: secondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey('agenda-quick-add-input'),
                    controller: _input,
                    autofocus: true,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.done,
                    onChanged: _update,
                    onSubmitted: (_) => _submit(),
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: AppColors.textPrimary(context),
                    ),
                    decoration: InputDecoration(
                      hintText: '明天下午3点 开会 @图书馆302',
                      hintStyle: TextStyle(
                        color: secondary.withValues(alpha: 0.65),
                      ),
                      prefixIcon: Icon(
                        Icons.auto_awesome_outlined,
                        size: 20,
                        color: accent,
                      ),
                      filled: true,
                      fillColor: AppColors.cardSoft(context),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(
                          color: accent.withValues(alpha: 0.65),
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '可写「今天 / 明天 / 周几 / 12月20日」和「上午 / 下午 / 时间段」；'
                    '默认按${widget.initialKind == AgendaEntryKind.todo ? '待办' : '日程'}创建，'
                    '在开头写「待办」或「日程」可切换类型，地点放在 @ 后面。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: secondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final example in _examples)
                        ActionChip(
                          label: Text(
                            example,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () => _useExample(example),
                          visualDensity: VisualDensity.compact,
                          backgroundColor: AppColors.cardSoft(context),
                          side: BorderSide.none,
                          labelStyle: TextStyle(fontSize: 12, color: secondary),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: _result == null
                        ? _QuickAddHint(
                            key: const ValueKey('agenda-quick-preview-empty'),
                            hasInput: _input.text.trim().isNotEmpty,
                          )
                        : _QuickAddPreview(
                            key: const ValueKey('agenda-quick-preview'),
                            result: _result!,
                            now: widget.now,
                            weekdays: _weekdays,
                            courseTitle: widget.courseTitle,
                          ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const ValueKey('agenda-quick-add-submit'),
                    onPressed: _result == null ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accentButtonSurface(context),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.divider(context),
                      disabledForegroundColor: secondary,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(_result?.isTodo == true ? '创建待办' : '创建日程'),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: const ValueKey('agenda-quick-add-manual'),
                      onPressed: _openManual,
                      style: TextButton.styleFrom(
                        foregroundColor: secondary,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('手动填写'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickAddHint extends StatelessWidget {
  const _QuickAddHint({super.key, required this.hasInput});

  final bool hasInput;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            hasInput ? Icons.info_outline_rounded : Icons.edit_calendar_rounded,
            size: 18,
            color: AppColors.textSecondary(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hasInput
                  ? '还没有识别到具体事项，接着写一个标题，例如「明天下午3点 开会」。'
                  : '输入后这里会即时显示解析出的日期、时间和类型。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAddPreview extends StatelessWidget {
  const _QuickAddPreview({
    super.key,
    required this.result,
    required this.now,
    required this.weekdays,
    this.courseTitle = '',
  });

  final AgendaQuickParseResult result;
  final DateTime now;
  final List<String> weekdays;
  final String courseTitle;

  String _dayLabel() {
    final date = result.date;
    final today = AgendaEntry.dayOnly(now);
    final prefix = AgendaEntry.isSameDay(date, today)
        ? '今天 · '
        : AgendaEntry.isSameDay(date, today.add(const Duration(days: 1)))
        ? '明天 · '
        : '';
    final year = date.year == today.year ? '' : '${date.year} 年 ';
    return '$prefix$year${date.month} 月 ${date.day} 日 周'
        '${weekdays[date.weekday - 1]}';
  }

  String _timeLabel() {
    if (result.isTodo) {
      final due = result.startMinute;
      return due == null ? '当天' : '${AgendaEntry.formatMinute(due)} 截止';
    }
    if (result.allDay || result.startMinute == null) return '全天';
    return '${AgendaEntry.formatMinute(result.startMinute!)}-'
        '${AgendaEntry.formatMinute(result.endMinute ?? result.startMinute! + 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.navSelected(context);
    final secondary = AppColors.textSecondary(context);
    final detail = [
      _dayLabel(),
      _timeLabel(),
      if (result.location.isNotEmpty) '@${result.location}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.card(context),
              shape: BoxShape.circle,
            ),
            child: Icon(
              result.isTodo
                  ? Icons.check_circle_outline_rounded
                  : Icons.event_rounded,
              size: 20,
              color: accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: secondary,
                  ),
                ),
                if (courseTitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '关联课程 · $courseTitle',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              result.isTodo ? '待办' : '日程',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
