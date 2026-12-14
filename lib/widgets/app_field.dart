import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';

/// 输入框的统一尺寸与文字样式。
///
/// 定这套口径之前，全项目同时存在 11 / 12 / 14 / 18 四种输入框圆角、12.5 / 13 /
/// 13.5 / 14 四种提示字号、20 与 24 两种前缀图标，还有「常驻描边」与「只在聚焦时
/// 描边」两种策略。失物招领与师生服务平台的搜索框甚至是逐字相同的两份拷贝。
/// 用户在同一台设备上连着开两个页面，看到的输入框不一样，会以为装的是两个版本。
///
/// 现在统一为：
/// - 圆角 [AppRadius.field]（14）；
/// - 提示文字 [hintSize]（13.5），输入内容 [textSize]（14）；
/// - 前缀图标 [iconSize]（20）。
///
/// 描边只保留一种：填充色 `cardSoft` 配 `divider` 常驻边线，聚焦时换成
/// `accentDeep` 1.2。**不再区分承载面**——本应用的页面底色是 `#F8F4FF`、填充色是
/// `#F7F4FF`，两者只差 1/255，8 位色深下渲染成同一个颜色；只要不描边，输入框就
/// 只剩一行浮着的提示文字。失物招领、师生服务平台、图书馆、WebVPN 四处原来正是
/// 这么写的，在真机上确实看不出框。
abstract final class AppFieldMetrics {
  /// 提示文字字号。比输入内容小半号，退到内容之后。
  static const double hintSize = 13.5;

  /// 输入内容字号。
  static const double textSize = 14;

  /// 前缀图标边长。
  static const double iconSize = 20;

  /// 输入内容的文字样式。直接给 `TextField.style` 用。
  static TextStyle textStyle(BuildContext context) =>
      TextStyle(fontSize: textSize, color: AppColors.textPrimary(context));

  /// 提示文字的样式。
  static TextStyle hintStyle(BuildContext context) =>
      TextStyle(fontSize: hintSize, color: AppColors.textSecondary(context));
}

/// 输入框的 [InputDecoration]。
///
/// 需要自定义 [TextField] 的其它参数时用它；只是普通单行输入用 [AppTextField]。
/// [contentPadding] 刻意不给默认值：搜索框、带 label 的表单字段、带前后缀图标的
/// 框，内边距本来就该不同，这里只负责圆角、填充、描边、提示字号与图标尺寸。
InputDecoration appFieldDecoration(
  BuildContext context, {
  String? hintText,
  String? labelText,
  IconData? prefixIcon,
  Widget? suffixIcon,
  EdgeInsetsGeometry? contentPadding,
  String? helperText,
  String? errorText,
  bool enabled = true,
}) {
  final radius = BorderRadius.circular(AppRadius.field);
  final restBorder = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: AppColors.divider(context)),
  );
  return InputDecoration(
    hintText: hintText,
    hintStyle: AppFieldMetrics.hintStyle(context),
    labelText: labelText,
    helperText: helperText,
    errorText: errorText,
    isDense: true,
    filled: true,
    fillColor: AppColors.cardSoft(context),
    prefixIcon: prefixIcon == null
        ? null
        : Icon(prefixIcon, size: AppFieldMetrics.iconSize),
    suffixIcon: suffixIcon,
    contentPadding: contentPadding,
    border: restBorder,
    enabledBorder: restBorder,
    disabledBorder: restBorder,
    focusedBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: AppColors.accentDeep(context), width: 1.2),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: Theme.of(context).colorScheme.error),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: Theme.of(context).colorScheme.error,
        width: 1.2,
      ),
    ),
  );
}

/// 同排输入框与下拉框。
///
/// 下拉箭头有 24 的最小按钮高度，而单行输入框的文字行高约 21；即使内边距
/// 相同，直接放进 [Row] 也会差 2~3px。这里用 [IntrinsicHeight] 让同一排的
/// 输入框、下拉框拉伸到相同高度，联系方式这类「姓名 + 类型」并排布局一律
/// 用它，不再各自猜高度。
class AppFieldRow extends StatelessWidget {
  const AppFieldRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// 与 [AppTextField] 同口径的下拉选择框。
///
/// 页面不再自己写 `InputDecorator + DropdownButton`，也不单独指定圆角、填充、
/// 描边或字号：这些都来自 [appFieldDecoration]。
class AppDropdownField<T> extends StatelessWidget {
  const AppDropdownField({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.label,
    this.hint,
    this.enabled = true,
  });

  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? label;
  final String? hint;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: appFieldDecoration(
        context,
        labelText: label,
        // 与 AppTextField 用同一套内边距：之前下拉框给 8/6 的上下内边距，
        // 再叠一个 48 的 itemHeight，放在联系方式这种「输入框 + 下拉框」同排
        // 的位置就会比输入框高一截。
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        enabled: enabled,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          itemHeight: null,
          // 与输入框的前缀图标同尺寸；默认 24 的箭头会把下拉框撑高 3px。
          iconSize: AppFieldMetrics.iconSize,
          hint: hint == null
              ? null
              : Text(
                  hint!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFieldMetrics.hintStyle(context),
                ),
          dropdownColor: AppColors.dropdownSurface(context),
          style: AppFieldMetrics.textStyle(context),
          items: items,
          onChanged: enabled ? onChanged : null,
        ),
      ),
    );
  }
}

/// 按统一外观渲染的单行输入框。
///
/// 与直接用 [TextField] 的差别只有两点：装饰由 [appFieldDecoration] 给，输入内容
/// 的字号锁在 [AppFieldMetrics.textSize]。第二点不能省——提示文字是 13.5 而输入
/// 内容默认继承 `bodyLarge`（16），一敲字就比提示大两号，看着像换了字体。
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    this.hintText,
    this.labelText,
    this.prefixIcon,
    this.suffixIcon,
    this.onChanged,
    this.onSubmitted,
    this.keyboardType,
    this.textInputAction,
    this.contentPadding,
    this.helperText,
    this.focusNode,
    this.enabled = true,
    this.autofocus = false,
    this.obscureText = false,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.readOnly = false,
    this.onTap,
    this.onEditingComplete,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.autofillHints,
    this.enableSuggestions = true,
    this.autocorrect = true,
  });

  final TextEditingController controller;
  final String? hintText;
  final String? labelText;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final EdgeInsetsGeometry? contentPadding;
  final String? helperText;
  final FocusNode? focusNode;
  final bool enabled;
  final bool autofocus;
  final bool obscureText;
  final int maxLines;
  final int? minLines;
  final int? maxLength;
  final bool readOnly;
  final VoidCallback? onTap;
  final VoidCallback? onEditingComplete;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final bool enableSuggestions;
  final bool autocorrect;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      autofocus: autofocus,
      obscureText: obscureText,
      maxLines: maxLines,
      minLines: minLines,
      maxLength: maxLength,
      readOnly: readOnly,
      onTap: onTap,
      onEditingComplete: onEditingComplete,
      textCapitalization: textCapitalization,
      inputFormatters: inputFormatters,
      autofillHints: autofillHints,
      enableSuggestions: enableSuggestions,
      autocorrect: autocorrect,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      // 移动端默认点击空白只收键盘、不释放焦点；搜索框会因此一直停在
      // 输入态，切回页面时键盘又弹起来。统一在点击外部时真正 unfocus。
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      style: AppFieldMetrics.textStyle(context),
      decoration: appFieldDecoration(
        context,
        hintText: hintText,
        labelText: labelText,
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        contentPadding: contentPadding,
        helperText: helperText,
        enabled: enabled,
      ),
    );
  }
}
