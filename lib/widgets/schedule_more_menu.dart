import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 课表页「更多」菜单里的动作。
///
/// 用枚举而不是下标数字：菜单项的顺序即使用户看惯了也不该被代码顺序绑住，
/// 顺序调整时改枚举声明即可，回调里的分支不用跟着重排。
enum ScheduleMoreAction {
  /// 保存课表图片到用户选择的位置或系统相册。
  save,

  /// 分享课表图片。
  share,

  /// 全屏查看。
  fullscreen,

  /// 整学期课表 / 单周课表。
  wholeSemester,

  /// 一屏显示全部课程 / 按内容拉长。
  oneScreen,

  /// 打开独立日程页（日 / 月 / 清单）；周课表仍留在当前页。
  dayMode,

  /// 新建日程。
  createAgenda,

  /// 显示 / 隐藏课表右下角待办按钮。
  toggleAgendaButton,

  /// 显示 / 隐藏姓名。
  toggleStudentName,

  /// 叠加同学课表 / 调整叠加显示。
  overlayPeers,
}

/// 「更多」菜单的项。
///
/// 抬头卡（窄屏）与顶部工具条（宽屏）共用这一份：两处各写一遍的话，加一个
/// 菜单项就得记得改两处，迟早会漏。
List<PopupMenuEntry<ScheduleMoreAction>> scheduleMoreMenuItems(
  BuildContext context, {
  required bool dayMode,
  required bool wholeSemester,
  bool oneScreenMode = false,
  bool canToggleStudentName = false,
  bool hideStudentName = false,
  bool canOverlayPeers = false,
  bool peersVisible = false,
  bool showAgendaButton = true,
}) {
  return [
    // 周课表留在原页，日 / 月 / 清单进入独立日程页；不再维护第二套单日界面。
    PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.dayMode,
      child: _MenuItemRow(
        icon: dayMode
            ? Icons.calendar_view_week_rounded
            : Icons.calendar_month_rounded,
        label: dayMode ? '周课表' : '日历视图',
      ),
    ),
    // 在课表页的两个视图里都能直接新建日程；新建待办由编辑器里切换类型完成，
    // 不再多占一项。
    const PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.createAgenda,
      child: _MenuItemRow(icon: Icons.add_task_rounded, label: '新建日程'),
    ),
    PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.toggleAgendaButton,
      child: _MenuItemRow(
        icon: showAgendaButton
            ? Icons.visibility_off_outlined
            : Icons.visibility_outlined,
        label: showAgendaButton ? '隐藏待办按钮' : '显示待办按钮',
      ),
    ),
    // 视图切换放在前三项之内：它是"看什么"，比"怎么分享"更常用，
    // 也给周次栏腾出横向空间。
    PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.wholeSemester,
      child: _MenuItemRow(
        icon: wholeSemester
            ? Icons.view_week_outlined
            : Icons.calendar_view_month_rounded,
        label: wholeSemester ? '单周课表' : '整学期课表',
      ),
    ),
    // 默认开启，让所有节次尽量落在一屏；关掉后按内容自适应拉长并可滚动。
    PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.oneScreen,
      child: _MenuItemRow(
        icon: Icons.fit_screen_outlined,
        label: '一屏显示全部课程',
        trailing: oneScreenMode
            ? Icon(
                Icons.check_rounded,
                size: 18,
                color: AppColors.accentDeep(context),
              )
            : null,
      ),
    ),
    if (canToggleStudentName)
      PopupMenuItem<ScheduleMoreAction>(
        value: ScheduleMoreAction.toggleStudentName,
        child: _MenuItemRow(
          icon: hideStudentName
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          label: hideStudentName ? '显示学号姓名' : '隐藏学号姓名',
        ),
      ),
    if (canOverlayPeers)
      PopupMenuItem<ScheduleMoreAction>(
        value: ScheduleMoreAction.overlayPeers,
        child: _MenuItemRow(
          icon: peersVisible ? Icons.layers_rounded : Icons.layers_outlined,
          label: peersVisible ? '调整叠加显示' : '叠加同学课表',
        ),
      ),
    const PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.save,
      child: _MenuItemRow(icon: Icons.download_rounded, label: '保存课表图片'),
    ),
    const PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.share,
      child: _MenuItemRow(icon: Icons.ios_share_rounded, label: '分享课表图片'),
    ),
    const PopupMenuItem<ScheduleMoreAction>(
      value: ScheduleMoreAction.fullscreen,
      child: _MenuItemRow(icon: Icons.fullscreen_rounded, label: '全屏查看'),
    ),
  ];
}

/// 「更多」按钮。
///
/// 点击区压到 32 的方块，与左侧「第 X 周」同高、同一图标尺寸。默认的
/// IconButton 会占 48×48，18 的图标缩在正中，看起来和周次下拉隔了一大段、
/// 也重得多。
class ScheduleMoreMenuButton extends StatelessWidget {
  const ScheduleMoreMenuButton({
    super.key,
    required this.dayMode,
    required this.wholeSemester,
    required this.onSelected,
    this.compact = false,
    this.foreground,
    this.oneScreenMode = false,
    this.canToggleStudentName = false,
    this.hideStudentName = false,
    this.canOverlayPeers = false,
    this.peersVisible = false,
    this.showAgendaButton = true,
  });

  final bool dayMode;
  final bool wholeSemester;
  final ValueChanged<ScheduleMoreAction> onSelected;
  final bool compact;
  final bool oneScreenMode;
  final bool canToggleStudentName;
  final bool hideStudentName;
  final bool canOverlayPeers;
  final bool peersVisible;
  final bool showAgendaButton;

  /// 图标颜色。抬头卡上要走 Hero 智能前景色，工具条上走正文色。
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final ink = foreground ?? AppColors.textPrimary(context);
    // 不给 `icon:`：PopupMenuButton 的默认图标是平台自适应的（Android 竖排三点、
    // 其余平台横排三点），手机上的观感与改动前一致。颜色走 iconTheme，
    // 与抬头卡原来那层 Theme 是同一套写法。
    return Theme(
      data: Theme.of(
        context,
      ).copyWith(iconTheme: Theme.of(context).iconTheme.copyWith(color: ink)),
      child: PopupMenuButton<ScheduleMoreAction>(
        tooltip: '更多操作',
        padding: EdgeInsets.zero,
        iconSize: compact ? 18 : 20,
        style: IconButton.styleFrom(
          fixedSize: const Size(32, 32),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        // 菜单面板的底色与圆角统一走应用内口径，与周次下拉对齐。
        color: AppColors.card(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onSelected: onSelected,
        itemBuilder: (context) => scheduleMoreMenuItems(
          context,
          dayMode: dayMode,
          wholeSemester: wholeSemester,
          oneScreenMode: oneScreenMode,
          canToggleStudentName: canToggleStudentName,
          hideStudentName: hideStudentName,
          canOverlayPeers: canOverlayPeers,
          peersVisible: peersVisible,
          showAgendaButton: showAgendaButton,
        ),
      ),
    );
  }
}

class _MenuItemRow extends StatelessWidget {
  const _MenuItemRow({required this.icon, required this.label, this.trailing});

  final IconData icon;
  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.accentDeep(context)),
        const SizedBox(width: 8),
        Text(label),
        if (trailing != null) ...[const SizedBox(width: 10), trailing!],
      ],
    );
  }
}
