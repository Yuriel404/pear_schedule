import 'package:flutter/material.dart';

import '../app/app_colors.dart';

class WeekSelector extends StatelessWidget {
  const WeekSelector({
    super.key,
    required this.compact,
    required this.value,
    required this.minWeek,
    required this.maxWeek,
    required this.onChanged,
    this.foreground,
    this.currentWeek,
  });

  final bool compact;
  final int value;
  final int minWeek;
  final int maxWeek;
  final ValueChanged<int>? onChanged;

  /// 触发器上的前景色。为空时跟随 Hero 底色（白字 / 深字）；放在普通浅色
  /// 表面（例如桌面端顶部工具条）时由调用方传入正文色，否则白字会消失在
  /// 浅底上。
  final Color? foreground;

  /// 今天所在周。传入后，翻到别的周时触发器第二行标「非本周」，下拉列表里
  /// 那一周也带「本周」标记——状态说清楚，跳回去的动作另有按钮。
  final int? currentWeek;

  @override
  Widget build(BuildContext context) {
    // 触发器在 Hero 上：文字与箭头按 Hero 底色亮度自动选白/深；桌面工具条等
    // 普通浅色表面由调用方给 foreground，避免继续用 Hero 的前景色。
    final onTrigger = foreground ?? AppColors.heroOnSurface(context);
    // 展开的面板统一走应用内的菜单口径（与「更多」以及成绩、课表查询的
    // 菜单同底色/同文字色），不再沿用 Hero 的紫底白字——那是唯一一处紫色
    // 菜单，且自定义主题色时前景色会跟着翻转，和别的菜单越看越不像一家。
    final panelColor = AppColors.card(context);
    final panelText = AppColors.textPrimary(context);
    final itemFontSize = compact ? 13.0 : 14.0;

    return Container(
      // 与右侧「更多」按钮同一套尺码：行高 32、图标 18/20，两者并排时
      // 视觉重量一致，也不会因为一方是 48 的方形点击区而显得离得很远。
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(compact ? 14 : 18),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          isDense: true,
          iconSize: compact ? 18 : 20,
          dropdownColor: panelColor,
          iconEnabledColor: onTrigger,
          // 与 PopupMenu 的圆角对齐（主题默认只有 4，圆得和卡片不是一个语言）。
          borderRadius: BorderRadius.circular(16),
          // 面板里的文字：跟随全局菜单（深色正文、常规字重）。
          style: TextStyle(
            color: panelText,
            fontSize: itemFontSize,
            fontWeight: FontWeight.w500,
          ),
          // 收起时显示的是触发器，不是菜单项：单独给 Hero 前景色 + 粗体，
          // 否则上面的 style 会把「第 X 周」也染成正文色，在紫底上看不清。
          selectedItemBuilder: (context) => [
            for (var week = minWeek; week <= maxWeek; week++)
              Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '\u7b2c $week \u5468',
                    style: TextStyle(
                      color: onTrigger,
                      fontSize: compact ? 13 : 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (currentWeek != null && week != currentWeek)
                    Text(
                      '非本周',
                      maxLines: 1,
                      style: TextStyle(
                        color: onTrigger.withValues(alpha: 0.72),
                        fontSize: compact ? 9 : 10,
                        fontWeight: FontWeight.w500,
                        height: 1.1,
                      ),
                    ),
                ],
              ),
          ],
          onChanged: onChanged == null
              ? null
              : (week) {
                  if (week != null) {
                    onChanged!(week);
                  }
                },
          items: [
            for (var week = minWeek; week <= maxWeek; week++)
              DropdownMenuItem<int>(
                value: week,
                // 与「更多」菜单同构：行首留一个 18px 图标位。当前周打勾，
                // 其余留空，标签因此左对齐，扫视时不会跳来跳去。
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 18,
                      child: week == value
                          ? Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: AppColors.accentDeep(context),
                            )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Text('\u7b2c $week \u5468'),
                    if (week == currentWeek) ...[
                      const SizedBox(width: 6),
                      Text(
                        '本周',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accentDeep(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
