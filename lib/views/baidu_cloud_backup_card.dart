import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/baidu_netdisk_service.dart';
import '../services/baidu_oauth_link_service.dart';
import '../services/backup_service.dart';
import '../widgets/cloud_backup_restore_sheet.dart';

class BaiduCloudBackupCard extends StatefulWidget {
  const BaiduCloudBackupCard({
    super.key,
    required this.createBackup,
    required this.onRestoreBackup,
    this.createBackupWithoutBackground,
    this.service,
    this.enabled = true,
  });

  /// 由备份页校验口令并生成与本地导出一致的加密包。
  final Future<({Uint8List bytes, String name, bool passwordProtected})?>
  Function()
  createBackup;

  /// 百度渠道会把背景图单独上传，主备份因此不再重复携带背景图字节。
  final Future<({Uint8List bytes, String name, bool passwordProtected})?>
  Function()?
  createBackupWithoutBackground;

  /// 云端备份下载完成后，由备份页询问口令并立即按选定策略恢复。
  final Future<void> Function(
    Uint8List bytes,
    String name,
    BackupRestorePolicy policy,
    bool restoreBackground,
  )
  onRestoreBackup;

  final BaiduNetdiskService? service;

  /// 云端功能开关：关闭时整卡置灰、不可操作，仅提示功能即将开放。
  ///
  /// 默认 true 是为了让单测 / 直接实例化的调用方保持原行为；
  /// 正式页面由备份页按云端功能开关显式传入。
  final bool enabled;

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
  bool _bootstrapped = false;
  String? _progressLabel;
  double? _progress;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    // 功能开关未放开时完全不初始化 OAuth / 网关，避免审核期产生无谓的连接。
    if (!_supported || !widget.enabled) {
      _loading = false;
      return;
    }
    unawaited(_bootstrap());
  }

  @override
  void didUpdateWidget(covariant BaiduCloudBackupCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 开关由云端异步拉取，可能在本卡片已挂载后才从关变开；此时补做初始化，
    // 否则用户会看到一张永远停在「即将开放」的卡片。
    if (!oldWidget.enabled && widget.enabled && _supported && !_bootstrapped) {
      _loading = true;
      unawaited(_bootstrap());
    }
  }

  Future<void> _bootstrap() async {
    _bootstrapped = true;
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
    var appVersion = '';
    try {
      appVersion = await dependencies.about.localVersion();
    } catch (_) {}
    setState(() {
      _busy = true;
      _progressLabel = '正在生成加密备份…';
      _progress = null;
    });
    try {
      final backup =
          await (widget.createBackupWithoutBackground ?? widget.createBackup)();
      if (backup == null) {
        if (mounted) {
          setState(() {
            _busy = false;
            _progressLabel = null;
          });
        }
        return;
      }
      _setProgress('正在上传完整备份', 0);
      await _service.uploadBackup(
        bytes: backup.bytes,
        fileName: backup.name,
        onProgress: (progress) {
          _setProgress(
            progress.label,
            progress.fraction?.clamp(0, 0.76).toDouble(),
          );
        },
      );
      final background = settings.scheduleBackgroundBytes;
      String? backgroundFileName;
      if (background != null) {
        backgroundFileName = _backgroundFileName(background);
        _setProgress('正在上传独立背景图', 0.78);
        await _service.uploadBackground(
          bytes: background,
          fileName: backgroundFileName,
          onProgress: (progress) {
            final fraction = progress.fraction;
            _setProgress(
              '背景图：${progress.label}',
              fraction == null
                  ? null
                  : 0.78 + fraction.clamp(0, 1).toDouble() * 0.18,
            );
          },
        );
      }
      try {
        _setProgress('正在写入备份版本信息', 0.98);
        await _service.uploadBackupMetadata(
          backupFileName: backup.name,
          metadata: buildBaiduBackupMetadata(
            appVersion: appVersion,
            createdAt: DateTime.now(),
            hasBackground: backgroundFileName != null,
            passwordProtected: backup.passwordProtected,
            backgroundFile: backgroundFileName ?? '',
          ),
        );
      } catch (_) {
        // 元数据只影响列表展示，不能因此丢掉已经上传成功的备份本体。
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressLabel = null;
        _progress = null;
      });
      _toast(background == null ? '备份已上传到百度网盘' : '备份与独立背景图已上传');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressLabel = null;
        _progress = null;
        _error = _describe(error);
      });
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _progressLabel = '正在读取云端备份列表…';
      _progress = null;
    });
    try {
      final catalog = await _service.listRestoreCatalog();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressLabel = null;
      });
      if (catalog.versions.isEmpty) {
        _toast('百度网盘里还没有梨课程备份');
        return;
      }
      final items = [
        for (final version in catalog.versions) _baiduVersionItem(version),
      ];
      final version = await showModalBottomSheet<BaiduBackupVersion>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => CloudBackupVersionPicker<BaiduBackupVersion>(
          title: '选择备份版本',
          versions: items,
        ),
      );
      if (version == null || !mounted) return;
      final background = version.background;
      final options = await showModalBottomSheet<CloudBackupRestoreOptions>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => CloudBackupRestoreSheet(
          fileName: version.file.name,
          createdAt: _baiduBackupCreatedAt(version),
          passwordProtected: version.metadata?.passwordProtected,
          background: background == null
              ? null
              : CloudBackupBackgroundInfo(
                  sizeBytes: background.size,
                  thumbnailUrl: background.thumbnailUrl,
                  thumbnailHeaders: const {'User-Agent': 'pan.baidu.com'},
                ),
        ),
      );
      if (options == null || !mounted) return;
      setState(() {
        _busy = true;
        _progressLabel = '正在下载备份…';
      });
      final bytes = await _service.downloadFile(version.file);
      if (!mounted) return;
      await widget.onRestoreBackup(
        bytes,
        version.file.name,
        options.policy,
        options.restoreBackground,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressLabel = null;
        _progress = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressLabel = null;
        _progress = null;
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

  void _setProgress(String label, double? fraction) {
    if (!mounted) return;
    setState(() {
      _progressLabel = label;
      _progress = fraction;
    });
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
    // 云端开关关闭：整卡置灰、不可点击，只提示功能即将开放。
    if (!widget.enabled) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cloud_outlined,
                  color: AppColors.textSecondary(context),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '百度网盘备份',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.divider(context),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '即将开放',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '百度网盘备份正在审核中，暂时无法使用；审核通过后会自动开放。'
              '你仍可使用下方其他备份方式。',
              style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
            ),
          ],
        ),
      );
    }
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
              Icon(
                Icons.cloud_outlined,
                color: AppColors.accentDeep(context),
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
                IconButton(
                  tooltip: '刷新网盘信息',
                  onPressed: _busy ? null : () => unawaited(_loadAccount()),
                  icon: const Icon(Icons.refresh_rounded, size: 19),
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
                      label: const Text('从云端恢复'),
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
              if (_progressLabel != null) ...[
                Text(
                  _progressLabel!,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
                const SizedBox(height: 5),
              ],
              LinearProgressIndicator(value: _progress, minHeight: 2),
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
              Text(
                _vipLabel,
                style: TextStyle(fontSize: 11.5, color: secondary),
              ),
              const SizedBox(height: 2),
              Text(
                '已用 ${formatCloudBackupBytes(account.usedBytes)} / '
                '${formatCloudBackupBytes(account.totalBytes)}',
                style: TextStyle(fontSize: 11.5, color: secondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

CloudBackupVersionItem<BaiduBackupVersion> _baiduVersionItem(
  BaiduBackupVersion version,
) {
  final metadata = version.metadata;
  final appVersion = metadata?.appVersion.trim() ?? '';
  final background = version.background;
  return CloudBackupVersionItem<BaiduBackupVersion>(
    value: version,
    fileName: version.file.name,
    createdAt: _baiduBackupCreatedAt(version),
    passwordProtected: metadata?.passwordProtected,
    extraDetails: [
      if (appVersion.isNotEmpty) 'v$appVersion',
      if (background != null) '含背景图 ${formatCloudBackupBytes(background.size)}',
    ].join('  '),
    background: background == null
        ? null
        : CloudBackupBackgroundInfo(
            sizeBytes: background.size,
            thumbnailUrl: background.thumbnailUrl,
            thumbnailHeaders: const {'User-Agent': 'pan.baidu.com'},
          ),
  );
}

DateTime _baiduBackupCreatedAt(BaiduBackupVersion version) {
  final metadata = version.metadata;
  return metadata != null && metadata.createdAt.year > 1970
      ? metadata.createdAt
      : version.file.modifiedAt;
}
