import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/baidu_netdisk_service.dart';
import '../services/baidu_oauth_link_service.dart';

class BaiduCloudBackupCard extends StatefulWidget {
  const BaiduCloudBackupCard({
    super.key,
    required this.createBackup,
    required this.onDownloaded,
    this.service,
  });

  /// 由备份页校验口令并生成与本地导出一致的加密包。
  final Future<({Uint8List bytes, String name})?> Function() createBackup;

  /// 云端文件下载完成后，交回备份页填入“从备份恢复”区域。
  final void Function(Uint8List bytes, String name) onDownloaded;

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
    final settings = AppScope.of(context).backgroundSettings;
    setState(() => _busy = true);
    try {
      final backup = await widget.createBackup();
      if (backup == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await _service.uploadBackup(bytes: backup.bytes, fileName: backup.name);
      final background = settings.scheduleBackgroundBytes;
      if (background != null) {
        await _service.uploadBackground(
          bytes: background,
          fileName: _backgroundFileName(background),
        );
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
    final settings = AppScope.of(context).backgroundSettings;
    setState(() => _busy = true);
    try {
      final files = await _service.listCloudFiles();
      if (!mounted) return;
      setState(() => _busy = false);
      if (files.isEmpty) {
        _toast('百度网盘里还没有梨课程备份');
        return;
      }
      final selected = await showModalBottomSheet<BaiduCloudFile>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: Text(
                    '选择云端文件',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(sheetContext),
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                    itemCount: files.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: AppColors.divider(sheetContext),
                    ),
                    itemBuilder: (_, index) {
                      final item = files[index];
                      return ListTile(
                        leading: Icon(
                          item.type == BaiduCloudFileType.background
                              ? Icons.image_outlined
                              : Icons.cloud_download_outlined,
                        ),
                        title: Text(
                          item.name,
                          maxLines: 3,
                          softWrap: true,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${item.type == BaiduCloudFileType.background ? '背景图 · ' : ''}'
                          '${_formatBytes(item.size)} · '
                          '${_formatTime(item.modifiedAt)}',
                        ),
                        onTap: () => Navigator.of(sheetContext).pop(item),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;
      setState(() => _busy = true);
      final bytes = await _service.downloadFile(selected);
      if (!mounted) return;
      if (selected.type == BaiduCloudFileType.background) {
        await settings.setScheduleBackgroundBytes(bytes);
        if (!mounted) return;
        setState(() => _busy = false);
        _toast('背景图已恢复');
      } else {
        widget.onDownloaded(bytes, selected.name);
        setState(() => _busy = false);
        _toast('已下载，可在下方输入口令或直接恢复');
      }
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
            Text(
              connected
                  ? '${_account!.name} · 已用 '
                        '${_formatBytes(_account!.usedBytes)} / '
                        '${_formatBytes(_account!.totalBytes)}'
                  : '将备份和独立背景图保存到百度网盘应用目录。',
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

  static String _formatBytes(int bytes) {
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

  static String _formatTime(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}';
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
