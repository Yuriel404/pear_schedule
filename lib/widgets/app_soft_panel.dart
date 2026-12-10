import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';

/// 软底面板：比内容卡片浅一档的底色，配一条细描边，不用阴影。
///
/// 用于「结果区」这类需要在卡片内部再分一层的区域。描边不能省：
/// [AppColors.cardSoft] 与页面底色几乎同色，只靠填充看不出边界。
///
/// 此前「空闲教室」页把这个容器写了两遍（一处装结果网格，一处装占位说明），
/// 两处的底色、圆角、描边与最小高度逐字相同；「教室课表」页又写了一个不带
/// 最小高度的 `_Panel`，同一个容器共三份。
class AppSoftPanel extends StatelessWidget {
  const AppSoftPanel({
    super.key,
    this.minHeight,
    this.padding,
    required this.child,
  });

  /// 最小高度。整页滚动时外层不再有 `Expanded` 撑高度，没有下限会塌成一条细线。
  final double? minHeight;

  final EdgeInsetsGeometry? padding;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: minHeight == null
          ? null
          : BoxConstraints(minHeight: minHeight!),
      padding: padding,
      // 子级是列表时，不裁剪会让行的底色盖住圆角那一圈。
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: child,
    );
  }
}
