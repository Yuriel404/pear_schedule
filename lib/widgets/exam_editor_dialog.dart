import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/exam_entry.dart';

/// 新增 / 编辑一场「自建考试」。
///
/// 为什么允许时间自由填写：教务的时间写法五花八门（有的带星期、有的只有月日、
/// 有的是「~」有的是「-」），学生自己要记的补考、竞赛更没统一格式。这里不强制
/// 格式，但会提示「认不出来的时间不会触发提醒」——把后果说清楚，比拦住不让存好。
class ExamEditorDialog extends StatefulWidget {
  const ExamEditorDialog({super.key, this.initial});

  /// 传入则是编辑，null 则是新增。
  final ExamEntry? initial;

  static Future<ExamEntry?> show(BuildContext context, {ExamEntry? initial}) {
    return showDialog<ExamEntry>(
      context: context,
      builder: (_) => ExamEditorDialog(initial: initial),
    );
  }

  @override
  State<ExamEditorDialog> createState() => _ExamEditorDialogState();
}

class _ExamEditorDialogState extends State<ExamEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _time;
  late final TextEditingController _room;
  late final TextEditingController _seat;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.initial;
    _name = TextEditingController(text: e?.courseName ?? '');
    _time = TextEditingController(text: e?.examTime ?? '');
    _room = TextEditingController(text: e?.examRoom ?? '');
    _seat = TextEditingController(text: e?.seatNumber ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _time.dispose();
    _room.dispose();
    _seat.dispose();
    super.dispose();
  }

  bool get _timeLooksValid => parseExamTimeRange(_time.text) != null;

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '考试名称不能为空');
      return;
    }
    if (_time.text.trim().isEmpty) {
      setState(() => _error = '请填写考试时间');
      return;
    }
    final base = widget.initial;
    Navigator.of(context).pop(
      (base ??
              const ExamEntry(
                semester: '',
                courseCode: '',
                courseName: '',
                examTime: '',
                examRoom: '',
                seatNumber: '',
              ))
          .copyWith(
        courseName: name,
        examTime: _time.text.trim(),
        examRoom: _room.text.trim(),
        seatNumber: _seat.text.trim(),
        isCustom: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(widget.initial == null ? '新增考试' : '编辑考试'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '考试名称',
                hintText: '如：高等数学补考',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _time,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() => _error = null),
              decoration: const InputDecoration(
                labelText: '考试时间',
                hintText: '2026-01-05 08:00~10:00',
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _timeLooksValid
                  ? '可以识别，到时会提醒'
                  : '认不出这个时间格式，不会触发提醒（仍然可以保存）',
              style: TextStyle(
                fontSize: 12,
                color: _timeLooksValid
                    ? AppColors.textSecondary(context)
                    : Theme.of(context).colorScheme.error,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _room,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '地点', hintText: '可留空'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _seat,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: '座位号', hintText: '可留空'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
