import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../widgets/app_field.dart';
import '../app/app_scope.dart';
import '../models/remote_feature_flags.dart';
import '../services/backup_service.dart';
import '../services/dev_mode_service.dart';
import '../services/export_delivery.dart';
import '../services/external_link_service.dart';
import '../services/file_save_service.dart';
import '../widgets/cloud_backup_restore_sheet.dart';
import 'baidu_cloud_backup_card.dart';
import 'github_release_backup_card.dart';
import 'webdav_backup_card.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';

/// 备份与恢复：把本机数据打包加密成单文件，交给用户自己保存。
///
/// 只备份「重装后拿不回来」的东西；教务课表、成绩、考试都能重新拉取，
/// 账号密码不随备份流转。
class BackupPage extends StatefulWidget {
  const BackupPage({
    super.key,
    this.initialBytes,
    this.initialName,
    this.devMode,
  });

  /// 从系统「用梨课程打开」进入时直接带入的备份内容。
  final Uint8List? initialBytes;
  final String? initialName;

  /// 开发模式状态；为空时从 [AppScope] 取。测试直接注入以便脱离依赖树。
  final DevModeService? devMode;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final BackupService _service = BackupService();
  final _restorePassword = TextEditingController();

  Uint8List? _pickedBytes;
  String _pickedName = '';
  bool _busy = false;

  /// 云端下发的百度网盘开关原值。默认关闭（fail-closed），审核通过后
  /// 由 feature_flags.json 显式打开；读取失败也维持关闭。
  bool _cloudBaiduEnabled = false;

  /// 云端推广位配置。默认展示 + 内置文案 / 链接（fail-open），
  /// 云端下发 false 即隐藏，文案 / 链接也可在 JSON 里替换。
  RemoteFeatureFlags _cloudFlags = const RemoteFeatureFlags();

  /// 开发模式状态（长按「备份包含」标题可切换）。
  DevModeService? _devMode;

  /// 实际是否显示百度网盘入口：开发模式覆盖优先，未覆盖时跟随云端。
  bool get _baiduEnabled =>
      _devMode?.overrideFor(RemoteFeatureFlags.baiduNetdiskKey) ??
      _cloudBaiduEnabled;

  /// 推广位是否展示：同样支持开发模式覆盖。
  bool get _promoEnabled =>
      _devMode?.overrideFor(RemoteFeatureFlags.baiduPromoKey) ??
      _cloudFlags.baiduPromoEnabled;

  String get _promoText => _cloudFlags.baiduPromoText;
  String get _promoUrl => _cloudFlags.baiduPromoUrl;

  @override
  void initState() {
    super.initState();
    _devMode = widget.devMode ?? AppScope.maybeOf(context)?.devMode;
    _devMode?.addListener(_onDevModeChanged);
    // 开关是旁路信息：拿不到依赖或拉取失败都只是让入口保持关闭，
    // 不能影响备份页其余功能，因此用 maybeOf 并静默处理异常。
    // Web 端不渲染任何云端备份入口，也就不必再发这次 CDN 请求。
    if (!kIsWeb) unawaited(_loadCloudFlags());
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
    _devMode?.removeListener(_onDevModeChanged);
    _restorePassword.dispose();
    super.dispose();
  }

  void _toast(String message, {SnackBarAction? action}) =>
      AppToast.show(context, message, action: action);

  /// 读取云端开关原值（不含开发模式覆盖），供面板展示「云端：开启 / 关闭」。
  Future<void> _loadCloudFlags({bool force = false}) async {
    final flags = AppScope.maybeOf(context)?.featureFlags;
    if (flags == null) return;
    try {
      final value = await flags.loadCloud(force: force);
      if (!mounted) return;
      setState(() {
        _cloudBaiduEnabled = value.baiduNetdiskEnabled;
        _cloudFlags = value;
      });
    } catch (_) {
      // 开关只是旁路信息，读不到就维持关闭，不影响备份页其他功能。
    }
  }

  void _onDevModeChanged() {
    if (mounted) setState(() {});
  }

  /// 长按「备份包含」标题：打开开发模式面板，按功能覆盖云端开关。
  ///
  /// 面板列出所有受云端控制的功能，每项可选「跟随云端 / 开启 / 关闭」，
  /// 选择立即生效；状态只存内存，重启 App 后自动恢复。
  Future<void> _openDevModePanel() async {
    final devMode = _devMode;
    if (devMode == null) return;
    await showAppSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final override = devMode.overrideFor(
            RemoteFeatureFlags.baiduNetdiskKey,
          );
          final secondary = AppColors.textSecondary(context);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.developer_mode_rounded,
                      size: 20,
                      color: AppColors.accentDeep(context),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      '开发模式',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '直接覆盖云端功能开关，仅本次运行有效，重启 App 后自动恢复。',
                  style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '百度网盘备份',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '云端：${_cloudBaiduEnabled ? '开启' : '关闭'}',
                      style: TextStyle(fontSize: 11.5, color: secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SegmentedButton<_FlagChoice>(
                  key: const ValueKey('dev-mode-baidu'),
                  segments: const [
                    ButtonSegment(
                      value: _FlagChoice.followCloud,
                      label: Text('跟随云端'),
                    ),
                    ButtonSegment(
                      value: _FlagChoice.forceOn,
                      label: Text('开启'),
                    ),
                    ButtonSegment(
                      value: _FlagChoice.forceOff,
                      label: Text('关闭'),
                    ),
                  ],
                  selected: {_choiceOf(override)},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) {
                    devMode.setOverride(
                      RemoteFeatureFlags.baiduNetdiskKey,
                      switch (selection.single) {
                        _FlagChoice.followCloud => null,
                        _FlagChoice.forceOn => true,
                        _FlagChoice.forceOff => false,
                      },
                    );
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '百度网盘推广位',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '云端：${_cloudFlags.baiduPromoEnabled ? '开启' : '关闭'}',
                      style: TextStyle(fontSize: 11.5, color: secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SegmentedButton<_FlagChoice>(
                  key: const ValueKey('dev-mode-promo'),
                  segments: const [
                    ButtonSegment(
                      value: _FlagChoice.followCloud,
                      label: Text('跟随云端'),
                    ),
                    ButtonSegment(
                      value: _FlagChoice.forceOn,
                      label: Text('开启'),
                    ),
                    ButtonSegment(
                      value: _FlagChoice.forceOff,
                      label: Text('关闭'),
                    ),
                  ],
                  selected: {
                    _choiceOf(
                      devMode.overrideFor(RemoteFeatureFlags.baiduPromoKey),
                    ),
                  },
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) {
                    devMode.setOverride(
                      RemoteFeatureFlags.baiduPromoKey,
                      switch (selection.single) {
                        _FlagChoice.followCloud => null,
                        _FlagChoice.forceOn => true,
                        _FlagChoice.forceOff => false,
                      },
                    );
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('完成'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  _FlagChoice _choiceOf(bool? value) => switch (value) {
    null => _FlagChoice.followCloud,
    true => _FlagChoice.forceOn,
    false => _FlagChoice.forceOff,
  };

  Future<void> _export(ExportDelivery delivery) async {
    final choice = await _promptBackupPassword(cloud: false);
    if (choice == null || !mounted) return;
    final password = choice.password;
    setState(() => _busy = true);
    try {
      final result = await _service.export(password: password);
      if (!mounted) return;
      final name = BackupService.fileNameFor(DateTime.now());
      if (delivery == ExportDelivery.save) {
        final saved = await saveFileBytes(
          result.bytes,
          fileName: name,
          mimeType: BackupService.mimeType,
          dialogTitle: '保存备份文件',
        );
        if (!mounted) return;
        setState(() => _busy = false);
        _toast(
          saved.saved
              ? '${saved.message}\n已生成 ${result.report.entryCount} 项数据，'
                    '${(result.bytes.length / 1024).toStringAsFixed(1)} KB'
              : saved.message,
          action: saved.saved
              ? SnackBarAction(
                  label: '分享',
                  onPressed: () => unawaited(_shareBackup(result.bytes, name)),
                )
              : null,
        );
        return;
      }
      final shared = await _shareBackup(result.bytes, name);
      if (!mounted) return;
      setState(() => _busy = false);
      if (shared) {
        _toast(
          '已生成 ${result.report.entryCount} 项数据，'
          '${(result.bytes.length / 1024).toStringAsFixed(1)} KB',
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(
        '${delivery == ExportDelivery.save ? '保存' : '分享'}失败：'
        '${error.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  Future<bool> _shareBackup(Uint8List bytes, String name) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes, name: name, mimeType: BackupService.mimeType),
          ],
          fileNameOverrides: [name],
          // 浏览器里没有可用的分享目标时（桌面 Chrome / Edge），
          // 让 share_plus 退回「下载文件」，否则分享会什么都不发生。
          downloadFallbackEnabled: true,
        ),
      );
      return true;
    } catch (error) {
      if (mounted) {
        _toast('分享失败：${error.toString().replaceFirst('Exception: ', '')}');
      }
      return false;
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
    // 与云端备份共用同一套恢复面板：策略单选 + 背景图勾选项。
    // 本地文件没有云端元数据，按已知信息（文件名、体积）填充即可。
    final options = await showAppSheet<CloudBackupRestoreOptions>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CloudBackupRestoreSheet(
        fileName: _pickedName.isEmpty ? '本地备份文件' : _pickedName,
        createdAt: DateTime.now(),
        fileSizeBytes: bytes.length,
        allowBackgroundRestore: true,
        title: '从备份恢复',
      ),
    );
    if (options == null || !mounted) return;
    if (_restorePassword.text.isEmpty) {
      final proceed = await showAppDialog<bool>(
        context: context,
        title: '使用空口令恢复？',
        content: const Text(
          '如果这份备份没有设置口令，可以直接继续；'
          '如果创建时设置过口令，请返回填写。',
        ),
        actions: [
          AppDialogAction(
            label: '返回填写',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          AppDialogAction(
            label: '继续恢复',
            variant: AppDialogActionVariant.primary,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
      if (proceed != true || !mounted) return;
    }
    await _restoreBytes(
      bytes: bytes,
      password: _restorePassword.text,
      policy: options.policy,
      restoreBackground: options.restoreBackground,
    );
  }

  Future<String?> _promptRestorePassword(String name) async {
    final controller = TextEditingController(text: _restorePassword.text);
    final password = await showAppDialog<String>(
      context: context,
      title: '恢复备份',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, maxLines: 3, softWrap: true),
          const SizedBox(height: 12),
          AppTextField(
            controller: controller,
            obscureText: true,
            autofocus: true,
            labelText: '备份口令（未设置可留空）',
            helperText: '留空将按无口令方式恢复',
          ),
        ],
      ),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppDialogAction(
          label: '开始恢复',
          variant: AppDialogActionVariant.primary,
          onPressed: () => Navigator.of(context).pop(controller.text),
        ),
      ],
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
    return showAppDialog<void>(
      context: context,
      title: '恢复完成',
      content: Text(
        '${policy == BackupRestorePolicy.overwrite ? '覆盖恢复' : '仅补齐缺失项'}：'
        '写入 ${report.entryCount} 项'
        '${report.skippedCount > 0 ? '，跳过 ${report.skippedCount} 项现有数据' : ''}。\n\n'
        '${restoreBackground ? '背景图按备份内容恢复。' : '已保留本机当前背景图。'}\n\n'
        '请彻底关闭并重新打开梨课程，'
        '自定义课程与备注才会全部生效。',
      ),
      actions: [
        AppDialogAction(
          label: '知道了',
          variant: AppDialogActionVariant.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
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
              // 隐藏入口：长按标题打开开发模式面板（按功能覆盖云端开关）。
              // Web 端没有任何云端受控功能（见下方三张卡的平台条件），入口随之停用。
              GestureDetector(
                onLongPress: kIsWeb
                    ? null
                    : () => unawaited(_openDevModePanel()),
                behavior: HitTestBehavior.opaque,
                child: Text(
                  '备份包含',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '备份保存本机产生的设置与内容：自定义课程、课程备注、手动调整与配色、'
                '课表背景图、外观设置、同学课表、开学日期，'
                '以及成绩与考试提醒的本机记录。',
                style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
              ),
            ],
          ),
          // 百度网盘推广位：运营内容，默认展示，云端可关 / 可改文案与链接。
          // 放在百度网盘备份卡上方；Web 端不渲染（下面整块云备份都依赖
          // 浏览器给不了的能力），推广也随之下线。
          if (!kIsWeb && _promoEnabled) ...[
            const SizedBox(height: 12),
            _promoCard(context),
          ],
          // 三张云备份卡都依赖浏览器给不了的能力：百度网盘与 GitHub 靠
          // 自定义 scheme 回调 OAuth，WebDAV 直连用户填的地址会被 CORS 预检
          // 拦掉（对方不会回 Access-Control-Allow-Origin）。Web 端整块不渲染，
          // 保留下面真正可用的本地导出与「从备份恢复」。
          if (!kIsWeb) ...[
            const SizedBox(height: 12),
            BaiduCloudBackupCard(
              createBackup: _createBackupForCloud,
              createBackupWithoutBackground: _createBackupForBaiduCloud,
              onRestoreBackup: _restoreCloudBackup,
              enabled: _baiduEnabled,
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
          ],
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
                  onPressed: _busy
                      ? null
                      : () => unawaited(_export(ExportDelivery.save)),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accentButtonSurface(context),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('生成并保存'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => unawaited(_export(ExportDelivery.share)),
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
                    foregroundColor: AppColors.accentDeep(context),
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
              AppTextField(
                controller: _restorePassword,
                obscureText: true,
                labelText: '备份口令（未设置可留空）',
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => unawaited(_restore()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accentDeep(context),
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

  /// 百度网盘推广卡片：整行可点，用系统浏览器打开云端下发的链接。
  Widget _promoCard(BuildContext context) {
    return _card(
      context,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => unawaited(_openPromo()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentTint(context),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '推广',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accentDeep(context),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _promoText,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.open_in_new_rounded,
                  size: 15,
                  color: AppColors.textSecondary(context),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openPromo() async {
    final uri = Uri.tryParse(_promoUrl);
    if (uri == null || !uri.hasScheme) return;
    try {
      await ExternalLinkService().open(uri);
    } catch (_) {
      // 外链打不开时静默失败，不影响备份页其余功能。
    }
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

/// 开发模式面板里的三态选择：跟随云端 / 强制开启 / 强制关闭。
enum _FlagChoice { followCloud, forceOn, forceOff }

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
          AppTextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            labelText: '口令（可留空）',
            helperText: '设置后忘记口令将无法恢复',
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 10),
          AppTextField(
            controller: _confirm,
            obscureText: true,
            labelText: '再次输入口令',
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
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
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.danger(context),
              ),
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
