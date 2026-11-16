import 'package:flutter/material.dart';

/// 允许长选项折行的下拉表单字段。
///
/// 默认 `DropdownButtonFormField` 在选中值较长时会压成单行，遇到学院、部门
/// 这类较长的名称容易在窄屏溢出。这里同时放宽菜单项与选中项的高度，并给
/// 文本保留折行空间。
class WrappingDropdownFormField<T> extends StatelessWidget {
  const WrappingDropdownFormField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.decoration,
    this.dropdownColor,
  });

  final String label;
  final T? value;
  final List<({T value, String label})> options;
  final ValueChanged<T?> onChanged;
  final InputDecoration? decoration;
  final Color? dropdownColor;

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(
      fontSize: 14,
      color: Theme.of(context).colorScheme.onSurface,
    );
    final menuMaxHeight = (MediaQuery.sizeOf(context).height * 0.45).clamp(
      220.0,
      420.0,
    );
    return DropdownButtonFormField<T>(
      initialValue: value,
      decoration: decoration,
      style: textStyle,
      dropdownColor: dropdownColor,
      borderRadius: BorderRadius.circular(12),
      isExpanded: true,
      itemHeight: null,
      menuMaxHeight: menuMaxHeight.toDouble(),
      selectedItemBuilder: (context) => [
        for (final option in options)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              option.label,
              maxLines: 2,
              softWrap: true,
              overflow: TextOverflow.ellipsis,
              style: textStyle,
            ),
          ),
      ],
      items: [
        for (final option in options)
          DropdownMenuItem<T>(
            value: option.value,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Text(
                option.label,
                maxLines: 4,
                softWrap: true,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
          ),
      ],
      onChanged: onChanged,
      hint: Text(label),
    );
  }
}
