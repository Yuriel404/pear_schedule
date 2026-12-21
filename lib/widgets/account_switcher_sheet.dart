import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/window_size.dart';
import '../models/saved_account.dart';

/// 账号面板的呈现形态。
///
/// 手机与平板竖屏用底部弹层（拇指够得到）；一旦宽度进入侧边导航范围，弹层
/// 会横跨整个窗口且贴着底边，与桌面的操作习惯不符，改用居中对话框。这与
/// `courseDetailPresentationFor` 的分档口径一致：形态由窗口宽度决定，不由
/// 各页面自己判断。
enum AccountSwitcherPresentation { bottomSheet, dialog }

AccountSwitcherPresentation accountSwitcherPresentationFor(WindowWidth width) {
  return width.usesSideNavigation
      ? AccountSwitcherPresentation.dialog
      : AccountSwitcherPresentation.bottomSheet;
}

/// 用户在账号面板里选了什么。
enum AccountSwitcherActionKind {
  /// 切换到某个已保存的账号。
  switchTo,

  /// 添加一个新账号（进入登录表单）。
  add,

  /// 从本机移除某个账号。
  remove,
}

class AccountSwitcherChoice {
  const AccountSwitcherChoice.switchTo(SavedAccount this.account)
    : kind = AccountSwitcherActionKind.switchTo;

  const AccountSwitcherChoice.add()
    : kind = AccountSwitcherActionKind.add,
      account = null;

  const AccountSwitcherChoice.remove(SavedAccount this.account)
    : kind = AccountSwitcherActionKind.remove;

  final AccountSwitcherActionKind kind;

  /// [AccountSwitcherActionKind.add] 时为空。
  final SavedAccount? account;
}

/// 打开账号面板，返回用户的选择；直接关掉时返回 null。
Future<AccountSwitcherChoice?> showAccountSwitcher(
  BuildContext context, {
  required List<SavedAccount> accounts,
  required String? activeStudentId,
  bool busy = false,
}) {
  final presentation = accountSwitcherPresentationFor(
    WindowWidth.of(MediaQuery.sizeOf(context).width),
  );
  Widget build(BuildContext innerContext) {
    return AccountSwitcherView(
      accounts: accounts,
      activeStudentId: activeStudentId,
      busy: busy,
      onClose: presentation == AccountSwitcherPresentation.dialog
          ? () => Navigator.of(innerContext).pop()
          : null,
      onChoice: (choice) => Navigator.of(innerContext).pop(choice),
    );
  }

  if (presentation == AccountSwitcherPresentation.bottomSheet) {
    return showModalBottomSheet<AccountSwitcherChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.card(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: build,
    );
  }
  return showDialog<AccountSwitcherChoice>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (innerContext) => Dialog(
      backgroundColor: AppColors.card(innerContext),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: build(innerContext),
      ),
    ),
  );
}

/// 账号面板的内容本体。
///
/// 只负责「显示 + 汇报选择」，不自己切换账号、不自己删记录：弹层与对话框
/// 是两个不同的 route，在里面做异步操作会让关闭时机变得难以预测。真正的
/// 切换与移除由调用方在面板关闭后执行。
class AccountSwitcherView extends StatelessWidget {
  const AccountSwitcherView({
    super.key,
    required this.accounts,
    required this.activeStudentId,
    required this.onChoice,
    this.busy = false,
    this.onClose,
  });

  final List<SavedAccount> accounts;
  final String? activeStudentId;
  final ValueChanged<AccountSwitcherChoice> onChoice;
  final bool busy;

  /// 非空时右上角显示关闭按钮（对话框形态用；底部弹层靠下滑关闭）。
  final VoidCallback? onClose;

  static const String title = '账号';
  static const String currentBadge = '当前';
  static const String addAccount = '添加账号';
  static const String removeFromDevice = '从本机移除';
  static const String noPasswordHint = '未保存密码';
  static const String switchAction = '切换';

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                ),
                if (onClose != null)
                  IconButton(
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
          if (busy) const LinearProgressIndicator(minHeight: 2),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              children: [
                for (final account in accounts)
                  SavedAccountRow(
                    account: account,
                    isActive: account.studentId == activeStudentId,
                    busy: busy,
                    onTap: () =>
                        onChoice(AccountSwitcherChoice.switchTo(account)),
                    onRemove: () =>
                        onChoice(AccountSwitcherChoice.remove(account)),
                  ),
                if (accounts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Text(
                      '还没有保存其他账号。登录一次后会自动保存在这里。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.6,
                        color: textSecondary,
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Divider(height: 1, color: AppColors.divider(context)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => onChoice(const AccountSwitcherChoice.add()),
                    icon: const Icon(Icons.person_add_alt_rounded, size: 20),
                    label: const Text(addAccount),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      alignment: Alignment.centerLeft,
                      foregroundColor: AppColors.accentDeep(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一条账号：头像 + 姓名 + 学号与类型 + 动作入口。
///
/// 面板与未登录页共用同一份实现，两处的头像、角标、副标题口径才不会漂移。
class SavedAccountRow extends StatelessWidget {
  const SavedAccountRow({
    super.key,
    required this.account,
    required this.isActive,
    required this.busy,
    required this.onTap,
    required this.onRemove,
    this.switchLabel = AccountSwitcherView.switchAction,
  });

  final SavedAccount account;
  final bool isActive;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  /// 菜单里「点这一条」的措辞。未登录页用「登录」，账号面板用「切换」。
  final String switchLabel;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    // 有姓名时：标题是姓名，副标题带学号；没有姓名时：标题就是学号，
    // 副标题不再重复学号，避免出现「学号 学号」。
    final subtitle = <String>[
      if (account.hasName) account.studentId,
      account.accountTypeLabel,
      if (!account.hasPassword) AccountSwitcherView.noPasswordHint,
    ].join('  ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: isActive
            ? AppColors.accentTint(context).withValues(alpha: 0.35)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: busy ? null : onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                _AccountAvatar(account: account, highlighted: isActive),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              account.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                              ),
                            ),
                          ),
                          if (isActive) ...[
                            const SizedBox(width: 8),
                            _Badge(text: AccountSwitcherView.currentBadge),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                if (isActive)
                  // 当前账号不给「从本机移除」：移除会连「当前」标记一起清掉，
                  // 而会话还在，界面就成了「已登录但列表里没有这个账号」。要
                  // 清掉它，先退出登录，退出后这条记录会出现在未登录列表里。
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Icon(
                      Icons.check_rounded,
                      size: 20,
                      color: AppColors.accentDeep(context),
                    ),
                  )
                else
                  // 菜单项只表达「哪一种动作」，具体是哪个账号由本行的闭包
                  // 决定，因此 value 用动作类型而不是整条记录。
                  PopupMenuButton<AccountSwitcherActionKind>(
                    enabled: !busy,
                    tooltip: '',
                    icon: const Icon(Icons.more_horiz_rounded, size: 20),
                    onSelected: (kind) {
                      if (kind == AccountSwitcherActionKind.remove) {
                        onRemove();
                      } else {
                        onTap();
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: AccountSwitcherActionKind.switchTo,
                        child: Text(switchLabel),
                      ),
                      const PopupMenuItem(
                        value: AccountSwitcherActionKind.remove,
                        child: Text(AccountSwitcherView.removeFromDevice),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountAvatar extends StatelessWidget {
  const _AccountAvatar({required this.account, required this.highlighted});

  final SavedAccount account;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final label = _avatarLabel(account);
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.accentDeep(context)
            : AppColors.appIconBackground(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: label.length > 1 ? 13 : 16,
          fontWeight: FontWeight.w700,
          color: highlighted
              ? Colors.white
              : AppColors.appIconForeground(context),
        ),
      ),
    );
  }

  /// 有姓名取姓名首字，没有姓名取学号后两位。
  ///
  /// 不使用网络头像：学校接口没有稳定可用的头像地址，拿一个会 404 的 URL
  /// 去渲染只会换来一片空白。
  static String _avatarLabel(SavedAccount account) {
    final name = account.cleanName;
    if (name.isNotEmpty) return name.characters.first;
    final id = account.studentId;
    if (id.length >= 2) return id.substring(id.length - 2);
    return id.isEmpty ? '?' : id;
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.accentDeep(context).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: AppColors.accentDeep(context),
        ),
      ),
    );
  }
}
