import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../services/backup_service.dart';
import '../services/github_oauth_link_service.dart';
import '../services/github_release_backup_service.dart';

class GitHubReleaseBackupCard extends StatefulWidget {
  const GitHubReleaseBackupCard({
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
  final GitHubReleaseBackupService? service;

  @override
  State<GitHubReleaseBackupCard> createState() =>
      _GitHubReleaseBackupCardState();
}

class _GitHubReleaseBackupCardState extends State<GitHubReleaseBackupCard> {
  late final GitHubReleaseBackupService _service =
      widget.service ?? GitHubReleaseBackupService();
  late final GitHubOAuthLinkService _oauth = GitHubOAuthLinkService();

  StreamSubscription<Uri>? _oauthSubscription;
  GitHubBackupUser? _user;
  GitHubBackupRepository? _repository;
  Uri? _installationUri;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  bool _waitingForOAuth = false;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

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
    await _oauth.start();
    _oauthSubscription = _oauth.links.listen(_handleOAuthCallback);
    final pending = await _oauth.consumeInitial();
    if (pending != null) return;
    if (!await _service.hasSavedAuthorization()) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    await _loadAccount();
  }

  Future<void> _loadAccount() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await _service.fetchUser();
      final repository = await _service.selectedRepository();
      if (!mounted) return;
      setState(() {
        _user = user;
        _repository = repository;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _user = null;
        _repository = null;
        _loading = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _connect() async {
    if (!_service.isConfigured) {
      setState(() => _error = 'GitHub 授权网关尚未配置');
      return;
    }
    setState(() {
      _error = null;
      _waitingForOAuth = true;
    });
    try {
      final uri = await _service.authorizationUri();
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw const GitHubBackupException('没有找到可用的浏览器');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _waitingForOAuth = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _handleOAuthCallback(Uri uri) async {
    if (!mounted || _busy) return;
    final oauthError = uri.queryParameters['error']?.trim() ?? '';
    if (oauthError.isNotEmpty) {
      setState(() {
        _busy = false;
        _waitingForOAuth = false;
        _error = switch (oauthError) {
          'access_denied' => '你已取消 GitHub 授权',
          'service_unavailable' => 'GitHub 授权服务暂时不可用，请稍后重试',
          'invalid_callback' || 'invalid_request' => 'GitHub 授权信息不完整，请重新连接',
          _ => 'GitHub 授权没有完成，请重试',
        };
      });
      return;
    }
    if (uri.queryParameters['setup'] == '1') {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final user = await _service.fetchUser();
        if (!mounted) return;
        setState(() {
          _user = user;
          _busy = false;
        });
        await _chooseRepository();
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = _describe(error);
        });
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await _service.completeBrowserAuthorization(uri);
      if (!mounted) return;
      setState(() {
        _user = user;
        _busy = false;
        _waitingForOAuth = false;
      });
      await _chooseRepository();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _waitingForOAuth = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _chooseRepository() async {
    if (_busy || _user == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repositories = await _service.listPrivateRepositories();
      if (!mounted) return;
      final installation = repositories.isEmpty
          ? await _service.installationUri()
          : _installationUri;
      if (!mounted) return;
      setState(() {
        _busy = false;
        _installationUri = installation;
        _error = repositories.isEmpty
            ? '没有找到可访问的私有仓库，可以创建新仓库或安装 GitHub App。'
            : null;
      });
      final choice = await showModalBottomSheet<_RepositoryChoice>(
        context: context,
        showDragHandle: true,
        builder: (_) => _RepositoryPicker(
          repositories: repositories,
          selectedId: _repository?.id,
          canInstall: installation != null,
        ),
      );
      if (choice == null || !mounted) return;
      switch (choice.action) {
        case _RepositoryAction.select:
          final selected = choice.repository;
          if (selected == null) return;
          await _selectRepository(selected);
          break;
        case _RepositoryAction.create:
          await _createRepository();
          break;
        case _RepositoryAction.install:
          await _openInstallation(installation);
          break;
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _selectRepository(GitHubBackupRepository selected) async {
    await _service.selectRepository(selected);
    if (!mounted) return;
    setState(() {
      _repository = selected;
      _installationUri = null;
      _error = null;
    });
    _toast('已选择 ${selected.fullName}');
  }

  Future<void> _createRepository() async {
    final user = _user;
    if (user == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('创建私有备份仓库'),
        content: Text(
          '将在 ${user.login} 下创建私有仓库 '
          '${GitHubReleaseBackupService.defaultRepositoryName}，'
          '并初始化默认分支用于保存 Release。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repository = await _service.createPrivateRepository(
        ownerLogin: user.login,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _repository = repository;
        _installationUri = null;
      });
      await _service.selectRepository(repository);
      if (mounted) _toast('已创建并选择 ${repository.fullName}');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _openInstallation(Uri? uri) async {
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      setState(() => _error = '无法打开 GitHub App 安装页面');
    }
  }

  Future<void> _openAppPermissions() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final uri = await _service.installationUri();
      if (!mounted) return;
      setState(() => _busy = false);
      if (uri == null) {
        setState(() => _error = '无法获取 GitHub App 安装地址');
        return;
      }
      await _openInstallation(uri);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _upload() async {
    if (_busy || _repository == null) return;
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
      _toast('备份已上传到 GitHub Release');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _restore() async {
    if (_busy || _repository == null) return;
    setState(() => _busy = true);
    try {
      final versions = await _service.listBackups();
      if (!mounted) return;
      setState(() => _busy = false);
      if (versions.isEmpty) {
        _toast('GitHub Release 里还没有梨课程备份');
        return;
      }
      final version = await showModalBottomSheet<GitHubBackupVersion>(
        context: context,
        showDragHandle: true,
        builder: (_) => _ReleaseVersionPicker(versions: versions),
      );
      if (version == null || !mounted) return;
      final policy = await showModalBottomSheet<BackupRestorePolicy>(
        context: context,
        showDragHandle: true,
        builder: (_) => _ReleaseRestorePolicySheet(version: version),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除 GitHub 授权'),
        content: const Text(
          '会清除本机保存的 GitHub 登录、刷新令牌和已选仓库。'
          'GitHub 上已有的备份不会被删除，下次使用时需要重新授权并选择仓库。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _service.disconnect();
    if (!mounted) return;
    setState(() {
      _user = null;
      _repository = null;
      _installationUri = null;
      _error = null;
      _waitingForOAuth = false;
    });
    _toast('已清除 GitHub 授权，云端备份未删除');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _describe(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  @override
  void dispose() {
    unawaited(_oauthSubscription?.cancel());
    _oauth.dispose();
    super.dispose();
  }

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
                Icons.inventory_2_outlined,
                color: AppColors.primaryDeep,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'GitHub Releases',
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
                  onPressed: _busy ? null : () => unawaited(_loadAccount()),
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
              if (connected)
                PopupMenuButton<String>(
                  tooltip: 'GitHub 备份设置',
                  onSelected: (value) {
                    if (value == 'repository') {
                      unawaited(_chooseRepository());
                    } else if (value == 'permissions') {
                      unawaited(_openAppPermissions());
                    } else if (value == 'disconnect') {
                      unawaited(_disconnect());
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'repository', child: Text('更换备份仓库')),
                    PopupMenuItem(
                      value: 'permissions',
                      child: Text('检查 GitHub App 权限'),
                    ),
                    PopupMenuItem(
                      value: 'disconnect',
                      child: Text('清除 GitHub 授权'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!_supported)
            Text(
              'GitHub Releases 备份目前仅支持 Android 与 iOS。',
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
            _GitHubAccountSummary(user: _user!, repository: _repository)
          else
            Text(
              _service.isConfigured
                  ? '浏览器授权完成后自动返回梨课程，完整备份保存到你选择的私有仓库 Release。'
                  : 'GitHub 授权网关尚未配置。',
              style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
            ),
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
          if (_installationUri != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => unawaited(_openInstallation(_installationUri)),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: const Text('安装 GitHub App'),
            ),
          ],
          const SizedBox(height: 12),
          if (_supported && connected && _repository == null)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : () => unawaited(_chooseRepository()),
                icon: const Icon(Icons.folder_outlined, size: 18),
                label: const Text('选择私有备份仓库'),
              ),
            )
          else if (_supported && connected)
            Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => unawaited(_upload()),
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: const Text('上传完整备份'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => unawaited(_restore()),
                    icon: const Icon(Icons.cloud_download_outlined, size: 18),
                    label: const Text('从 Release 恢复'),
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
                label: Text(
                  _waitingForOAuth ? '重新打开 GitHub 授权' : '使用浏览器连接 GitHub',
                ),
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

class _GitHubAccountSummary extends StatelessWidget {
  const _GitHubAccountSummary({required this.user, required this.repository});

  final GitHubBackupUser user;
  final GitHubBackupRepository? repository;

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
              const SizedBox(height: 2),
              Text(
                repository == null
                    ? '尚未选择私有备份仓库'
                    : '${repository!.fullName}  私有仓库',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: secondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _RepositoryAction { select, create, install }

class _RepositoryChoice {
  const _RepositoryChoice.select(this.repository)
    : action = _RepositoryAction.select;

  const _RepositoryChoice.create()
    : action = _RepositoryAction.create,
      repository = null;

  const _RepositoryChoice.install()
    : action = _RepositoryAction.install,
      repository = null;

  final _RepositoryAction action;
  final GitHubBackupRepository? repository;
}

class _RepositoryPicker extends StatelessWidget {
  const _RepositoryPicker({
    required this.repositories,
    required this.selectedId,
    required this.canInstall,
  });

  final List<GitHubBackupRepository> repositories;
  final int? selectedId;
  final bool canInstall;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text(
              '选择私有备份仓库',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '梨课程会在这个仓库中创建 Release，不会写入默认分支。',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: AppColors.primaryDeep.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                leading: const Icon(Icons.add_box_outlined),
                title: const Text('创建私有备份仓库'),
                subtitle: const Text('默认名称 likecheng-backup，并自动初始化 README'),
                onTap: () =>
                    Navigator.of(context).pop(const _RepositoryChoice.create()),
              ),
            ),
            if (canInstall)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppColors.cardSoft(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListTile(
                  leading: const Icon(Icons.open_in_new_rounded),
                  title: const Text('安装 GitHub App'),
                  subtitle: const Text('把梨课程安装到已有私有仓库'),
                  onTap: () => Navigator.of(
                    context,
                  ).pop(const _RepositoryChoice.install()),
                ),
              ),
            if (repositories.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '当前没有 App 可访问的私有仓库。',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ),
            for (final repository in repositories)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppColors.cardSoft(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListTile(
                  leading: Icon(
                    repository.id == selectedId
                        ? Icons.radio_button_checked_rounded
                        : Icons.lock_outline_rounded,
                  ),
                  title: Text(repository.fullName),
                  subtitle: const Text('私有仓库'),
                  onTap: () => Navigator.of(
                    context,
                  ).pop(_RepositoryChoice.select(repository)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReleaseVersionPicker extends StatelessWidget {
  const _ReleaseVersionPicker({required this.versions});

  final List<GitHubBackupVersion> versions;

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
              '选择 Release 版本',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 16),
            for (final version in versions)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppColors.cardSoft(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(
                    version.fileName,
                    maxLines: 3,
                    softWrap: true,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${_formatReleaseTime(version.createdAt)}'
                    '  ${_formatReleaseBytes(version.size)}'
                    '${version.passwordProtected ? '  有口令' : '  无口令'}',
                    maxLines: 3,
                    softWrap: true,
                  ),
                  isThreeLine: true,
                  onTap: () => Navigator.of(context).pop(version),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReleaseRestorePolicySheet extends StatefulWidget {
  const _ReleaseRestorePolicySheet({required this.version});

  final GitHubBackupVersion version;

  @override
  State<_ReleaseRestorePolicySheet> createState() =>
      _ReleaseRestorePolicySheetState();
}

class _ReleaseRestorePolicySheetState
    extends State<_ReleaseRestorePolicySheet> {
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
              '${_formatReleaseTime(widget.version.createdAt)}'
              '${widget.version.passwordProtected ? '  有口令' : '  无口令'}',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 14),
            _ReleasePolicyOption(
              selected: _policy == BackupRestorePolicy.overwrite,
              title: '覆盖本机数据',
              description: '备份中的设置和内容覆盖本机同名项目。',
              onTap: () =>
                  setState(() => _policy = BackupRestorePolicy.overwrite),
            ),
            const SizedBox(height: 8),
            _ReleasePolicyOption(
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

class _ReleasePolicyOption extends StatelessWidget {
  const _ReleasePolicyOption({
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

String _formatReleaseTime(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

String _formatReleaseBytes(int bytes) {
  if (bytes <= 0) return '大小未知';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
