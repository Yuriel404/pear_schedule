import 'app_text.dart';
import 'app_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_miuix/miuix.dart';

import '../app/app_colors.dart';
import '../models/remote_notice.dart';

/// 公告弹窗：一次展示本次所有未读公告。
///
/// [onOpenLink] 用于打开公告里的详情链接；为空时「查看详情」按钮不出现。
/// 公告为空时直接返回，不弹空窗。
Future<void> showNoticeDialog(
  BuildContext context,
  List<RemoteNotice> notices, {
  Future<bool> Function(String url)? onOpenLink,
}) async {
  if (notices.isEmpty) return;
  await showAppDialog<void>(
    context: context,
    builder: (dialogContext) =>
        _NoticeDialog(notices: notices, onOpenLink: onOpenLink),
  );
}

class _NoticeDialog extends StatelessWidget {
  const _NoticeDialog({required this.notices, this.onOpenLink});

  final List<RemoteNotice> notices;
  final Future<bool> Function(String url)? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    return AppDialog(
      title: notices.length > 1 ? '公告（${notices.length}）' : '公告',
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < notices.length; index++) ...[
              if (index > 0)
                SizedBox(
                  height: 28,
                  child: Center(child: MiuixHorizontalDivider()),
                ),
              _NoticeItem(
                notice: notices[index],
                onOpenLink: onOpenLink,
                textSecondary: textSecondary,
              ),
            ],
          ],
        ),
      ),
      actions: [
        MiuixButton(
          colors: MiuixButtonDefaults.buttonColorsPrimary(context),
          onPressed: () => Navigator.of(context).pop(),
          child: const AppText('知道了'),
        ),
      ],
    );
  }
}

class _NoticeItem extends StatelessWidget {
  const _NoticeItem({
    required this.notice,
    required this.onOpenLink,
    required this.textSecondary,
  });

  final RemoteNotice notice;
  final Future<bool> Function(String url)? onOpenLink;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    final url = notice.url;
    final openLink = onOpenLink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (notice.warning) ...[
              Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: MiuixTheme.of(context).colors.primary,
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: AppText(
                notice.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  height: 1.4,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
          ],
        ),
        if (notice.body.isNotEmpty) ...[
          const SizedBox(height: 8),
          AppText(
            notice.body,
            style: TextStyle(fontSize: 14, height: 1.55, color: textSecondary),
          ),
        ],
        if (url != null && openLink != null) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: MiuixButton(
              onPressed: () => openLink(url),
              minWidth: 0,
              minHeight: 36,
              insideMargin: const EdgeInsets.symmetric(horizontal: 8),
              child: const AppText('查看详情'),
            ),
          ),
        ],
      ],
    );
  }
}
