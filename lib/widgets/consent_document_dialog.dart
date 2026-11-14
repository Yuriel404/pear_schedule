import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 阅读并确认长文本的返回值。
class ConsentDocumentResult {
  const ConsentDocumentResult({
    required this.accepted,
    this.dontRemind = false,
  });

  final bool accepted;
  final bool dontRemind;
}

/// 展示一份必须阅读到底才能确认的长文本。
///
/// 适合免责声明、管理办法、隐私政策这类不能只靠一个 AlertDialog 承载的
/// 内容。正文按空行和小标题分段，底部固定显示阅读状态与操作按钮。
Future<ConsentDocumentResult?> showConsentDocumentDialog(
  BuildContext context, {
  required String title,
  required String content,
  String? subtitle,
  String acceptLabel = '同意并继续',
  String declineLabel = '不同意并退出',
  bool allowDontRemind = false,
  String dontRemindTitle = '不再提醒',
  String? dontRemindDescription,
}) {
  return showDialog<ConsentDocumentResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ConsentDocumentDialog(
      title: title,
      subtitle: subtitle,
      content: content,
      acceptLabel: acceptLabel,
      declineLabel: declineLabel,
      allowDontRemind: allowDontRemind,
      dontRemindTitle: dontRemindTitle,
      dontRemindDescription: dontRemindDescription,
    ),
  );
}

class ConsentDocumentDialog extends StatefulWidget {
  const ConsentDocumentDialog({
    super.key,
    required this.title,
    required this.content,
    this.subtitle,
    this.acceptLabel = '同意并继续',
    this.declineLabel = '不同意并退出',
    this.allowDontRemind = false,
    this.dontRemindTitle = '不再提醒',
    this.dontRemindDescription,
  });

  final String title;
  final String? subtitle;
  final String content;
  final String acceptLabel;
  final String declineLabel;
  final bool allowDontRemind;
  final String dontRemindTitle;
  final String? dontRemindDescription;

  @override
  State<ConsentDocumentDialog> createState() => _ConsentDocumentDialogState();
}

class _ConsentDocumentDialogState extends State<ConsentDocumentDialog> {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _progress = ValueNotifier<double>(0);
  final ValueNotifier<bool> _readToEnd = ValueNotifier<bool>(false);
  bool _dontRemind = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateReadingProgress);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _updateReadingProgress(),
    );
  }

  void _updateReadingProgress() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final maxExtent = position.maxScrollExtent;
    final progress = maxExtent <= 0
        ? 1.0
        : (position.pixels / maxExtent).clamp(0.0, 1.0).toDouble();
    _progress.value = progress;

    // 已经读到底后不再因为向上回看而重新禁用：用户完成了阅读，权限应保留。
    if (!_readToEnd.value &&
        (maxExtent <= 0 || position.pixels >= maxExtent - 12)) {
      _readToEnd.value = true;
      _progress.value = 1;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _progress.dispose();
    _readToEnd.dispose();
    super.dispose();
  }

  void _finish(bool accepted) {
    Navigator.of(context).pop(
      ConsentDocumentResult(
        accepted: accepted,
        dontRemind: accepted && _dontRemind,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _parseConsentBlocks(widget.content);
    return PopScope(
      canPop: false,
      child: Dialog.fullscreen(
        backgroundColor: AppColors.scheduleGridBackground(context),
        child: SafeArea(
          child: Column(
            children: [
              _Header(title: widget.title, subtitle: widget.subtitle),
              Expanded(
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (_) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => _updateReadingProgress(),
                    );
                    return false;
                  },
                  child: Scrollbar(
                    controller: _scroll,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                        decoration: BoxDecoration(
                          color: AppColors.card(context),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.divider(context)),
                        ),
                        child: SelectionArea(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (
                                var index = 0;
                                index < blocks.length;
                                index++
                              )
                                _ConsentBlockView(
                                  block: blocks[index],
                                  isLast: index == blocks.length - 1,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _Footer(
                progress: _progress,
                readToEnd: _readToEnd,
                allowDontRemind: widget.allowDontRemind,
                dontRemind: _dontRemind,
                dontRemindTitle: widget.dontRemindTitle,
                dontRemindDescription: widget.dontRemindDescription,
                acceptLabel: widget.acceptLabel,
                declineLabel: widget.declineLabel,
                onDontRemindChanged: (value) {
                  setState(() => _dontRemind = value);
                },
                onDecline: () => _finish(false),
                onAccept: () => _finish(true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primaryTint,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.policy_outlined,
              size: 22,
              color: AppColors.primaryDeep,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.35,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                if (subtitle?.trim().isNotEmpty ?? false) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!.trim(),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: AppColors.textSecondary(context),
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
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.progress,
    required this.readToEnd,
    required this.allowDontRemind,
    required this.dontRemind,
    required this.dontRemindTitle,
    required this.dontRemindDescription,
    required this.acceptLabel,
    required this.declineLabel,
    required this.onDontRemindChanged,
    required this.onDecline,
    required this.onAccept,
  });

  final ValueListenable<double> progress;
  final ValueListenable<bool> readToEnd;
  final bool allowDontRemind;
  final bool dontRemind;
  final String dontRemindTitle;
  final String? dontRemindDescription;
  final String acceptLabel;
  final String declineLabel;
  final ValueChanged<bool> onDontRemindChanged;
  final VoidCallback onDecline;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        border: Border(top: BorderSide(color: AppColors.divider(context))),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 16,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (context, value, _) {
                  return Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: value,
                          minHeight: 3,
                          backgroundColor: AppColors.cardSoft(context),
                          color: AppColors.primaryDeep,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<bool>(
                        valueListenable: readToEnd,
                        builder: (context, ready, _) {
                          return AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: Row(
                              key: ValueKey(ready),
                              children: [
                                Icon(
                                  ready
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.swipe_up_rounded,
                                  size: 16,
                                  color: ready
                                      ? AppColors.primaryDeep
                                      : AppColors.textSecondary(context),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    ready ? '已阅读完整内容' : '请向下滑动并阅读完整内容',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: ready
                                          ? AppColors.primaryDeep
                                          : AppColors.textSecondary(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
              if (allowDontRemind) ...[
                const SizedBox(height: 6),
                Material(
                  color: Colors.transparent,
                  child: CheckboxListTile(
                    value: dontRemind,
                    onChanged: (value) => onDontRemindChanged(value ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    title: Text(
                      dontRemindTitle,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: dontRemindDescription?.trim().isNotEmpty ?? false
                        ? Text(
                            dontRemindDescription!.trim(),
                            style: TextStyle(
                              fontSize: 10.5,
                              height: 1.4,
                              color: AppColors.textSecondary(context),
                            ),
                          )
                        : null,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              ValueListenableBuilder<bool>(
                valueListenable: readToEnd,
                builder: (context, ready, _) {
                  return Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: OutlinedButton(
                          onPressed: onDecline,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textSecondary(context),
                            side: BorderSide(color: AppColors.divider(context)),
                            minimumSize: const Size(0, 48),
                          ),
                          child: Text(
                            declineLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 5,
                        child: FilledButton(
                          onPressed: ready ? onAccept : null,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          child: Text(
                            acceptLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _ConsentBlockKind { meta, heading, paragraph }

class _ConsentBlock {
  const _ConsentBlock(this.kind, this.text);

  final _ConsentBlockKind kind;
  final String text;
}

List<_ConsentBlock> _parseConsentBlocks(String source) {
  final normalized = source.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return const [];
  return [
    for (final block in normalized.split(RegExp(r'\n\s*\n')))
      if (block.trim().isNotEmpty)
        _ConsentBlock(_kindOf(block.trim()), block.trim()),
  ];
}

_ConsentBlockKind _kindOf(String block) {
  if (block.startsWith('版本：') || block.startsWith('生效日期：')) {
    return _ConsentBlockKind.meta;
  }
  if (RegExp(r'^[一二三四五六七八九十]+、').hasMatch(block) ||
      RegExp(r'^第[一二三四五六七八九十百]+条').hasMatch(block)) {
    return _ConsentBlockKind.heading;
  }
  return _ConsentBlockKind.paragraph;
}

class _ConsentBlockView extends StatelessWidget {
  const _ConsentBlockView({required this.block, required this.isLast});

  final _ConsentBlock block;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    if (block.kind == _ConsentBlockKind.meta) {
      return Container(
        margin: EdgeInsets.only(bottom: isLast ? 0 : 14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          block.text,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.55,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary(context),
          ),
        ),
      );
    }
    if (block.kind == _ConsentBlockKind.heading) {
      return Padding(
        padding: EdgeInsets.only(top: isLast ? 0 : 18, bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 3,
              height: 18,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                color: AppColors.primaryDeep,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                block.text,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Text(
        block.text,
        style: TextStyle(
          fontSize: 13,
          height: 1.75,
          color: AppColors.textPrimary(context),
        ),
      ),
    );
  }
}
