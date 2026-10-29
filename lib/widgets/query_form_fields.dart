import 'app_menu.dart';

import 'package:flutter/widgets.dart';

import 'package:flutter_miuix/miuix.dart';

class QueryDropdownField<T> extends StatelessWidget {
  const QueryDropdownField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.enabled = true,
  });

  final String label;
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;
  final String? hint;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final selected = items.indexWhere((item) => item.$1 == value);
    return AppMenu(
      title: label,
      summary: selected < 0 ? hint : items[selected].$2,
      enabled: enabled && items.isNotEmpty,
      items: [
        for (var index = 0; index < items.length; index++)
          MiuixDropdownItem(
            text: items[index].$2,
            selected: index == selected,
            onClick: () => onChanged(items[index].$1),
          ),
      ],
    );
  }
}
