import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

class QueryDropdownField<T> extends StatelessWidget {
  const QueryDropdownField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final selected = items.indexWhere((item) => item.$1 == value);
    return MiuixOverlaySpinnerPreference(
      title: label,
      summary: selected < 0 ? hint : items[selected].$2,
      items: [for (final item in items) MiuixDropdownItem(text: item.$2)],
      selectedIndex: selected < 0 ? 0 : selected,
      showValue: false,
      enabled: items.isNotEmpty,
      onSelectedIndexChange: (index) => onChanged(items[index].$1),
    );
  }
}
