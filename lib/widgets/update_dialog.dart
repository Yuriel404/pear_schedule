import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/remote_notice.dart';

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
  ValueListenable<double?>? downloadProgress,
}) async {
  final installed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _UpdateDialog(
      update: update,
      onInstall: onInstall,
      downloadProgress: downloadProgress,
    ),
  );
  return installed ?? false;
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.update,
    this.onInstall,
    this.downloadProgress,
  });

  final RemoteUpdate update;
  final Future<String> Function()? onInstall;

  /// 下载进度（0..1）；为 null 时显示不确定进度条。
  final ValueListenable<double?>? downloadProgress;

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
              Text(
                update.notes,
                style: TextStyle(height: 1.5, color: textSecondary),
              ),
            if (_installing) ...[
              const SizedBox(height: 16),
              _DownloadProgress(progress: widget.downloadProgress),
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

/// 安装中的下载进度：有确定进度就显示百分比，未知总量时退回不确定进度条。
class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({this.progress});

  final ValueListenable<double?>? progress;

  @override
  Widget build(BuildContext context) {
    final listenable = progress;
    if (listenable == null) {
      return const LinearProgressIndicator(minHeight: 3);
    }
    return ValueListenableBuilder<double?>(
      valueListenable: listenable,
      builder: (context, value, _) {
        if (value == null) {
          return const LinearProgressIndicator(minHeight: 3);
        }
        final percent = (value.clamp(0.0, 1.0) * 100).toStringAsFixed(0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(value: value.clamp(0.0, 1.0), minHeight: 3),
            const SizedBox(height: 6),
            Text(
              '已下载 $percent%',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        );
      },
    );
  }
}
