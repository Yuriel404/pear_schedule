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

class AppPreferenceGroup extends StatelessWidget {
  const AppPreferenceGroup({
    super.key,
    required this.children,
    this.hasLeading = false,
  });

  final List<Widget> children;
  final bool hasLeading;

  @override
  Widget build(BuildContext context) => MiuixCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0)
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: hasLeading ? 48 : 16,
                end: 16,
              ),
              child: const MiuixHorizontalDivider(),
            ),
          children[index],
        ],
      ],
    ),
  );
}
