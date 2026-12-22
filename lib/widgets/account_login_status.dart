import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_typography.dart';
import '../models/saved_account.dart';
import 'animated_ellipsis.dart';

/// 已保存账号列表上方的登录进度状态。
///
/// 自动登录期间账号列表仍然保留（用户看得到将登录的是哪一个账号），但列表
/// 不能继续点，顶部用这块状态卡明确告知「正在登录」。不弹窗、不整页遮挡：
/// 登录是系统自动发起的，不应打断用户查看账号。
class AccountLoginStatus extends StatelessWidget {
  const AccountLoginStatus({super.key, required this.account});

  /// 正在登录的账号；列表里找不到对应记录时为空，此时只显示进度标题。
  final SavedAccount? account;

  static const String label = '正在登录';

  /// 账号行的副标题文字：有姓名时保留学号，无姓名时不重复学号。
  static String identityOf(SavedAccount? account) {
    if (account == null) return '';
    if (!account.hasName) return account.studentId;
    return '${account.cleanName}  ${account.studentId}';
  }

  @override
  Widget build(BuildContext context) {
    final identity = identityOf(account);
    final textPrimary = AppColors.textPrimary(context);
    return Semantics(
      liveRegion: true,
      container: true,
      label: identity.isEmpty ? label : '$label $identity',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(
            color: AppColors.divider(context).withValues(alpha: 0.8),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.accentDeep(context),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedEllipsis(
                    text: label,
                    style: AppType.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                  if (identity.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      identity,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.secondary.copyWith(
                        color: AppColors.textSecondary(context),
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
