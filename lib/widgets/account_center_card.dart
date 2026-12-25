import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../services/account_center_controller.dart';
import '../services/account_center_endpoints.dart';
import '../services/verify_account_service.dart';
import 'set_password_dialog.dart';

/// 账号安全卡片：展示学号与绑定状态，提供手动绑定、站内设密与账号中心外链。
///
/// 登录成功后的自动建号可能失败，这里允许用户用当前学校会话重新静默换票，
/// 不必退出账号重新登录。登录入口本身仍在登录页。
class AccountCenterCard extends StatelessWidget {
  const AccountCenterCard({
    super.key,
    required this.controller,
    this.centerUrl = AccountCenterEndpoints.accountPage,
  });

  final AccountCenterController controller;
  final String centerUrl;

  Future<void> _bind(BuildContext context) async {
    final bound = await controller.bindCampusIdentity();
    if (!context.mounted) return;
    if (!bound) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('学籍绑定完成')));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final profile = controller.profile;
        if (profile == null) {
          return _PlaceholderCard(
            controller: controller,
            onBind: () => _bind(context),
          );
        }
        return _ContentCard(
          controller: controller,
          profile: profile,
          centerUrl: centerUrl,
          onBind: () => _bind(context),
        );
      },
    );
  }
}

class _PlaceholderCard extends StatelessWidget {
  const _PlaceholderCard({required this.controller, required this.onBind});

  final AccountCenterController controller;
  final Future<void> Function() onBind;

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '账号中心',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              if (controller.isBusy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '尚未获取到学籍档案。点击“绑定学籍”会用当前学校登录态静默换票并同步档案。',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonal(
              onPressed: controller.isBusy ? null : onBind,
              child: const Text('绑定学籍'),
            ),
          ),
          if (controller.lastError != null) ...[
            const SizedBox(height: 8),
            Text(
              controller.lastError!,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppColors.danger(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ContentCard extends StatelessWidget {
  const _ContentCard({
    required this.controller,
    required this.profile,
    required this.centerUrl,
    required this.onBind,
  });

  final AccountCenterController controller;
  final VerifyProfile profile;
  final String centerUrl;
  final Future<void> Function() onBind;

  Future<void> _openCenter(BuildContext context) async {
    final uri = Uri.tryParse(centerUrl);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开账号中心')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final studentId = profile.studentId;
    final nickname = profile.nickname;
    final hasCustomPassword = profile.hasCustomPassword;
    final wechatBound = profile.wechatBound;
    final qqBound = profile.qqBound;
    final schoolBound = profile.schoolBound;
    final emailBound = profile.emailBound;

    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '账号中心',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              if (controller.isBusy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoRow(label: '学号', value: studentId.isEmpty ? '未绑定' : studentId),
          if (nickname.isNotEmpty) _InfoRow(label: '昵称', value: nickname),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Badge(text: '学校认证', active: schoolBound),
              _Badge(text: '教育邮箱', active: emailBound),
              _Badge(text: '微信', active: wechatBound),
              _Badge(text: 'QQ', active: qqBound),
              _Badge(text: '独立密码', active: hasCustomPassword),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            hasCustomPassword
                ? '已设置独立密码，可在用户中心用「学号 + 密码」登录。'
                : '尚未设置独立密码。设置后即可用「学号 + 密码」登录用户中心，免密进入全校接入应用。',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!schoolBound)
                FilledButton(
                  onPressed: controller.isBusy ? null : onBind,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accentDeep(context),
                  ),
                  child: const Text('绑定学籍'),
                ),
              FilledButton.tonal(
                onPressed: controller.isBusy
                    ? null
                    : () => SetPasswordDialog.show(
                        context,
                        controller: controller,
                      ),
                child: Text(hasCustomPassword ? '修改独立密码' : '设置独立密码'),
              ),
              OutlinedButton(
                onPressed: () => _openCenter(context),
                child: const Text('前往账号中心（绑定微信 / QQ）'),
              ),
            ],
          ),
          if (controller.lastError != null) ...[
            const SizedBox(height: 10),
            Text(
              controller.lastError!,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppColors.danger(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: child,
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.active});

  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? AppColors.accentDeep(context)
        : AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        active ? text : '$text 未绑定',
        style: TextStyle(fontSize: 11, color: color),
      ),
    );
  }
}
