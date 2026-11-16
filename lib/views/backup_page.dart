import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../services/backup_service.dart';
import 'baidu_cloud_backup_card.dart';
import 'github_release_backup_card.dart';
import 'webdav_backup_card.dart';

/// 备份与恢复：把本机数据打包加密成单文件，交给用户自己保存。
///
/// 只备份「重装后拿不回来」的东西；教务课表、成绩、考试都能重新拉取，
/// 账号密码不随备份流转。
class BackupPage extends StatefulWidget {
  const BackupPage({super.key, this.initialBytes, this.initialName});

  /// 从系统「用梨课程打开」进入时直接带入的备份内容。
  final Uint8List? initialBytes;
  final String? initialName;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final BackupService _service = BackupService();
  final _restorePassword = TextEditingController();

  Uint8List? _pickedBytes;
  String _pickedName = '';
  bool _busy = false;
  BackupRestorePolicy _localRestorePolicy = BackupRestorePolicy.overwrite;

  @override
  void initState() {
    super.initState();
    _pickedBytes = widget.initialBytes;
    _pickedName = widget.initialName ?? '';
    if (_pickedBytes != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toast('已打开备份文件，请输入口令恢复');
      });
    }
  }

  @override
  void dispose() {
    _restorePassword.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export() async {
    final choice = await _promptBackupPassword(cloud: false);
    if (choice == null || !mounted) return;
    final password = choice.password;
    setState(() => _busy = true);
    try {
      final result = await _service.export(password: password);
      if (!mounted) return;
      final name = BackupService.fileNameFor(DateTime.now());
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              result.bytes,
              name: name,
              mimeType: BackupService.mimeType,
            ),
          ],
          fileNameOverrides: [name],
        ),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(
        '已生成 ${result.report.entryCount} 项数据，'
        '${(result.bytes.length / 1024).toStringAsFixed(1)} KB',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('导出失败：${error.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<({Uint8List bytes, String name, bool passwordProtected})?>
  _createBackupForCloud() async {
    return _createCloudBackup(includeBackgroundBytes: true);
  }

  Future<({Uint8List bytes, String name, bool passwordProtected})?>
  _createBackupForBaiduCloud() async {
    return _createCloudBackup(includeBackgroundBytes: false);
  }

  Future<({Uint8List bytes, String name, bool passwordProtected})?>
  _createCloudBackup({required bool includeBackgroundBytes}) async {
    final choice = await _promptBackupPassword(cloud: true);
    if (choice == null || !mounted) return null;
    final password = choice.password;
    setState(() => _busy = true);
    try {
      final result = await _service.export(
        password: password,
        includeBackgroundBytes: includeBackgroundBytes,
      );
      if (!mounted) return null;
      return (
        bytes: result.bytes,
        name: BackupService.fileNameFor(DateTime.now()),
        passwordProtected: password.isNotEmpty,
      );
    } catch (error) {
      if (mounted) {
        _toast(
          '生成云端备份失败：'
          '${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<_BackupPasswordChoice?> _promptBackupPassword({required bool cloud}) {
    return showDialog<_BackupPasswordChoice>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BackupPasswordDialog(cloud: cloud),
    );
  }

  Future<void> _restoreCloudBackup(
    Uint8List bytes,
    String name,
    BackupRestorePolicy policy,
    bool restoreBackground,
  ) async {
    final password = await _promptRestorePassword(name);
    if (password == null || !mounted) return;
    await _restoreBytes(
      bytes: bytes,
      password: password,
      policy: policy,
      restoreBackground: restoreBackground,
    );
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(withData: true);
      final file = result?.files.single;
      if (file == null || file.bytes == null) return;
      if (!mounted) return;
      setState(() {
        _pickedBytes = file.bytes;
        _pickedName = file.name;
      });
    } catch (error) {
      if (!mounted) return;
      _toast('选择文件失败：$error');
    }
  }

  Future<void> _restore() async {
    final bytes = _pickedBytes;
    if (bytes == null) {
      _toast('先选一个备份文件');
      return;
    }
    if (_restorePassword.text.isEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('使用空口令恢复？'),
          content: const Text(
            '如果这份备份没有设置口令，可以直接继续；'
            '如果创建时设置过口令，请返回填写。',
            style: TextStyle(fontSize: 13, height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('返回填写'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('继续恢复'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    await _restoreBytes(
      bytes: bytes,
      password: _restorePassword.text,
      policy: _localRestorePolicy,
    );
  }

  Future<String?> _promptRestorePassword(String name) async {
    final controller = TextEditingController(text: _restorePassword.text);
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('恢复备份'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 3,
              softWrap: true,
              style: const TextStyle(fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '备份口令（未设置可留空）',
                helperText: '留空将按无口令方式恢复',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('开始恢复'),
          ),
        ],
      ),
    );
    controller.dispose();
    return password;
  }

  Future<void> _restoreBytes({
    required Uint8List bytes,
    required String password,
    required BackupRestorePolicy policy,
    bool restoreBackground = true,
  }) async {
    setState(() => _busy = true);
    try {
      final report = await _service.restore(
        bytes: bytes,
        password: password,
        policy: policy,
        restoreBackground: restoreBackground,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await _showRestoreDone(report, policy, restoreBackground);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(error.toString());
    }
  }

  Future<void> _showRestoreDone(
    BackupReport report,
    BackupRestorePolicy policy,
    bool restoreBackground,
  ) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('恢复完成'),
        content: Text(
          '${policy == BackupRestorePolicy.overwrite ? '覆盖恢复' : '仅补齐缺失项'}：'
          '写入 ${report.entryCount} 项'
          '${report.skippedCount > 0 ? '，跳过 ${report.skippedCount} 项现有数据' : ''}。\n\n'
          '${restoreBackground ? '背景图按备份内容恢复。' : '已保留本机当前背景图。'}\n\n'
          '请彻底关闭并重新打开梨课程，'
          '自定义课程与备注才会全部生效。',
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryDeep,
            ),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final textPrimary = AppColors.textPrimary(context);
    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          _card(
            context,
            children: [
              Text(
                '备份包含',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '自定义课程、课程备注、手动调整与覆盖、'
                '课表背景图、外观设置、同学课表、开学日期。',
                style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
              ),
              const SizedBox(height: 10),
              Text(
                '不包含账号密码，也不包含教务课表、成绩和考试——'
                '这些重新登录就能拉回来。',
                style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          BaiduCloudBackupCard(
            createBackup: _createBackupForCloud,
            createBackupWithoutBackground: _createBackupForBaiduCloud,
            onRestoreBackup: _restoreCloudBackup,
          ),
          const SizedBox(height: 12),
          GitHubReleaseBackupCard(
            createBackup: _createBackupForCloud,
            onRestoreBackup: _restoreCloudBackup,
          ),
          const SizedBox(height: 12),
          WebDavBackupCard(
            createBackup: _createBackupForCloud,
            onRestoreBackup: _restoreCloudBackup,
          ),
          const SizedBox(height: 12),
          _card(
            context,
            children: [
              Text(
                '导出备份',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '点击生成后，在下一步设置口令。口令可留空，但会显示风险提示。',
                style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => unawaited(_export()),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryDeep,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('生成并分享'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _card(
            context,
            children: [
              Text(
                '从备份恢复',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => unawaited(_pickFile()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDeep,
                    backgroundColor: AppColors.cardSoft(context),
                    side: BorderSide.none,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: Text(
                    _pickedName.isEmpty ? '选择备份文件' : _pickedName,
                    maxLines: 3,
                    softWrap: true,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '恢复方式',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 7),
              SegmentedButton<BackupRestorePolicy>(
                segments: const [
                  ButtonSegment(
                    value: BackupRestorePolicy.overwrite,
                    icon: Icon(Icons.sync_alt_rounded, size: 17),
                    label: Text('覆盖'),
                  ),
                  ButtonSegment(
                    value: BackupRestorePolicy.keepExisting,
                    icon: Icon(Icons.playlist_add_check_rounded, size: 17),
                    label: Text('仅补齐'),
                  ),
                ],
                selected: {_localRestorePolicy},
                showSelectedIcon: false,
                onSelectionChanged: (selection) {
                  setState(() => _localRestorePolicy = selection.single);
                },
              ),
              const SizedBox(height: 6),
              Text(
                _localRestorePolicy == BackupRestorePolicy.overwrite
                    ? '备份中的设置和内容会覆盖本机同名项目。'
                    : '保留本机已有设置，只写入当前缺少的项目。',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.45,
                  color: secondary,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _restorePassword,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '备份口令（未设置可留空）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => unawaited(_restore()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDeep,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('开始恢复'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '设置口令后，备份文件需要对应口令才能打开；未设置口令的备份'
            '可能被取得文件的人直接读取。请只保存在自己的私人位置。',
            style: TextStyle(fontSize: 11, height: 1.6, color: secondary),
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, {required List<Widget> children}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _BackupPasswordChoice {
  const _BackupPasswordChoice(this.password);

  final String password;
}

class _BackupPasswordDialog extends StatefulWidget {
  const _BackupPasswordDialog({required this.cloud});

  final bool cloud;

  @override
  State<_BackupPasswordDialog> createState() => _BackupPasswordDialogState();
}

class _BackupPasswordDialogState extends State<_BackupPasswordDialog> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    final password = _password.text;
    if (password.isNotEmpty && password.length < 6) {
      setState(() => _error = '口令至少 6 位，或完全留空');
      return;
    }
    if (password.isNotEmpty && password != _confirm.text) {
      setState(() => _error = '两次输入的口令不一致');
      return;
    }
    Navigator.of(context).pop(_BackupPasswordChoice(password));
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return AlertDialog(
      title: const Text('设置备份口令'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: const InputDecoration(
              labelText: '口令（可留空）',
              helperText: '设置后忘记口令将无法恢复',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _confirm,
            obscureText: true,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: '再次输入口令',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            widget.cloud
                ? '留空也能上传到你自己的百度网盘，但取得文件或能登录该网盘的人'
                      '可以直接读取备份内容。'
                : '留空会生成无口令备份，任何取得文件的人都可以读取其中的课程、'
                      '备注和个人设置。',
            style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFB42318)),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.cloud ? '继续上传' : '生成备份'),
        ),
      ],
    );
  }
}
