import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/window_size.dart';

/// 宽屏课表页的顶部工具条（840 以上替代抬头卡片）。
///
/// 抬头卡片是为了在窄屏上把「学期 / 姓名 / 周次 / 视图 / 更多」塞进一块有限的
/// 横向空间——它靠两块行高叠起来换空间，一块约 96 高。宽屏不缺横向空间，缺的
/// 是纵向空间：把同样的信息压成一行 48 高的工具条，课表就多出一节的可见高度。
///
/// 这里只管排版，[weekSelector]、[viewSwitch]、[moreButton] 都由调用方传入：
/// 那几个控件都依赖课表页的状态，写在这里只能把整页搬进来，反而不好测。
class ScheduleTopToolbar extends StatelessWidget {
  const ScheduleTopToolbar({
    super.key,
    required this.title,
    this.titleLeading,
    required this.studentLine,
    this.studentIdentity,
    required this.weekSelector,
    required this.viewSwitch,
    required this.moreButton,
    this.todayButton = const SizedBox.shrink(),
    this.panelButton = const SizedBox.shrink(),
    this.height = LayoutMetrics.topBarHeight,
  });

  /// 主标题：学期名（或「本地自定义课表」「xxx（缓存）」「同步中…」）。
  final String title;

  /// 标题前的状态指示（登录同步中的小进度圈）；为空时只显示标题。
  final Widget? titleLeading;

  /// 标题右侧的次要信息（学生姓名、缓存提示）。为空时只显示标题。
  final String? studentLine;

  /// 姓名学号的整块身份标识（眼睛 + 文字），有姓名时由调用方传入。
  /// 可点击区域覆盖整块内容，眼睛本身位于最左侧。
  final Widget? studentIdentity;

  final Widget weekSelector;
  final Widget viewSwitch;
  final Widget moreButton;

  /// 「今天」按钮。整学期视图等不需要跳回本周的场合传空控件，不占位。
  final Widget todayButton;

  /// 右侧上下文面板的显示 / 收起按钮。宽度不够时传空控件。
  final Widget panelButton;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: DecoratedBox(
        // 不画成卡片：工具条是外壳的一部分，跟内容区靠一根细线分隔就够。
        // 圆角卡片会把「工具条」读成「又一张内容卡」，宽屏上一层层卡片最显乱。
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: AppColors.divider(context).withValues(alpha: 0.8),
              width: 0.8,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Row(
                  children: [
                    if (titleLeading != null) ...[
                      titleLeading!,
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (studentLine != null && studentLine!.isNotEmpty) ...[
                      // 两个信息之间只用间距分隔，不加中点之类的符号。
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          studentLine!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                    if (studentIdentity != null) ...[
                      const SizedBox(width: 10),
                      Flexible(child: studentIdentity!),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            weekSelector,
            const SizedBox(width: 2),
            todayButton,
            const SizedBox(width: 4),
            viewSwitch,
            const SizedBox(width: 2),
            panelButton,
            moreButton,
          ],
        ),
      ),
    );
  }
}
