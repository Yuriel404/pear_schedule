import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/baidu_netdisk_service.dart';
import '../services/baidu_oauth_link_service.dart';
import '../services/backup_service.dart';

class BaiduCloudBackupCard extends StatefulWidget {
  const BaiduCloudBackupCard({
    super.key,
    required this.createBackup,
    required this.onRestoreBackup,
    this.service,
  });

  /// 由备份页校验口令并生成与本地导出一致的加密包。
  final Future<({Uint8List bytes, String name, bool passwordProtected})?>
  Function()
  createBackup;

  /// 云端备份下载完成后，由备份页询问口令并立即按选定策略恢复。
  final Future<void> Function(
    Uint8List bytes,
    String name,
    BackupRestorePolicy policy,
    bool restoreBackground,
  )
  onRestoreBackup;

  final BaiduNetdiskService? service;

  @override
  State<BaiduCloudBackupCard> createState() => _BaiduCloudBackupCardState();
}

class _BaiduCloudBackupCardState extends State<BaiduCloudBackupCard> {
  late final BaiduNetdiskService _service =
      widget.service ?? BaiduNetdiskService();
  late final BaiduOAuthLinkService _oauth = BaiduOAuthLinkService();

  StreamSubscription<Uri>? _oauthSubscription;
  String? _gatewayUrl;
  BaiduNetdiskAccount? _account;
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
    final gateway = await _service.savedGatewayUrl();
    if (!mounted) return;
    setState(() => _gatewayUrl = gateway);
    if (gateway != null && await _service.hasSavedAuthorization()) {
      await _loadAccount();
    } else if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadAccount() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final account = await _service.fetchAccount();
      if (!mounted) return;
      setState(() {
        _account = account;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _account = null;
        _loading = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _connect() async {
    final gateway = _gatewayUrl;
    if (gateway == null || gateway.isEmpty) {
      setState(() => _error = '百度网盘云备份服务尚未配置');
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
        throw const BaiduNetdiskException('没有找到可用的浏览器');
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
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.completeAuthorization(uri);
      if (!mounted) return;
      _waitingForOAuth = false;
      setState(() => _busy = false);
      await _loadAccount();
      if (mounted) _toast('百度网盘已连接');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _waitingForOAuth = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _upload() async {
    if (_busy) return;
    final dependencies = AppScope.of(context);
    final settings = dependencies.backgroundSettings;
    final studentId = dependencies.login.savedUsername ?? '';
    final studentName = dependencies.schedule.studentName ?? '';
    var appVersion = '';
    try {
      appVersion = await dependencies.about.localVersion();
    } catch (_) {}
    setState(() => _busy = true);
    try {
      final backup = await widget.createBackup();
      if (backup == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await _service.uploadBackup(bytes: backup.bytes, fileName: backup.name);
      final background = settings.scheduleBackgroundBytes;
      String? backgroundFileName;
      if (background != null) {
        backgroundFileName = _backgroundFileName(background);
        await _service.uploadBackground(
          bytes: background,
          fileName: backgroundFileName,
        );
      }
      try {
        await _service.uploadBackupMetadata(
          backupFileName: backup.name,
          metadata: {
            'student_name': studentName,
            'student_id': studentId,
            'app_version': appVersion,
            'created_at': DateTime.now().toIso8601String(),
            'has_background': backgroundFileName != null,
            'background_file': backgroundFileName ?? '',
            'password_protected': backup.passwordProtected,
            'baidu_name': _account?.name ?? '',
            'baidu_uk': _account?.uk ?? 0,
          },
        );
      } catch (_) {
        // 元数据只影响列表展示，不能因此丢掉已经上传成功的备份本体。
      }
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(background == null ? '备份已上传到百度网盘' : '备份与独立背景图已上传');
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
      final catalog = await _service.listRestoreCatalog();
      if (!mounted) return;
      setState(() => _busy = false);
      if (catalog.versions.isEmpty) {
        _toast('百度网盘里还没有梨课程备份');
        return;
      }
      final version = await showModalBottomSheet<BaiduBackupVersion>(
        context: context,
        showDragHandle: true,
        builder: (_) => _CloudRestorePicker(catalog: catalog),
      );
      if (version == null || !mounted) return;
      final options = await showModalBottomSheet<_CloudRestoreOptions>(
        context: context,
        showDragHandle: true,
        builder: (_) => _RestorePolicySheet(version: version),
      );
      if (options == null || !mounted) return;
      setState(() => _busy = true);
      final bytes = await _service.downloadFile(version.file);
      if (!mounted) return;
      await widget.onRestoreBackup(
        bytes,
        version.file.name,
        options.policy,
        options.restoreBackground,
      );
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
      _account = null;
      _error = null;
      _waitingForOAuth = false;
    });
    _toast('已断开百度网盘');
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
    final connected = _account != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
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
                Icons.cloud_outlined,
                color: AppColors.primaryDeep,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '百度网盘备份',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
              if (_supported && connected)
                PopupMenuButton<String>(
                  tooltip: '云备份设置',
                  onSelected: (value) {
                    if (value == 'disconnect') {
                      unawaited(_disconnect());
                    }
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
              '百度网盘备份目前仅支持 Android 与 iOS。',
              style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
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
                  '正在检查网盘连接…',
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
              ],
            )
          else ...[
            if (connected)
              _BaiduAccountSummary(account: _account!)
            else
              Text(
                '将备份和独立背景图保存到百度网盘应用目录。',
                style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
              ),
            if (connected) ...[
              const SizedBox(height: 3),
              Text(
                '每次上传都会保留为新版本，可从云端选择任意版本恢复。',
                style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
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
            if (connected)
              Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => unawaited(_upload()),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: const Text('上传当前备份'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => unawaited(_restore()),
                      icon: const Icon(Icons.cloud_download_outlined, size: 18),
                      label: const Text('选择云端版本恢复'),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _busy ? null : () => unawaited(_loadAccount()),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('刷新网盘信息'),
                    ),
                  ),
                ],
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => unawaited(_connect()),
                  icon: const Icon(Icons.cloud_outlined, size: 18),
                  label: Text(_waitingForOAuth ? '重新打开授权' : '百度网盘'),
                ),
              ),
            if (_busy) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(minHeight: 2),
            ],
          ],
        ],
      ),
    );
  }

  static String _backgroundFileName(Uint8List bytes) {
    var extension = 'jpg';
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      extension = 'png';
    } else if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      extension = 'webp';
    }
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return 'LiKeCheng-background-$stamp.$extension';
  }
}

class _BaiduAccountSummary extends StatelessWidget {
  const _BaiduAccountSummary({required this.account});

  final BaiduNetdiskAccount account;

  String get _vipLabel => switch (account.vipType) {
    2 => '超级会员',
    1 => '会员',
    _ => '普通用户',
  };

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipOval(
          child: SizedBox(
            width: 38,
            height: 38,
            child: account.avatarUrl.isEmpty
                ? const ColoredBox(
                    color: Color(0xFFE8EAF0),
                    child: Icon(Icons.person_outline_rounded, size: 21),
                  )
                : Image.network(
                    account.avatarUrl,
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
                account.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 2),
              SelectionArea(
                child: Text(
                  '网盘 ID ${account.uk > 0 ? account.uk : '未知'} · $_vipLabel',
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '已用 ${_formatCloudBytes(account.usedBytes)} / '
                '${_formatCloudBytes(account.totalBytes)}',
                style: TextStyle(fontSize: 11.5, color: secondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CloudRestorePicker extends StatelessWidget {
  const _CloudRestorePicker({required this.catalog});

  final BaiduRestoreCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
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
              '选择备份版本',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '先确认姓名、学号和时间，再决定如何恢复。',
              style: TextStyle(fontSize: 12, color: secondary),
            ),
            if (catalog.versions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                '备份版本',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: secondary,
                ),
              ),
              const SizedBox(height: 6),
              for (final version in catalog.versions)
                _BackupVersionTile(version: version),
            ],
          ],
        ),
      ),
    );
  }
}

class _BackupVersionTile extends StatelessWidget {
  const _BackupVersionTile({required this.version});

  final BaiduBackupVersion version;

  @override
  Widget build(BuildContext context) {
    final metadata = version.metadata;
    final studentName = metadata?.studentName.trim() ?? '';
    final studentId = metadata?.studentId.trim() ?? '';
    final owner = [
      studentName.isEmpty ? '未知用户' : studentName,
      if (studentId.isNotEmpty) '（$studentId）',
    ].join();
    final appVersion = metadata?.appVersion.trim() ?? '';
    final baiduName = metadata?.baiduName.trim() ?? '';
    final baiduUk = metadata?.baiduUk ?? 0;
    final background = version.background;
    final createdAt = metadata != null && metadata.createdAt.year > 1970
        ? metadata.createdAt
        : version.file.modifiedAt;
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
          version.file.name,
          maxLines: 3,
          softWrap: true,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            '$owner\n${_formatCloudTime(createdAt)}'
            '${appVersion.isEmpty ? '' : ' · v$appVersion'}'
            '${background == null ? '' : ' · 含背景图 ${_formatCloudBytes(background.size)}'}'
            '${metadata == null
                ? ''
                : metadata.passwordProtected
                ? ' · 有口令'
                : ' · 无口令'}'
            '${baiduUk > 0 ? '\n百度网盘 ${baiduName.isEmpty ? '用户' : baiduName} · ID $baiduUk' : ''}',
            maxLines: 4,
            softWrap: true,
          ),
        ),
        isThreeLine: true,
        onTap: () => Navigator.of(context).pop(version),
      ),
    );
  }
}

class _RestorePolicySheet extends StatefulWidget {
  const _RestorePolicySheet({required this.version});

  final BaiduBackupVersion version;

  @override
  State<_RestorePolicySheet> createState() => _RestorePolicySheetState();
}

class _CloudRestoreOptions {
  const _CloudRestoreOptions({
    required this.policy,
    required this.restoreBackground,
  });

  final BackupRestorePolicy policy;
  final bool restoreBackground;
}

class _RestorePolicySheetState extends State<_RestorePolicySheet> {
  BackupRestorePolicy? _policy;
  bool _restoreBackground = true;

  @override
  Widget build(BuildContext context) {
    final metadata = widget.version.metadata;
    final studentName = metadata?.studentName.trim() ?? '';
    final studentId = metadata?.studentId.trim() ?? '';
    final baiduName = metadata?.baiduName.trim() ?? '';
    final baiduUk = metadata?.baiduUk ?? 0;
    final secondary = AppColors.textSecondary(context);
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
              '${studentName.isEmpty ? '未知用户' : studentName}'
              '${studentId.isEmpty ? '' : '（$studentId）'}\n'
              '${_formatCloudTime(widget.version.file.modifiedAt)}'
              '${metadata == null
                  ? ''
                  : metadata.passwordProtected
                  ? ' · 有口令'
                  : ' · 无口令'}'
              '${baiduUk > 0 ? '\n百度网盘 ${baiduName.isEmpty ? '用户' : baiduName} · ID $baiduUk' : ''}',
              style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
            ),
            const SizedBox(height: 14),
            _RestorePolicyOption(
              selected: _policy == BackupRestorePolicy.overwrite,
              icon: Icons.sync_alt_rounded,
              title: '覆盖本机数据',
              description: '备份中的设置和内容会覆盖本机同名项目，未涉及的数据保留。',
              onTap: () =>
                  setState(() => _policy = BackupRestorePolicy.overwrite),
            ),
            const SizedBox(height: 8),
            _RestorePolicyOption(
              selected: _policy == BackupRestorePolicy.keepExisting,
              icon: Icons.playlist_add_check_rounded,
              title: '仅补齐缺失项',
              description: '本机已有的设置和内容保持不变，只写入当前没有的项目。',
              onTap: () =>
                  setState(() => _policy = BackupRestorePolicy.keepExisting),
            ),
            if (widget.version.background != null) ...[
              const SizedBox(height: 8),
              Material(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  children: [
                    if (widget.version.background!.thumbnailUrl.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            widget.version.background!.thumbnailUrl,
                            width: double.infinity,
                            height: 112,
                            fit: BoxFit.cover,
                            cacheWidth: 480,
                            headers: const {'User-Agent': 'pan.baidu.com'},
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: AppColors.card(context),
                              child: const SizedBox(
                                height: 112,
                                child: Center(
                                  child: Icon(Icons.broken_image_outlined),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    CheckboxListTile(
                      value: _restoreBackground,
                      onChanged: (value) {
                        setState(() => _restoreBackground = value ?? false);
                      },
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        '同时恢复背景图',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        '${_formatCloudBytes(widget.version.background!.size)}'
                        ' · 位置、缩放和旋转会随备份一起恢复',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _policy == null
                    ? null
                    : () => Navigator.of(context).pop(
                        _CloudRestoreOptions(
                          policy: _policy!,
                          restoreBackground:
                              widget.version.background != null &&
                              _restoreBackground,
                        ),
                      ),
                child: const Text('继续恢复'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestorePolicyOption extends StatelessWidget {
  const _RestorePolicyOption({
    required this.selected,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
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
              Icon(icon, size: 19, color: AppColors.primaryDeep),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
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

String _formatCloudBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value >= 10 || unit == 0 ? 0 : 1)} '
      '${units[unit]}';
}

String _formatCloudTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}
