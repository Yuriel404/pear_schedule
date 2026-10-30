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
    this.value,
  });

  final bool alignLeading;
  final String? value;

  @override
  Widget build(BuildContext context) => MiuixBasicComponent(
    title: title,
    titleColor: titleColor,
    summary: summary,
    summaryColor: summaryColor,
    startAction: alignLeading || startAction != null
        ? SizedBox(
            width: 24,
            child: IconTheme.merge(
              data: const IconThemeData(size: 20),
              child: Center(child: startAction),
            ),
          )
        : startAction,
    endActions: value == null
        ? endActions
        : [
            Flexible(
              child: MiuixText(
                value!,
                style: MiuixTheme.of(context).textStyles.body2,
                color: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (endActions?.isNotEmpty ?? false) const SizedBox(width: 8),
            ...?endActions,
          ],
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

class AppPreferenceGroup extends MiuixPreferenceGroup {
  const AppPreferenceGroup({
    super.key,
    required super.children,
    super.hasLeading,
    super.title,
    super.footer,
  });
}
