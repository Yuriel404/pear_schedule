import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../models/score_entry.dart';

/// 编辑模拟成绩的结果；[clear] 表示撤销该门课的模拟，回到教务原值。
enum ScoreEditAction { apply, clear }

class ScoreEditResult {
  const ScoreEditResult(this.action, {this.value = ''});

  final ScoreEditAction action;
  final String value;
}

/// 成绩录入模式。
///
/// 百分制课程只能填 0–100 的数字，等级制课程只能从固定等级里选——以前这里
/// 是一个自由文本框，填「999」或「随便什么」都能通过，模拟出来的均分/GPA
/// 自然是假的。
enum ScoreEditMode { percent, grade }

/// 这门课默认用哪种录入方式。
///
/// 只看原分数本身：能解析成数字就是百分制，是「优/良/中」之类就是等级制；
/// 还没出分时默认百分制（绝大多数课程如此）。**不要用考核方式（考试/考查）去猜**：
/// 考查课给分数、考试课记等级的情况都存在，猜错反而把用户锁在错误的输入方式里。
///
/// 这只是默认值，弹窗里的分段按钮随时可以切。
ScoreEditMode resolveScoreEditMode({required String score}) {
  final text = score.trim();
  if (text.isEmpty || text == '--' || text == '—' || text == '/') {
    return ScoreEditMode.percent;
  }
  if (double.tryParse(text.replaceAll(',', '.')) != null) {
    return ScoreEditMode.percent;
  }
  return ScoreEditMode.grade;
}

/// 百分制分数是否合法（0–100，最多两位小数）。
bool isValidPercentScore(String raw) {
  final value = double.tryParse(raw.trim().replaceAll(',', '.'));
  if (value == null) return false;
  return value >= 0 && value <= 100;
}

/// 模拟成绩输入弹窗。
///
/// 是否落盘由调用方决定——默认只改本次运行，用户另点「保存模拟」才写入本地存档。
Future<ScoreEditResult?> showScoreEditDialog({
  required BuildContext context,
  required String courseTitle,
  required String initialScore,
  required bool hasSimulation,
  required bool isPending,
}) {
  return showDialog<ScoreEditResult>(
    context: context,
    builder: (dialogContext) => _ScoreEditDialog(
      courseTitle: courseTitle,
      initialScore: initialScore,
      hasSimulation: hasSimulation,
      isPending: isPending,
    ),
  );
}

class _ScoreEditDialog extends StatefulWidget {
  const _ScoreEditDialog({
    required this.courseTitle,
    required this.initialScore,
    required this.hasSimulation,
    required this.isPending,
  });

  final String courseTitle;
  final String initialScore;
  final bool hasSimulation;
  final bool isPending;

  @override
  State<_ScoreEditDialog> createState() => _ScoreEditDialogState();
}

class _ScoreEditDialogState extends State<_ScoreEditDialog> {
  late ScoreEditMode _mode = resolveScoreEditMode(score: widget.initialScore);
  late final TextEditingController _controller = TextEditingController(
    text: _mode == ScoreEditMode.percent ? widget.initialScore.trim() : '',
  );
  late String? _grade = scoreGradeOptions.contains(widget.initialScore.trim())
      ? widget.initialScore.trim()
      : null;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _percentValid => isValidPercentScore(_controller.text);

  /// 只有当前模式下的输入合法，才允许提交。
  bool get _canSubmit =>
      _mode == ScoreEditMode.percent ? _percentValid : _grade != null;

  String get _value =>
      _mode == ScoreEditMode.percent ? _controller.text.trim() : (_grade ?? '');

  void _submit() {
    if (!_canSubmit) return;
    Navigator.of(
      context,
    ).pop(ScoreEditResult(ScoreEditAction.apply, value: _value));
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);

    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text(
        '模拟成绩',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.courseTitle,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.isPending
                  ? '当前为模拟成绩（未保存，重启后失效）'
                  : widget.hasSimulation
                  ? '当前为已保存的模拟成绩'
                  : '输入假设分数，看看对均分 / GPA 的影响',
              style: TextStyle(fontSize: 11, color: textSecondary),
            ),
            const SizedBox(height: 14),
            // 默认值来自原成绩的类型，但任何人都可能遇到"想按另一种方式估分"
            // 的情况（比如考查课想试试折算成 85 分），所以给一个显式切换。
            SegmentedButton<ScoreEditMode>(
              segments: const [
                ButtonSegment(value: ScoreEditMode.percent, label: Text('百分制')),
                ButtonSegment(value: ScoreEditMode.grade, label: Text('等级制')),
              ],
              selected: {_mode},
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12.5)),
              ),
              onSelectionChanged: (selection) {
                setState(() {
                  _mode = selection.first;
                  if (_mode == ScoreEditMode.grade) {
                    // 切到等级制时把数字文本清掉，避免"看不见但还留着"的旧值。
                    _controller.clear();
                  }
                });
              },
            ),
            const SizedBox(height: 14),
            if (_mode == ScoreEditMode.percent)
              TextField(
                controller: _controller,
                key: const Key('score_edit_percent'),
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  LengthLimitingTextInputFormatter(5),
                ],
                decoration: InputDecoration(
                  hintText: '0 – 100，如 95 或 88.5',
                  errorText: _controller.text.trim().isEmpty || _percentValid
                      ? null
                      : '分数应在 0–100 之间',
                  filled: true,
                  fillColor: AppColors.cardSoft(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              )
            else
              DropdownButtonFormField<String>(
                initialValue: _grade,
                key: const Key('score_edit_grade'),
                isExpanded: true,
                decoration: InputDecoration(
                  hintText: '选择等级',
                  filled: true,
                  fillColor: AppColors.cardSoft(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                items: [
                  for (final grade in scoreGradeOptions)
                    DropdownMenuItem(value: grade, child: Text(grade)),
                ],
                onChanged: (value) => setState(() => _grade = value),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.hasSimulation)
          TextButton(
            onPressed: () => Navigator.of(
              context,
            ).pop(const ScoreEditResult(ScoreEditAction.clear)),
            child: const Text('撤销模拟'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('应用'),
        ),
      ],
    );
  }
}
