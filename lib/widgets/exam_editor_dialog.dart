import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../models/exam_entry.dart';
import 'app_confirm_dialog.dart';
import 'app_field.dart';
import 'bottom_safe_area.dart';

/// 新增 / 编辑一场「自建考试」。
///
/// ## 形态：整页而不是底部弹层
/// 这是六个字段的长表单（名称、日期、起止时间、地点、座位）。放进底部弹层会
/// 撞上键盘处理的死结：弹层要保持「贴着内容」的高度，键盘一起来就得整层上推、
/// 同时压缩高度，而弹层的动画与系统 IME 的动画是两套独立时序，落位对不齐，
/// 表现出来就是键盘进出时整块「跳」一下。
///
/// 改成独立页面后键盘只把 [Scaffold] 的 body 压短，页面容器本身不产生任何位移；
/// 正在输入的字段被盖住时，Flutter 会自己把它滚进视野。这与 Google 日历「新建
/// 日程」、Apple 提醒事项这类多字段表单的做法一致。
///
/// 类名与文件名保留 `Dialog`：调用方（`exams_page.dart`）只依赖 `show()` 的
/// 签名，改名要牵动 import 与既有引用，收益不抵风险。
///
/// ## 样式基准
/// 与 `custom_courses_page.dart` 的「添加课程」页逐项对齐：页面边距 16/12/16、
/// 表单装在 `AppColors.card` 白底卡片里（圆角 24、`shadow(0,10)/blur 18`、
/// 内边距 18），输入框 `cardSoft` 填充 + 圆角 18 无描边。
///
/// **卡片不是为了好看**：默认紫下页面底色是 `#F8F4FF`，而 `cardSoft` 是
/// `#F7F4FF`，两者只差 1 个色阶。输入框若直接摊在页面底色上，填充与描边一起
/// 消失，整页看起来只有「裸文本」——必须先有白色卡片当对比底。
///
/// ## 为什么日期与时间都改用选择器
/// 之前时间是自由文本框，格式全靠用户猜（`2026-01-05 08:00~10:00` 少一个空格
/// 就解析失败、不触发提醒）。现在日期走 [showDatePicker]、起止时间走
/// [showTimePicker]——与项目里其他日期选择（空教室查询）同一套控件与主题，
/// 存出来的文本必然能被 [parseExamTimeRange] 识别，提醒不会再因为格式悄悄失效。
///
/// ## 只记得日期也能记
/// 开始与结束时间允许**都不填**，此时只记日期（当天算「有考试」，但没有
/// 分钟级提醒）。填了一个就必须填另一个：半截时间既算不出时长，也判断不了
/// 「是否已经考完」，存下来只会让人误以为设置成功。
class ExamEditorDialog extends StatefulWidget {
  const ExamEditorDialog({super.key, this.initial});

  /// 传入则是编辑，null 则是新增。
  final ExamEntry? initial;

  static Future<ExamEntry?> show(BuildContext context, {ExamEntry? initial}) {
    return Navigator.of(context).push<ExamEntry>(
      MaterialPageRoute<ExamEntry>(
        builder: (_) => ExamEditorDialog(initial: initial),
        settings: const RouteSettings(name: '/exams/editor'),
      ),
    );
  }

  @override
  State<ExamEditorDialog> createState() => _ExamEditorDialogState();
}

class _ExamEditorDialogState extends State<ExamEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _room;
  late final TextEditingController _seat;

  /// 备注：只在本地，教务没有对应字段。自建考试也能写。
  late final TextEditingController _note;

  late DateTime _date;
  TimeOfDay? _start;
  TimeOfDay? _end;

  /// 旧存档里的时间文本解析不出来时保留原文，保存前提示会被替换。
  String? _legacyRaw;

  /// 校验错误按字段就近显示：保存按钮在顶栏，错误写在表单末尾会被键盘或
  /// 滚动位置挡住，用户只会觉得「点了没反应」。
  String? _nameError;
  String? _timeError;

  /// 进入时的内容指纹：与当前指纹不一致即视为「改过没保存」。
  /// 与「添加课程」页同一套做法，返回键 / 手势返回都会被拦下问一句。
  late String _initialSignature;

  String get _signature => <String>[
    _name.text.trim(),
    '${_date.year}-${_two(_date.month)}-${_two(_date.day)}',
    _startText,
    _endText,
    _room.text.trim(),
    _seat.text.trim(),
    _note.text.trim(),
  ].join('\u0001');

  bool get _dirty => _signature != _initialSignature;

  @override
  void initState() {
    super.initState();
    final e = widget.initial;
    _name = TextEditingController(text: e?.courseName ?? '');
    // 教务考试已有手动修改时，编辑页要回填用户当前看到的值（display*），
    // 否则一打开就被原始值覆盖，保存后修改会悄悄丢失。
    _room = TextEditingController(text: e?.displayExamRoom ?? '');
    _seat = TextEditingController(text: e?.displaySeatNumber ?? '');
    _note = TextEditingController(text: e?.note ?? '');

    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    final range = e?.timeRange;
    if (range != null) {
      _date = DateTime(range.start.year, range.start.month, range.start.day);
      _start = TimeOfDay.fromDateTime(range.start);
      // 只写了日期时解析出的结束是当天 23:59:59：它不是用户填的「结束时间」，
      // 不能回填进时间选择器，否则下次保存会凭空多出一个 23:59。
      final end = range.end;
      final dateOnly = end.hour == 23 && end.minute == 59 && end.second == 59;
      if (!dateOnly) _end = TimeOfDay.fromDateTime(end);
    } else {
      final raw = (e?.displayExamTime ?? '').trim();
      if (raw.isNotEmpty) _legacyRaw = raw;
    }
    // 初值确定后再算指纹，作为「尚未修改」的基准。
    _initialSignature = _signature;
  }

  /// × / 返回键 / 手势返回都走这里：改过没保存时先问一句。
  ///
  /// 页面形态下车厢式的「下滑关闭」不存在了，用户很容易一个返回手势就把
  /// 刚敲的考场座位弄丢，所以必须拦一次。
  Future<void> _handleExit() async {
    final navigator = Navigator.of(context);
    if (!_dirty) {
      navigator.pop();
      return;
    }
    final discard = await showAppConfirmDialog(
      context,
      title: '放弃未保存的修改？',
      message: '这场考试刚刚的改动还没有保存，直接退出会全部丢失。',
      confirmLabel: '放弃修改',
      cancelLabel: '继续编辑',
    );
    if (!discard || !mounted) return;
    navigator.pop();
  }

  @override
  void dispose() {
    _name.dispose();
    _room.dispose();
    _seat.dispose();
    _note.dispose();
    super.dispose();
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _weekdayLabel(int weekday) =>
      const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][weekday - 1];

  String get _dateText =>
      '${_date.year}年${_date.month}月${_date.day}日 '
      '${_weekdayLabel(_date.weekday)}';

  String get _startText => _start == null ? '' : _clockText(_start!);

  String get _endText => _end == null ? '' : _clockText(_end!);

  static String _clockText(TimeOfDay time) =>
      '${_two(time.hour)}:${_two(time.minute)}';

  /// 落盘的考试时间文本，格式与 [parseExamTimeRange] 完全对应。
  String get _examTimeText {
    final date = '${_date.year}-${_two(_date.month)}-${_two(_date.day)}';
    if (_start == null || _end == null) return date;
    return '$date ${_clockText(_start!)}~${_clockText(_end!)}';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      // 补考、竞赛这类自建考试可能在任何时间；范围只限制到能算提醒的区间。
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 6, 12, 31),
      helpText: '选择考试日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null) return;
    setState(() {
      _date = picked;
      _timeError = null;
    });
  }

  Future<void> _pickTime({required bool start}) async {
    // 开始时间默认 09:00；结束时间默认跟着开始时间 +2 小时。两者不能共用
    // 一个默认值，否则第一次点「开始时间」会凭空得到 11:00。
    final initial =
        (start ? _start : _end) ??
        (start ? const TimeOfDay(hour: 9, minute: 0) : _defaultEndTime());
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: start ? '选择开始时间' : '选择结束时间',
      cancelText: '取消',
      confirmText: '确定',
      // 项目里所有时间都是 24 小时制；跟随系统 12 小时制会出现 2:00 PM 与
      // 课表里的 14:00 对不上。
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
        // 结束时间还没填时给一个合理的默认值，省掉一次多余的点选。
        _end ??= _shift(picked, 120);
      } else {
        _end = picked;
        _start ??= _shift(picked, -120);
      }
      // 选完立刻校验，不等到按保存才报错：Material 的时间选择器不支持 min/max，
      // 拦不住用户挑一个早于开始时间的值，只能落值即判、当场标红。
      _timeError = _timeCheck();
    });
  }

  /// 时间区当前的校验结果；无问题时返回 null。
  String? _timeCheck() {
    if ((_start == null) != (_end == null)) {
      return '开始与结束时间要一起填，或都不填';
    }
    if (_start != null && _end != null) {
      final start = _start!.hour * 60 + _start!.minute;
      final end = _end!.hour * 60 + _end!.minute;
      if (end <= start) return '结束时间要晚于开始时间';
    }
    return null;
  }

  TimeOfDay _defaultEndTime() =>
      _shift(_start ?? const TimeOfDay(hour: 9, minute: 0), 120);

  static TimeOfDay _shift(TimeOfDay time, int minutes) {
    final total =
        (time.hour * 60 + time.minute + minutes + 24 * 60) % (24 * 60);
    return TimeOfDay(hour: total ~/ 60, minute: total % 60);
  }

  void _clearTimes() {
    setState(() {
      _start = null;
      _end = null;
      _timeError = null;
    });
  }

  void _submit() {
    final name = _name.text.trim();
    final String? nameError = name.isEmpty ? '考试名称不能为空' : null;
    final String? timeError = _timeCheck();
    if (nameError != null || timeError != null) {
      setState(() {
        _nameError = nameError;
        _timeError = timeError;
      });
      return;
    }
    final base = widget.initial;
    final note = _note.text.trim();
    if (base == null) {
      Navigator.of(context).pop(
        const ExamEntry(
          semester: '',
          courseCode: '',
          courseName: '',
          examTime: '',
          examRoom: '',
          seatNumber: '',
        ).copyWith(
          courseName: name,
          examTime: _examTimeText,
          examRoom: _room.text.trim(),
          seatNumber: _seat.text.trim(),
          note: note,
          isCustom: true,
        ),
      );
      return;
    }

    if (base.isCustom) {
      Navigator.of(context).pop(
        base.copyWith(
          courseName: name,
          examTime: _examTimeText,
          examRoom: _room.text.trim(),
          seatNumber: _seat.text.trim(),
          note: note,
        ),
      );
      return;
    }

    // 教务考试：原值一律不动，改动写进覆盖值。
    //
    // 课程名不跟随编辑：它是覆盖记录的稳定键的一部分，改了名字下次同步就
    // 认不出这条记录，用户改过的时间地点会全部失效。
    final time = _examTimeText;
    final room = _room.text.trim();
    final seat = _seat.text.trim();
    var result = base.copyWith(clearOverrides: true, note: note);
    if (time != base.examTime) {
      result = result.copyWith(overrideExamTime: time);
    }
    if (room != base.examRoom) {
      result = result.copyWith(overrideExamRoom: room);
    }
    if (seat != base.seatNumber) {
      result = result.copyWith(overrideSeatNumber: seat);
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleExit();
      },
      child: Scaffold(
        // 键盘弹起时只压缩 body：页面容器（顶栏、背景）不参与位移，
        // 这是把「跳」彻底消掉的唯一方式。
        appBar: AppBar(
          title: Text(widget.initial == null ? '新增考试' : '编辑考试'),
          backgroundColor: Colors.transparent,
          actions: [
            TextButton(onPressed: _submit, child: const Text('保存')),
            const SizedBox(width: 8),
          ],
        ),
        body: ListView(
          // 边距与「添加课程」页一致；底部再垫系统导航栏，手势条会压住最后一行。
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            20 + bottomSafePadding(context),
          ),
          children: [
            _EditorCard(
              child: Column(
                children: [
                  _field(
                    context,
                    controller: _name,
                    label: '考试名称',
                    hint: '如：高等数学补考',
                    autofocus: widget.initial == null,
                    // 教务考试的课程名是覆盖记录的稳定键：改了名字，下次同步
                    // 就认不出这条记录，用户改过的时间地点会全部失效。
                    readOnly:
                        widget.initial != null && !widget.initial!.isCustom,
                    helperText:
                        widget.initial != null && !widget.initial!.isCustom
                        ? '教务课程名不可修改'
                        : null,
                    errorText: _nameError,
                    onChanged: (_) {
                      if (_nameError != null) setState(() => _nameError = null);
                    },
                  ),
                  const SizedBox(height: 14),
                  _PickerTile(
                    key: const ValueKey('exam_editor_date'),
                    label: '考试日期',
                    value: _dateText,
                    icon: Icons.calendar_today_rounded,
                    onTap: _pickDate,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _PickerTile(
                          key: const ValueKey('exam_editor_start'),
                          label: '开始时间',
                          value: _startText,
                          hint: '未设置',
                          icon: Icons.schedule_rounded,
                          invalid: _timeError != null,
                          onTap: () => _pickTime(start: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _PickerTile(
                          key: const ValueKey('exam_editor_end'),
                          label: '结束时间',
                          value: _endText,
                          hint: '未设置',
                          icon: Icons.schedule_rounded,
                          invalid: _timeError != null,
                          onTap: () => _pickTime(start: false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _timeError ??
                                (_start == null
                                    ? '不填时间则只记日期，不会提前推送提醒'
                                    : '开考前会按设定时间提醒'),
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              color: _timeError != null
                                  ? Theme.of(context).colorScheme.error
                                  : AppColors.textSecondary(context),
                            ),
                          ),
                        ),
                        if (_start != null || _end != null)
                          TextButton(
                            onPressed: _clearTimes,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              minimumSize: const Size(0, 32),
                            ),
                            child: const Text('清除时间'),
                          ),
                      ],
                    ),
                  ),
                  if (_legacyRaw != null) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '原时间「$_legacyRaw」无法识别，保存后按上面的日期时间改写',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            _EditorCard(
              child: Column(
                children: [
                  _field(context, controller: _room, label: '地点', hint: '可留空'),
                  const SizedBox(height: 12),
                  _field(context, controller: _seat, label: '座位号', hint: '可留空'),
                  const SizedBox(height: 12),
                  _field(
                    context,
                    controller: _note,
                    label: '备注',
                    hint: '如：带计算器、考场改到二楼',
                    last: true,
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    BuildContext context, {
    required TextEditingController controller,
    required String label,
    String? hint,
    String? helperText,
    String? errorText,
    bool autofocus = false,
    bool readOnly = false,
    bool last = false,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      readOnly: readOnly,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: AppFieldMetrics.textStyle(context),
      decoration: appFieldDecoration(
        context,
        labelText: label,
        hintText: hint,
        helperText: helperText,
      ).copyWith(errorText: errorText),
    );
  }
}

/// 表单卡片：白底 + 圆角 24 + 一层浅阴影，与 `custom_courses_page.dart` 的
/// `_EditorCard`、设置页的 `_SectionCard` 是同一套参数。
///
/// 这层卡片同时承担视觉与可读性两件事：默认紫下页面底色 `#F8F4FF` 与输入框
/// 填充 `cardSoft` `#F7F4FF` 几乎同色，没有白色卡片隔着，输入框会「消失」。
class _EditorCard extends StatelessWidget {
  const _EditorCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// 一个看起来像输入框、点开是系统选择器的行。
///
/// 用 [InputDecorator] 而不是自绘边框：浮动标签、错误态、禁用态都由主题统一，
/// 与同页的 TextField 视觉一致，不会出现「选择器行比输入框矮一截」的错位。
/// 参数（`cardSoft` 填充、圆角 18、不额外指定 contentPadding）与
/// `custom_courses_page.dart` 的 `_DropdownField` 一致。
class _PickerTile extends StatelessWidget {
  const _PickerTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.hint = '',
    this.invalid = false,
  });

  final String label;
  final String value;
  final String hint;
  final IconData icon;
  final VoidCallback onTap;

  /// 校验没过时描一圈错误色：红字提示在下方，光靠文字分不清是哪一格错了。
  final bool invalid;

  @override
  Widget build(BuildContext context) {
    final empty = value.isEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.field),
      child: InputDecorator(
        decoration: appFieldDecoration(
          context,
          labelText: label,
          suffixIcon: Icon(
            icon,
            size: 18,
            color: AppColors.textSecondary(context),
          ),
          errorText: invalid ? '' : null,
        ),
        child: Text(
          empty ? hint : value,
          // 与 TextField 的输入文字同号，两行并排时基线才对得上。
          style: AppFieldMetrics.textStyle(context).copyWith(
            color: empty
                ? AppColors.textSecondary(context)
                : AppColors.textPrimary(context),
          ),
        ),
      ),
    );
  }
}
