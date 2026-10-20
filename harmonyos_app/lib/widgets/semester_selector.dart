import 'package:flutter/material.dart';

import '../app/app_colors.dart';

class SemesterSelector extends StatelessWidget {
  const SemesterSelector({
    super.key,
    required this.value,
    required this.selected,
    required this.onChanged,
  });

  final List<String> value;
  final String? selected;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final textColor = AppColors.textPrimary(context);
    final dropdownColor = AppColors.dropdownSurface(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final selectorWidth = constraints.maxWidth
            .clamp(112.0, 164.0)
            .toDouble();

        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: selectorWidth,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selected,
                isDense: true,
                isExpanded: true,
                alignment: Alignment.centerRight,
                dropdownColor: dropdownColor,
                borderRadius: BorderRadius.circular(18),
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
                iconEnabledColor: textColor,
                onChanged: onChanged == null
                    ? null
                    : (semesterValue) {
                        if (semesterValue != null) {
                          onChanged!(semesterValue);
                        }
                      },
                selectedItemBuilder: (context) {
                  return value
                      .map(
                        (semesterValue) => Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            semesterValue,
                            textAlign: TextAlign.right,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      )
                      .toList();
                },
                items: [
                  for (final semesterValue in value)
                    DropdownMenuItem<String>(
                      value: semesterValue,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          semesterValue,
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
