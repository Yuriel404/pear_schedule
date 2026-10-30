import '../widgets/app_preference.dart';
import '../widgets/app_text.dart';
import '../widgets/app_messages.dart';
import '../widgets/app_page.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';

/// 反馈入口页：说明用途，并给出「反馈群」链接。
///
/// 不再在客户端里写群号：群号会变，硬编码进去就得发版才能更正。统一跳
/// 网页版反馈页（[feedbackUrl]），联系方式与最新群信息由网页侧维护。
///
/// 入口放在「关于」里——反馈是低频动作，不需要占常驻入口。
class FeedbackGroupPage extends StatelessWidget {
  const FeedbackGroupPage({super.key});

  /// 反馈页地址（内含最新的反馈群信息）。
  static const feedbackUrl = 'https://m.njust.store/contact';

  Future<void> _open(BuildContext context) async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('打开反馈群', detail: feedbackUrl);
    final ok = await dependencies.links.open(feedbackUrl);
    if (!context.mounted || ok) return;
    dependencies.diagnostics.addAction(
      '打开反馈群 · 失败',
      detail: feedbackUrl,
      isError: true,
    );
    AppMessages.of(context).show('链接打开失败，请稍后重试');
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: '反馈群',
    scrollable: true,
    content: (padding) => ListView(
      padding: padding + const EdgeInsets.only(top: 12, bottom: 24),
      children: [
        MiuixCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: AppText(
                  '遇到登录或同步问题、有功能建议，或者只是想聊聊课表，都可以到反馈群里反馈。开发者也在群里，反馈会被看到。',
                  style: AppTypography.callout.copyWith(
                    color: AppColors.textSecondary(context),
                    height: 1.5,
                  ),
                ),
              ),
              AppPreference(
                title: '反馈群',
                summary: 'm.njust.store',
                endActions: const [Icon(Icons.open_in_new_rounded, size: 18)],
                onClick: () => _open(context),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
