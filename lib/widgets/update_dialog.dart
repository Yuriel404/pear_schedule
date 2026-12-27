import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/remote_notice.dart';
import '../models/update_progress.dart';
import '../services/external_link_service.dart';
import 'markdown_lite.dart';
import 'update_progress_view.dart';

/// 检测到新版本时的弹窗：只讲"更新了什么"，以及要不要现在装。
///
/// [onInstall] 为空时不显示「立即更新」按钮（例如 Web 端无法安装 APK）；
/// 安装是用户主动发起的动作，因此它的失败原因会回显在弹窗里。
///
/// 返回 true 表示用户点了「立即更新」。
Future<bool> showUpdateDialog(
  BuildContext context, {
  required RemoteUpdate update,
  Future<String> Function()? onInstall,
  ValueListenable<UpdateProgress?>? downloadProgress,
  Future<bool> Function(String url)? onOpenLink,
}) async {
  final installed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _UpdateDialog(
      update: update,
      onInstall: onInstall,
      downloadProgress: downloadProgress,
      onOpenLink: onOpenLink,
    ),
  );
  return installed ?? false;
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.update,
    this.onInstall,
    this.downloadProgress,
    this.onOpenLink,
  });

  final RemoteUpdate update;
  final Future<String> Function()? onInstall;

  /// 下载进度（含速度）；为 null 时显示不确定进度条。
  final ValueListenable<UpdateProgress?>? downloadProgress;

  /// 打开更新说明里的链接；为空时链接不可点。
  final Future<bool> Function(String url)? onOpenLink;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _installing = false;
  String? _result;

  Future<void> _install() async {
    final onInstall = widget.onInstall;
    if (onInstall == null || _installing) return;
    setState(() {
      _installing = true;
      _result = null;
    });
    final message = await onInstall();
    if (!mounted) return;
    setState(() {
      _installing = false;
      _result = message;
    });
  }

  Future<void> _openLink(Uri uri) async {
    final onOpenLink = widget.onOpenLink;
    if (onOpenLink != null) {
      await onOpenLink(uri.toString());
      return;
    }
    await ExternalLinkService().open(uri);
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    final textSecondary = AppColors.textSecondary(context);
    final canInstall = widget.onInstall != null;
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      title: Text('发现新版本 ${update.version}'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (update.force) ...[
              Text(
                '这是一次建议尽快完成的更新。',
                style: TextStyle(fontSize: 13, color: textSecondary),
              ),
              const SizedBox(height: 10),
            ],
            if (update.notes.isEmpty)
              Text('本次更新未提供说明。', style: TextStyle(color: textSecondary))
            else
              SelectionArea(
                child: MarkdownLite(
                  update.notes,
                  baseSize: 14,
                  color: textSecondary,
                  onLinkTap: _openLink,
                ),
              ),
            if (_installing) ...[
              const SizedBox(height: 16),
              UpdateProgressView(progress: widget.downloadProgress),
            ],
            if (_result != null) ...[
              const SizedBox(height: 16),
              Text(
                _result!,
                style: TextStyle(height: 1.45, color: textSecondary),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _installing
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('稍后'),
        ),
        if (canInstall)
          FilledButton(
            onPressed: _installing ? null : _install,
            child: const Text('立即更新'),
          ),
      ],
    );
  }
}
