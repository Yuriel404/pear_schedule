import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../services/account_center_endpoints.dart';

/// 引导已登录用户中心、但还没绑定学籍的账号去补一次学籍认证。
///
/// 这类账号能进生态应用，但拿不到学生身份，涉及学籍的功能一律用不了。认证
/// 动作在学籍认证服务里完成（教育邮箱验证码），这里只负责把用户送过去。
class StudentVerificationGuide extends StatelessWidget {
  const StudentVerificationGuide({super.key});

  /// 返回 true 表示用户点了「去认证」并已发起跳转。
  static Future<bool> show(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => const StudentVerificationGuide(),
    );
    return result ?? false;
  }

  Future<void> _openVerify(BuildContext context) async {
    final uri = Uri.parse(AccountCenterEndpoints.verifyBaseUrl);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (context.mounted) Navigator.of(context).pop(opened);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('补全学籍认证'),
      content: SizedBox(
        width: 360,
        child: Text(
          '这个账号还没有绑定学籍。完成教育邮箱认证后，才能使用需要学生身份的功能。',
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('稍后'),
        ),
        FilledButton(
          onPressed: () => _openVerify(context),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentDeep(context),
          ),
          child: const Text('去认证'),
        ),
      ],
    );
  }
}
