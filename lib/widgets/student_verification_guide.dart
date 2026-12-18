import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../services/account_center_controller.dart';

/// 提示用户中心账号尚未绑定学籍。
///
/// 梨课程客户端的正常绑定路径是学校统一身份认证：登录成功后，客户端用本机
/// CAS 会话静默换一张一次性票据，交给 `verify.njust.store` 建号并回写学籍。
/// 这里不再把用户引到教育邮箱补认证页面，避免把浏览器侧的后备路径当成主流程。
class StudentVerificationGuide extends StatefulWidget {
  const StudentVerificationGuide({super.key, required this.controller});

  final AccountCenterController controller;

  /// 返回 true 表示已检测到学籍绑定。
  static Future<bool> show(
    BuildContext context, {
    required AccountCenterController controller,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StudentVerificationGuide(controller: controller),
    );
    return result ?? false;
  }

  @override
  State<StudentVerificationGuide> createState() =>
      _StudentVerificationGuideState();
}

class _StudentVerificationGuideState extends State<StudentVerificationGuide> {
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onAccountCenterChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onAccountCenterChanged);
    super.dispose();
  }

  void _onAccountCenterChanged() {
    if (_closing || !mounted) return;
    final claims = widget.controller.claims;
    final profile = widget.controller.profile;
    // 绑定成功后可能只更新了 verify 档案、清空了旧的用户中心令牌，
    // 因此不能只看官方令牌声明，也要看 verify 档案是否已绑定学号。
    final verifiedByClaims = claims?.isVerifiedStudent == true;
    final verifiedByProfile =
        profile != null && !profile.pending && profile.studentId.isNotEmpty;
    if (!verifiedByClaims && !verifiedByProfile) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).pop(true);
    });
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return AlertDialog(
      title: const Text('完成学校统一身份认证登录'),
      content: SizedBox(
        width: 380,
        child: Text(
          '这个用户中心账号还没有绑定学籍。请关闭此提示，在登录页使用学校统一身份认证登录。'
          '登录成功后，客户端会用当前会话静默换取一次性票据，并由学籍认证服务自动完成绑定，'
          '不需要再输入邮箱验证码。',
          style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: _close,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentDeep(context),
          ),
          child: const Text('去学校登录'),
        ),
      ],
    );
  }
}
