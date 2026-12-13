import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../services/backup_service.dart';
import '../services/webdav_backup_service.dart';
import '../widgets/cloud_backup_restore_sheet.dart';
import '../widgets/app_toast.dart';

/// WebDAV 云端备份卡片。
///
/// 和前两张卡（百度网盘、GitHub）不同的是，WebDAV 没有 OAuth 也没有服务端
/// 中转：地址、账号、密码都由用户自己填，客户端直接对网盘发标准 WebDAV 请求。
/// 所以这里的「连接」就是一次 PROPFIND，成功即视为可用。
class WebDavBackupCard extends StatefulWidget {
  const WebDavBackupCard({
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
  final WebDavBackupService? service;

  @override
  State<WebDavBackupCard> createState() => _WebDavBackupCardState();
}

class _WebDavBackupCardState extends State<WebDavBackupCard> {
  late final WebDavBackupService _service =
      widget.service ?? WebDavBackupService();

  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();

  WebDavConfig? _config;
  List<WebDavBackupEntry> _entries = const [];
  bool _busy = false;
  bool _editing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final config = await _service.loadConfig();
    if (!mounted) return;
    if (config == null) {
      setState(() => _editing = true);
      return;
    }
    _url.text = config.directoryUrl;
    _username.text = config.username;
    _password.text = config.password;
    setState(() => _config = config);
    await _refresh(quiet: true);
  }

  /// [quiet] 用于进页面时的自动刷新：失败只记在卡片里，不弹提示打扰。
  Future<void> _refresh({bool quiet = false}) async {
    final config = _config;
    if (config == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final entries = await _service.listBackups(config);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
      if (!quiet) _toast(_describe(error));
    }
  }

  Future<void> _connect() async {
    final url = _url.text.trim();
    if (url.isEmpty) {
      setState(() => _error = '请填写服务器目录地址');
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      setState(() => _error = '地址要以 http:// 或 https:// 开头');
      return;
    }
    final config = WebDavConfig(
      directoryUrl: url,
      username: _username.text.trim(),
      password: _password.text,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final entries = await _service.listBackups(config);
      await _service.saveConfig(config);
      if (!mounted) return;
      setState(() {
        _config = config;
        _entries = entries;
        _busy = false;
        _editing = false;
      });
      _toast('已连接，目录里有 ${entries.length} 份备份');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
    }
  }

  Future<void> _upload() async {
    final config = _config;
    if (config == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.createBackup();
      if (result == null || !mounted) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await _service.upload(config, result.name, result.bytes);
      if (!mounted) return;
      final entries = await _service.listBackups(config);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _busy = false;
      });
      _toast('已上传 ${result.name}');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
      _toast('上传失败：${_describe(error)}');
    }
  }

  Future<void> _restore(WebDavBackupEntry entry) async {
    final config = _config;
    if (config == null || _busy) return;
    final createdAt = entry.modified ?? DateTime.now();
    final options = await showModalBottomSheet<CloudBackupRestoreOptions>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CloudBackupRestoreSheet(
        fileName: entry.name,
        createdAt: createdAt,
        fileSizeBytes: entry.size > 0 ? entry.size : null,
        allowBackgroundRestore: true,
      ),
    );
    if (options == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await _service.download(config, entry);
      if (!mounted) return;
      // 下载完把忙碌态先放开：restore 自己会弹口令框和结果框，
      // 卡片上一直转圈会让人以为还卡在上传。
      setState(() => _busy = false);
      await widget.onRestoreBackup(
        bytes,
        entry.name,
        options.policy,
        options.restoreBackground,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
      _toast('恢复失败：${_describe(error)}');
    }
  }

  Future<void> _delete(WebDavBackupEntry entry) async {
    final config = _config;
    if (config == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除云端备份'),
        content: Text(
          '确定删除「${entry.name}」吗？删除后只能重新上传，无法在本机找回。',
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.delete(config, entry);
      if (!mounted) return;
      final entries = await _service.listBackups(config);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _busy = false;
      });
      _toast('已删除');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _describe(error);
      });
      _toast('删除失败：${_describe(error)}');
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('停止使用这个网盘'),
        content: const Text(
          '只会清除本机保存的地址和账号密码，网盘里已有的备份不会删除。',
          style: TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('停止使用'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _service.clearConfig();
    if (!mounted) return;
    setState(() {
      _config = null;
      _entries = const [];
      _editing = true;
      _error = null;
      _url.clear();
      _username.clear();
      _password.clear();
    });
  }

  String _describe(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  /// 按钮里的文字样式。
  ///
  /// **不能**直接传 `const TextStyle(fontSize: x)`：这样构造出来的是
  /// `inherit: true`，而主题里的 `labelLarge` 是 `inherit: false`。按钮在
  /// 启用/禁用之间切换时，`AnimatedDefaultTextStyle` 要对两种样式做插值，
  /// 就会撞上 `Failed to interpolate TextStyles with different inherit values`
  /// ——debug 下 Flutter 直接把按钮换成红色错误块（肉眼看到的就是一个红色警示框）。
  /// 从主题派生能保住字体族、字重、字距，只覆盖字号。
  TextStyle? _buttonTextStyle(BuildContext context, double fontSize) =>
      Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: fontSize);

  void _toast(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final textPrimary = AppColors.textPrimary(context);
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
                Icons.cloud_queue_rounded,
                size: 18,
                color: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 6),
              Text(
                'WebDAV 网盘',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const Spacer(),
              if (_busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '把备份存进你自己的网盘目录。坚果云、Nextcloud、群晖、alist 这类'
            '支持 WebDAV 的服务都能用。',
            style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
          ),
          const SizedBox(height: 12),
          if (_config == null || _editing)
            _buildForm(context)
          else
            _buildConnected(context),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: '服务器目录',
            hintText: 'https://dav.jianguoyun.com/dav/梨课程备份/',
            helperText: '填到存放备份的文件夹为止，末尾斜杠可省略',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _username,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: '用户名',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _password,
          obscureText: true,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: '密码',
            helperText: '建议用网盘提供的「应用密码」，而不是登录密码',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton(
              onPressed: _busy ? null : () => unawaited(_connect()),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentButtonSurface(context),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
              ),
              child: const Text('保存并连接'),
            ),
            if (_config != null) ...[
              const SizedBox(width: 10),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() => _editing = false),
                child: const Text('取消'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '地址和密码只存在本机，不会上传到任何服务器。',
          style: TextStyle(fontSize: 11, height: 1.4, color: secondary),
        ),
      ],
    );
  }

  Widget _buildConnected(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final textPrimary = AppColors.textPrimary(context);
    final url = _config?.normalizedUrl ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 15,
              color: AppColors.success(context),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: secondary),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: secondary,
                textStyle: _buttonTextStyle(context, 11.5),
              ),
              onPressed: _busy ? null : _disconnect,
              child: const Text('更换'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => unawaited(_upload()),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentButtonSurface(context),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                textStyle: _buttonTextStyle(context, 12.5),
              ),
              icon: const Icon(Icons.cloud_upload_outlined, size: 17),
              label: const Text('上传当前备份'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => unawaited(_refresh()),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.accentDeep(context),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                textStyle: _buttonTextStyle(context, 12.5),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('刷新'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_entries.isEmpty)
          Text(
            _busy ? '正在读取目录…' : '这个目录里还没有备份',
            style: TextStyle(fontSize: 11.5, color: secondary),
          )
        else ...[
          Text(
            '云端备份',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          for (final entry in _entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: _busy ? null : () => unawaited(_restore(entry)),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (entry.sizeLabel.isNotEmpty) entry.sizeLabel,
                                if (entry.modified != null)
                                  _formatTime(entry.modified!),
                              ].join('  '),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '恢复这份备份',
                    onPressed: _busy ? null : () => unawaited(_restore(entry)),
                    constraints: const BoxConstraints.tightFor(
                      width: 34,
                      height: 34,
                    ),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.restore_rounded,
                      size: 18,
                      color: AppColors.accentDeep(context),
                    ),
                  ),
                  IconButton(
                    tooltip: '删除这份备份',
                    onPressed: _busy ? null : () => unawaited(_delete(entry)),
                    constraints: const BoxConstraints.tightFor(
                      width: 34,
                      height: 34,
                    ),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: secondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  String _formatTime(DateTime time) {
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}
