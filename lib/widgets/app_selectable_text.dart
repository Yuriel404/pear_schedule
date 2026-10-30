import 'app_text.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_miuix/miuix.dart';

class AppSelectableText extends StatelessWidget {
  const AppSelectableText(this.data, {super.key, this.style});

  final String data;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => SelectableRegion(
    selectionControls: cupertinoTextSelectionHandleControls,
    contextMenuBuilder: (context, region) =>
        CupertinoAdaptiveTextSelectionToolbar.buttonItems(
          anchors: region.contextMenuAnchors,
          buttonItems: region.contextMenuButtonItems,
        ),
    child: AppText(
      data,
      style: style,
      selectionColor: MiuixTheme.of(
        context,
      ).colors.primary.withValues(alpha: 0.25),
    ),
  );
}
