import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

/// 列表图标列对齐，文字样式与交互使用 Miuix 基础行。
class AppPreference extends MiuixBasicComponent {
  const AppPreference({
    super.key,
    super.title,
    super.titleColor,
    super.summary,
    super.summaryColor,
    super.startAction,
    super.endActions,
    super.bottomAction,
    super.insideMargin,
    super.onClick,
    super.onClickLabel,
    super.role,
    super.holdDownState,
    super.enabled,
    super.content,
    this.alignLeading = false,
  });

  final bool alignLeading;

  @override
  Widget build(BuildContext context) => MiuixBasicComponent(
    title: title,
    summary: summary,
    startAction: alignLeading
        ? SizedBox(width: 24, child: Center(child: startAction))
        : startAction,
    endActions: endActions,
    bottomAction: bottomAction,
    insideMargin: insideMargin,
    onClick: onClick,
    onClickLabel: onClickLabel,
    role: role,
    holdDownState: holdDownState,
    enabled: enabled,
    content: content,
  );
}
