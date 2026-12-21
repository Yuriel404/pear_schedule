import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

import '../app/app_colors.dart';
import '../app/app_links.dart';
import '../app/app_scope.dart';
import '../widgets/bottom_safe_area.dart';

/// 反馈入口页：说明用途，并给出「反馈群」链接。
///
/// 不再在客户端里写群号：群号会变，硬编码进去就得发版才能更正。统一跳
/// 网页版反馈页（[feedbackUrl]），联系方式与最新群信息由网页侧维护。
///
/// 入口放在「关于」里——反馈是低频动作，不需要占常驻入口。
class FeedbackGroupPage extends StatelessWidget {
  const FeedbackGroupPage({super.key});

  /// 反馈页地址（内含最新的反馈群信息）。
  static const feedbackUrl = feedbackGroupUrl;

  Future<void> _open(BuildContext context) async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('打开反馈群', detail: feedbackUrl);
    final ok = await dependencies.links.open(
      feedbackUrl,
      webOnlyWindowName: '_blank',
    );
    if (!context.mounted || ok) return;
    dependencies.diagnostics.addAction(
      '打开反馈群  失败',
      detail: feedbackUrl,
      isError: true,
    );
    AppToast.show(context, '链接打开失败，请稍后重试', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('反馈群'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + bottomSafePadding(context),
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.forum_outlined,
                      size: 20,
                      color: AppColors.accentDeep(context),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '加入反馈群',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '遇到登录或同步问题、有功能建议，或者只是想聊聊课表，'
                  '都可以到反馈群里反馈。开发者也在群里，反馈会被看到。',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _open(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accentButtonSurface(context),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('打开反馈页'),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '将在系统浏览器中打开反馈页（m.njust.store），'
                  '里面是最新的反馈群信息。',
                  style: TextStyle(fontSize: 11.5, color: textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
