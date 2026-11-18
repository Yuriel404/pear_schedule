import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../services/backup_service.dart';

class CloudBackupVersionItem<T> {
  const CloudBackupVersionItem({
    required this.value,
    required this.fileName,
    required this.createdAt,
    this.sizeBytes,
    this.passwordProtected,
    this.extraDetails = '',
    this.background,
  });

  final T value;
  final String fileName;
  final DateTime createdAt;
  final int? sizeBytes;
  final bool? passwordProtected;
  final String extraDetails;
  final CloudBackupBackgroundInfo? background;
}

class CloudBackupBackgroundInfo {
  const CloudBackupBackgroundInfo({
    required this.sizeBytes,
    this.thumbnailUrl = '',
    this.thumbnailHeaders = const {},
  });

  final int sizeBytes;
  final String thumbnailUrl;
  final Map<String, String> thumbnailHeaders;
}

class CloudBackupRestoreOptions {
  const CloudBackupRestoreOptions({
    required this.policy,
    required this.restoreBackground,
  });

  final BackupRestorePolicy policy;
  final bool restoreBackground;
}

class CloudBackupVersionPicker<T> extends StatelessWidget {
  const CloudBackupVersionPicker({
    super.key,
    required this.title,
    required this.versions,
  });

  final String title;
  final List<CloudBackupVersionItem<T>> versions;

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
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            if (versions.isNotEmpty) ...[
              const SizedBox(height: 16),
              for (final version in versions)
                _CloudBackupVersionTile<T>(version: version),
            ],
          ],
        ),
      ),
    );
  }
}

class CloudBackupRestoreSheet extends StatefulWidget {
  const CloudBackupRestoreSheet({
    super.key,
    required this.fileName,
    required this.createdAt,
    this.passwordProtected,
    this.background,
    this.fileSizeBytes,
    this.allowBackgroundRestore = false,
    this.title = '选择恢复方式',
  });

  final String fileName;
  final DateTime createdAt;
  final bool? passwordProtected;
  final CloudBackupBackgroundInfo? background;

  /// 本地文件恢复时没有云端元数据，仍可展示备份体积（若已知）。
  final int? fileSizeBytes;

  /// 备份可能带背景图、但无法给出缩略图/体积时（如本地文件），设为 true 以
  /// 显示不带缩略图的「恢复背景图」勾选项。云端有 [background] 时无需设此项。
  final bool allowBackgroundRestore;

  /// 面板标题。云端统一为「选择恢复方式」，本地沿用「从备份恢复」的语境。
  final String title;

  @override
  State<CloudBackupRestoreSheet> createState() =>
      _CloudBackupRestoreSheetState();
}

class _CloudBackupRestoreSheetState extends State<CloudBackupRestoreSheet> {
  BackupRestorePolicy? _policy;
  bool _restoreBackground = true;

  @override
  Widget build(BuildContext context) {
    final background = widget.background;
    final secondary = AppColors.textSecondary(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
          children: [
            Text(
              widget.title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              widget.fileName,
              style: TextStyle(fontSize: 12, height: 1.45, color: secondary),
            ),
            const SizedBox(height: 3),
            Text(
              '${formatCloudBackupTime(widget.createdAt)}'
              '${widget.fileSizeBytes != null ? '  ${formatCloudBackupBytes(widget.fileSizeBytes!)}' : ''}'
              '${_passwordLabel(widget.passwordProtected)}',
              style: TextStyle(fontSize: 12, height: 1.45, color: secondary),
            ),
            const SizedBox(height: 14),
            _CloudRestorePolicyOption(
              selected: _policy == BackupRestorePolicy.overwrite,
              icon: Icons.sync_alt_rounded,
              title: '覆盖本机数据',
              description: '备份中的设置和内容覆盖本机同名项目，未涉及的数据保留。',
              onTap: () =>
                  setState(() => _policy = BackupRestorePolicy.overwrite),
            ),
            const SizedBox(height: 8),
            _CloudRestorePolicyOption(
              selected: _policy == BackupRestorePolicy.keepExisting,
              icon: Icons.playlist_add_check_rounded,
              title: '仅补齐缺失项',
              description: '本机已有内容保持不变，只写入当前没有的项目。',
              onTap: () =>
                  setState(() => _policy = BackupRestorePolicy.keepExisting),
            ),
            if (background != null || widget.allowBackgroundRestore) ...[
              const SizedBox(height: 8),
              Material(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  children: [
                    if (background != null &&
                        background.thumbnailUrl.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            background.thumbnailUrl,
                            width: double.infinity,
                            height: 112,
                            fit: BoxFit.cover,
                            cacheWidth: 480,
                            headers: background.thumbnailHeaders,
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
                        background == null
                            ? '若备份含背景图，位置、缩放和旋转会一起恢复'
                            : '${formatCloudBackupBytes(background.sizeBytes)}'
                                  '  位置、缩放和旋转会随备份一起恢复',
                        style: TextStyle(fontSize: 11.5, color: secondary),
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
                        CloudBackupRestoreOptions(
                          policy: _policy!,
                          restoreBackground:
                              (background != null ||
                                  widget.allowBackgroundRestore) &&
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

class _CloudBackupVersionTile<T> extends StatelessWidget {
  const _CloudBackupVersionTile({required this.version});

  final CloudBackupVersionItem<T> version;

  @override
  Widget build(BuildContext context) {
    final details = <String>[
      formatCloudBackupTime(version.createdAt),
      if (version.sizeBytes != null) formatCloudBackupBytes(version.sizeBytes!),
      if (version.extraDetails.trim().isNotEmpty) version.extraDetails.trim(),
      _passwordLabel(version.passwordProtected).trim(),
    ].where((item) => item.isNotEmpty).join('  ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).pop(version.value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.settings_backup_restore_rounded, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      version.fileName,
                      softWrap: true,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      details,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloudRestorePolicyOption extends StatelessWidget {
  const _CloudRestorePolicyOption({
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
          ? AppColors.accentDeep(context).withValues(alpha: 0.08)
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
                    ? AppColors.accentDeep(context)
                    : AppColors.textSecondary(context),
              ),
              const SizedBox(width: 10),
              Icon(icon, size: 19, color: AppColors.accentDeep(context)),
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

String formatCloudBackupTime(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

String formatCloudBackupBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return '${value.toStringAsFixed(value >= 10 || unit == 0 ? 0 : 1)} '
      '${units[unit]}';
}

String _passwordLabel(bool? passwordProtected) {
  if (passwordProtected == null) return '';
  return passwordProtected ? '  有口令' : '  无口令';
}
