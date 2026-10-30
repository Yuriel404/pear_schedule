import '../widgets/app_text.dart';
import '../widgets/app_messages.dart';
import '../widgets/app_page.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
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
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);

    return AppPage(
      title: '反馈群',
      content: (padding) => Padding(
        padding: padding,
        child: SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: AppPage.contentMargin,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                0,
                8,
                0,
                24 + bottomSafePadding(context),
              ),
              children: [
                SizedBox(
                  width: double.infinity,
                  child: MiuixCard(
                    insideMargin: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.forum_outlined,
                              size: 20,
                              color: AppColors.primaryDeep,
                            ),
                            const SizedBox(width: 8),
                            AppText(
                              '反馈群',
                              style: AppTypography.headline.copyWith(
                                color: textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        AppText(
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
                          child: MiuixButton(
                            onPressed: () => _open(context),
                            colors: MiuixButtonDefaults.buttonColorsPrimary(
                              context,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.open_in_new_rounded, size: 18),
                                const SizedBox(width: 8),
                                const AppText('反馈群'),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        AppText(
                          '将在系统浏览器中打开反馈页（m.njust.store），'
                          '里面是最新的反馈群信息。',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
