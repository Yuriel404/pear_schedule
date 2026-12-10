import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import 'app_field.dart';

/// 查询表单里的下拉框：`cardSoft` 填充、圆角 [AppRadius.field]、label 浮在框内。
///
/// 必须带一圈 `divider` 描边：`cardSoft` 是 `#F7F4FF`，落在白色卡片上只差 2%
/// 亮度，落在页面底色 `#F8F4FF` 上则只差 1/255——不描边时这框在屏幕上等于不存在，
/// 用户只会看到一行浮着的 label。
///
/// 外观由 [appFieldDecoration] 给，与全项目其余输入框同一套，避免各写一份长得
/// 差不多的 `InputDecorator + DropdownButton`。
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
    return InputDecorator(
      decoration: appFieldDecoration(
        context,
        labelText: label,
        contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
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
