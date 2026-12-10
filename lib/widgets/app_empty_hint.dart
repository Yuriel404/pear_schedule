import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';

/// 一行居中的说明，用于「这里暂时没内容」这类不需要图标与动作的占位。
///
/// 与 [AppEmptyState] 的分工：
/// - 要告诉用户下一步怎么做，用 [AppEmptyState]，它带图标、标题、可点示例与动作；
/// - 只想说明当前是什么状态，用这里。字体 14 号、字重 600，比正文稍重，因为它
///   是这块区域里唯一的文字。
///
/// 此前同样的「一句居中灰字」在教师查询页写了三份（`QueryPlaceholderPanel`），
/// 在空闲教室页又写了两份（私有 `_PlaceholderPanel` 与结果面板里的空态分支），
/// 字号与字重一样，内边距与容器各不相同。
class AppEmptyHint extends StatelessWidget {
  const AppEmptyHint({super.key, required this.message});

  final String message;

  /// 这块文字的排版。
  ///
  /// 供 `AnimatedEllipsis` 这类需要自己控制文字内容、不能直接用 [Text] 的场合复用，
  /// 避免又写一份字号与颜色。其它地方请直接使用 [AppEmptyHint]。
  static TextStyle textStyle(BuildContext context) => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.4,
    color: AppColors.textSecondary(context),
  );

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.cardPadding,
          vertical: AppSpacing.md + AppSpacing.xxs,
        ),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: textStyle(context),
        ),
      ),
    );
  }
}
