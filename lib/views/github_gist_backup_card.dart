import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../services/backup_service.dart';
import '../services/github_gist_service.dart';

class GitHubGistBackupCard extends StatefulWidget {
  const GitHubGistBackupCard({
    super.key,
    required this.createBackup,
    required this.onRestoreBackup,
    this.service,
  });

  final Future<({Uint8List bytes, String name, bool passwordProtected})?>
  Function()
  createBackup;
  final Future<void> Function(
    Uint8List bytes,
    String name,
    BackupRestorePolicy policy,
    bool restoreBackground,
  )
  onRestoreBackup;
  final GitHubGistService? service;

  @override
  State<GitHubGistBackupCard> createState() => _GitHubGistBackupCardState();
}

class _GitHubGistBackupCardState extends State<GitHubGistBackupCard> {
  late final GitHubGistService _service = widget.service ?? GitHubGistService();
  GitHubGistUser? _user;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  bool get _supported => !kIsWeb;

  @override
  void initState() {
    super.initState();
    if (!_supported) {
      _loading = false;
      return;
    }
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    if (!await _service.hasSavedAuthorization()) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    await _loadUser();
  }

  Future<void> _loadUser() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await _service.fetchUser();
      if (!mounted) return;
      setState(() {
        _user = user;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _user = null;
        _loading = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _connect() async {
    if (!_service.isConfigured) {
      setState(() => _error = 'GitHub App 尚未配置');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final authorization = await _service.startDeviceAuthorization();
      if (!mounted) return;
      setState(() => _busy = false);
      final user = await showDialog<GitHubGistUser>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _GitHubDeviceDialog(
          service: _service,
          authorization: authorization,
        ),
      );
      if (user == null || !mounted) return;
      setState(() => _user = user);
      _toast('GitHub 已连接');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _upload() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final backup = await widget.createBackup();
      if (backup == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await _service.uploadBackup(
        bytes: backup.bytes,
        fileName: backup.name,
        passwordProtected: backup.passwordProtected,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('备份已上传到 GitHub Gist');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final versions = await _service.listBackups();
      if (!mounted) return;
      setState(() => _busy = false);
      if (versions.isEmpty) {
        _toast('GitHub Gist 里还没有梨课程备份');
        return;
      }
      final version = await showModalBottomSheet<GitHubGistVersion>(
        context: context,
        showDragHandle: true,
        builder: (_) => _GistVersionPicker(versions: versions),
      );
      if (version == null || !mounted) return;
      final policy = await showModalBottomSheet<BackupRestorePolicy>(
        context: context,
        showDragHandle: true,
        builder: (_) => _GistRestorePolicySheet(version: version),
      );
      if (policy == null || !mounted) return;
      setState(() => _busy = true);
      final bytes = await _service.downloadBackup(version);
      if (!mounted) return;
      await widget.onRestoreBackup(bytes, version.fileName, policy, true);
      if (!mounted) return;
      setState(() => _busy = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _disconnect() async {
    await _service.disconnect();
    if (!mounted) return;
    setState(() {
      _user = null;
      _error = null;
    });
    _toast('已断开 GitHub');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _describe(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final connected = _user != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.code_rounded,
                color: AppColors.primaryDeep,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'GitHub Gist',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
              if (connected)
                IconButton(
                  tooltip: '刷新 GitHub',
                  onPressed: _busy ? null : () => unawaited(_loadUser()),
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
              if (connected)
                PopupMenuButton<String>(
                  tooltip: 'Gist 设置',
                  onSelected: (value) {
                    if (value == 'disconnect') unawaited(_disconnect());
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'disconnect',
                      child: Text('断开连接'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!_supported)
            Text(
              'GitHub Gist 备份目前仅支持 Android 与 iOS。',
              style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
            )
          else if (_loading)
            Row(
              children: [
                const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 9),
                Text(
                  '正在检查 GitHub 连接…',
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
              ],
            )
          else if (connected)
            _GitHubAccountSummary(user: _user!)
          else
            Text(
              _service.isConfigured ? '备份将保存到你自己的私密 Gist。' : 'GitHub App 尚未配置。',
              style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
            ),
          if (_supported && connected) ...[
            const SizedBox(height: 6),
            Text(
              '私密 Gist 仍可通过链接访问。',
              style: TextStyle(fontSize: 11.5, color: secondary),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: Color(0xFFB42318),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (_supported && connected)
            Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => unawaited(_upload()),
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: const Text('上传备份'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => unawaited(_restore()),
                    icon: const Icon(Icons.cloud_download_outlined, size: 18),
                    label: const Text('从 Gist 恢复'),
                  ),
                ),
              ],
            )
          else if (_supported)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy || !_service.isConfigured
                    ? null
                    : () => unawaited(_connect()),
                icon: const Icon(Icons.code_rounded, size: 18),
                label: const Text('GitHub'),
              ),
            ),
          if (_busy) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(minHeight: 2),
          ],
        ],
      ),
    );
  }
}

class _GitHubDeviceDialog extends StatefulWidget {
  const _GitHubDeviceDialog({
    required this.service,
    required this.authorization,
  });

  final GitHubGistService service;
  final GitHubDeviceAuthorization authorization;

  @override
  State<_GitHubDeviceDialog> createState() => _GitHubDeviceDialogState();
}

class _GitHubDeviceDialogState extends State<_GitHubDeviceDialog> {
  bool _cancelled = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_poll());
  }

  Future<void> _poll() async {
    try {
      final user = await widget.service.pollAuthorization(
        widget.authorization,
        isCancelled: () => _cancelled,
      );
      if (mounted && !_cancelled) Navigator.of(context).pop(user);
    } catch (error) {
      if (!mounted || _cancelled) return;
      setState(() => _error = error.toString());
    }
  }

  void _cancel() {
    _cancelled = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('连接 GitHub'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('在 GitHub 输入此代码：', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          SelectableText(
            widget.authorization.userCode,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => unawaited(
              launchUrl(
                widget.authorization.verificationUri,
                mode: LaunchMode.externalApplication,
              ),
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 17),
            label: const Text('打开 GitHub'),
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Text(
              _error!,
              style: const TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Color(0xFFB42318),
              ),
            )
          else
            const Row(
              children: [
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 9),
                Text('等待授权…', style: TextStyle(fontSize: 12)),
              ],
            ),
        ],
      ),
      actions: [TextButton(onPressed: _cancel, child: const Text('取消'))],
    );
  }
}

class _GitHubAccountSummary extends StatelessWidget {
  const _GitHubAccountSummary({required this.user});

  final GitHubGistUser user;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      children: [
        ClipOval(
          child: SizedBox(
            width: 38,
            height: 38,
            child: user.avatarUrl.isEmpty
                ? const ColoredBox(
                    color: Color(0xFFE8EAF0),
                    child: Icon(Icons.person_outline_rounded, size: 21),
                  )
                : Image.network(
                    user.avatarUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const ColoredBox(
                      color: Color(0xFFE8EAF0),
                      child: Icon(Icons.person_outline_rounded, size: 21),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              if (user.login.isNotEmpty && user.login != user.displayName) ...[
                const SizedBox(height: 2),
                Text(
                  '@${user.login}',
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _GistVersionPicker extends StatelessWidget {
  const _GistVersionPicker({required this.versions});

  final List<GitHubGistVersion> versions;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text(
              '选择 Gist 版本',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 16),
            for (final version in versions) _GistVersionTile(version: version),
          ],
        ),
      ),
    );
  }
}

class _GistVersionTile extends StatelessWidget {
  const _GistVersionTile({required this.version});

  final GitHubGistVersion version;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        leading: const Icon(Icons.settings_backup_restore_rounded),
        title: Text(
          version.fileName,
          maxLines: 3,
          softWrap: true,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${_formatGistTime(version.createdAt)}'
          ' · ${_formatGistBytes(version.size)}'
          '${version.passwordProtected ? ' · 有口令' : ' · 无口令'}',
          maxLines: 3,
          softWrap: true,
        ),
        isThreeLine: true,
        onTap: () => Navigator.of(context).pop(version),
      ),
    );
  }
}

class _GistRestorePolicySheet extends StatefulWidget {
  const _GistRestorePolicySheet({required this.version});

  final GitHubGistVersion version;

  @override
  State<_GistRestorePolicySheet> createState() =>
      _GistRestorePolicySheetState();
}

class _GistRestorePolicySheetState extends State<_GistRestorePolicySheet> {
  BackupRestorePolicy? _policy;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '选择恢复方式',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '${_formatGistTime(widget.version.createdAt)}'
              '${widget.version.passwordProtected ? ' · 有口令' : ' · 无口令'}',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 14),
            _GistPolicyOption(
              selected: _policy == BackupRestorePolicy.overwrite,
              title: '覆盖本机数据',
              description: '备份中的设置和内容覆盖本机同名项目。',
              onTap: () =>
                  setState(() => _policy = BackupRestorePolicy.overwrite),
            ),
            const SizedBox(height: 8),
            _GistPolicyOption(
              selected: _policy == BackupRestorePolicy.keepExisting,
              title: '仅补齐缺失项',
              description: '本机已有内容保持不变，只写入缺失项目。',
              onTap: () =>
                  setState(() => _policy = BackupRestorePolicy.keepExisting),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _policy == null
                    ? null
                    : () => Navigator.of(context).pop(_policy),
                child: const Text('继续恢复'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GistPolicyOption extends StatelessWidget {
  const _GistPolicyOption({
    required this.selected,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primaryDeep.withValues(alpha: 0.08)
          : AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected
                    ? AppColors.primaryDeep
                    : AppColors.textSecondary(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatGistTime(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

String _formatGistBytes(int bytes) {
  if (bytes <= 0) return '大小未知';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
