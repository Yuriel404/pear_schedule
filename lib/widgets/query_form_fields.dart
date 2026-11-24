import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 查询表单里的下拉框：`cardSoft` 填充、圆角 14、label 浮在框内。
///
/// 必须带一圈 `divider` 描边：`cardSoft` 是 `#F7F4FF`，落在白色卡片上只差 2%
/// 亮度，落在页面底色 `#F8F4FF` 上则完全同色——不描边时这框在屏幕上等于不存在，
/// 用户只会看到一行浮着的 label。
///
/// 由「空闲教室」页先用的样式抽出来，教室课表等查询页共用，避免各写一份
/// 长得差不多的 `InputDecorator + DropdownButton`。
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
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  /// 未选中任何项时的占位文案。
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: AppColors.divider(context)),
    );
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        filled: true,
        fillColor: AppColors.cardSoft(context),
        border: border,
        enabledBorder: border,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          // DropdownButton 要求 itemHeight ≥ kMinInteractiveDimension(48)，
          // 小于它会在运行时断言失败（红屏）。
          itemHeight: 48,
          hint: hint == null
              ? null
              : Text(
                  hint!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary(context),
                  ),
                ),
          dropdownColor: AppColors.dropdownSurface(context),
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textPrimary(context),
            fontWeight: FontWeight.w600,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
