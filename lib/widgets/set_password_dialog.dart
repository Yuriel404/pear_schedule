import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../services/account_center_controller.dart';

/// 站内设置账号中心独立密码的对话框。
///
/// 完全在应用内完成，不跳转到外部网页：静默建号时生成的是 32 位随机密码，
/// 学生并不知道，因此这里没有「旧密码」输入项。
class SetPasswordDialog extends StatefulWidget {
  const SetPasswordDialog({super.key, required this.controller});

  final AccountCenterController controller;

  /// 打开对话框。用户设置成功返回 true，取消或失败返回 false。
  static Future<bool> show(
    BuildContext context, {
    required AccountCenterController controller,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => SetPasswordDialog(controller: controller),
    );
    return result ?? false;
  }

  @override
  State<SetPasswordDialog> createState() => _SetPasswordDialogState();
}

class _SetPasswordDialogState extends State<SetPasswordDialog> {
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();

  bool _submitting = false;
  bool _obscure = true;
  String? _errorText;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final password = _passwordController.text;
    final confirm = _confirmController.text;
    final validation = validatePasswordInput(
      password: password,
      confirmPassword: confirm,
      studentId: widget.controller.profile?.studentId ?? '',
    );
    if (validation != null) {
      setState(() => _errorText = validation);
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });
    final ok = await widget.controller.setPassword(
      password: password,
      confirmPassword: confirm,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _submitting = false;
      _errorText = widget.controller.lastError ?? '设置失败，请稍后重试';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('设置账号中心独立密码'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '设置后可用「学号 + 该密码」登录梨课程用户中心，全校接入的应用一键免密进入。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _passwordController,
              focusNode: _passwordFocus,
              obscureText: _obscure,
              enabled: !_submitting,
              autofillHints: const <String>[AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: '新密码',
                helperText: '至少 8 位，需同时包含字母与数字',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: _obscure ? '显示密码' : '隐藏密码',
                  onPressed: _submitting
                      ? null
                      : () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmController,
              obscureText: _obscure,
              enabled: !_submitting,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: '确认密码',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorText!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentDeep(context),
          ),
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('确认设置'),
        ),
      ],
    );
  }
}
