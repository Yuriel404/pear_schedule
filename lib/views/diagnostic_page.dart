import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/diagnostic_export_service.dart';
import '../services/diagnostic_log.dart';
import '../services/export_delivery.dart';
import '../services/file_save_service.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';

/// 把响应正文的说明性信息渲染成详情页可读文本。
///
/// 正文本身太长，放在独立的「查看完整内容」页里看。
String _responseMeta(DiagnosticHttpRecord record) {
  final response = record.response;
  if (response == null || response.isEmpty) return '[空]';
  final buffer = StringBuffer()
    ..writeln('类型: ${response.kind}')
    ..writeln('大小: ${response.byteLength} B');
  if (response.title.isNotEmpty) {
    buffer.writeln('页面标题: ${response.title}');
  }
  buffer.writeln('正文: ${response.bodyTruncated ? '已截断' : '完整保留'}');
  return buffer.toString();
}

/// 诊断日志详情页：按时间倒序列出每次请求的完整报文，可单条或整体复制。
class DiagnosticPage extends StatefulWidget {
  const DiagnosticPage({super.key});

  @override
  State<DiagnosticPage> createState() => _DiagnosticPageState();
}

class _DiagnosticPageState extends State<DiagnosticPage> {
  late final DiagnosticLog _log = AppScope.of(context).diagnostics;
  static const _exporter = DiagnosticExportService();
  String? _exportHint;
  DiagnosticStorageInfo? _storage;

  @override
  void initState() {
    super.initState();
    _refreshStorage();
  }

  Future<void> _refreshStorage() async {
    final info = await _log.storageInfo();
    if (!mounted) return;
    setState(() => _storage = info);
  }

  Future<void> _confirmClear() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '清空诊断日志',
      message: '将删除已保存的全部日志段，操作不可恢复。',
      confirmLabel: '清空',
    );
    if (!confirmed || !mounted) return;
    await _log.clear();
    if (!mounted) return;
    setState(() => _exportHint = null);
    await _refreshStorage();
    if (!mounted) return;
    _showMessage('已清空全部诊断日志');
  }

  void _showMessage(String message, {String? copyFallback}) {
    AppToast.show(
      context,
      message,
      persist: false,
      action: copyFallback == null
          ? null
          : SnackBarAction(
              label: '改为复制',
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: copyFallback)),
            ),
    );
  }

  /// 保存为 txt：Web 直接下载，其余平台打开系统保存位置选择框。
  Future<String?> _saveReport(String content, {required String prefix}) async {
    final fileName = DiagnosticExportService.fileNameFor(prefix: prefix);
    try {
      if (kIsWeb) {
        final downloaded = await _exporter.downloadAsTextFile(
          content,
          fileName: fileName,
        );
        return downloaded ? '已下载：$fileName' : '下载失败：$fileName（请重试）';
      }
      final saved = await saveFileBytes(
        Uint8List.fromList(utf8.encode(content)),
        fileName: fileName,
        mimeType: 'text/plain',
        dialogTitle: '保存诊断日志',
      );
      return saved.message;
    } catch (error) {
      if (mounted) {
        _showMessage(
          '保存失败：${error.toString().replaceFirst('Exception: ', '')}',
          copyFallback: content,
        );
      }
      return null;
    }
  }

  /// 把 txt 文件作为附件交给系统分享；不隐式保存到用户目录。
  Future<String?> _shareReport(String content, {required String prefix}) async {
    final fileName = DiagnosticExportService.fileNameFor(prefix: prefix);
    try {
      final result = await _exporter.shareAsTextFile(
        content,
        fileName: fileName,
        subject: '梨课程诊断日志',
        text: '梨课程诊断日志（附件为完整记录）',
        sharePositionOrigin: shareOriginOf(context),
      );
      return DiagnosticExportService.describeResult(result, fileName);
    } catch (error) {
      if (mounted) {
        _showMessage(
          '当前平台无法分享文件：${error.toString().replaceFirst('Exception: ', '')}',
          copyFallback: content,
        );
      }
      return null;
    }
  }

  Future<void> _exportAll(ExportDelivery delivery) async {
    final appVersion = await AppScope.of(context).about.localVersion();
    if (!mounted) return;
    final confirmed = await _confirmExport(delivery);
    if (!confirmed || !mounted) return;
    setState(() => _exportHint = '正在导出…');
    final report = await _log.buildReport(appVersion: appVersion);
    if (!mounted) return;
    final hint = delivery == ExportDelivery.save
        ? await _saveReport(report, prefix: 'njust_diagnostic')
        : await _shareReport(report, prefix: 'njust_diagnostic');
    if (!mounted) return;
    setState(() => _exportHint = hint);
  }

  Future<bool> _confirmExport(ExportDelivery delivery) {
    final saving = delivery == ExportDelivery.save || kIsWeb;
    return showAppConfirmDialog(
      context,
      title: saving ? '保存诊断日志' : '分享诊断日志',
      message:
          '将导出为 txt 文件并${saving ? (kIsWeb ? '开始下载' : '让你选择保存位置') : '打开系统分享面板'}，'
          '可直接发送给作者。\n\n'
          '日志按原样导出，未做脱敏：含完整的请求与响应，'
          '可能带有账号、密码、Cookie 以及课程、教师等信息，请谨慎分享。',
      confirmLabel: saving ? (kIsWeb ? '导出并下载' : '导出并保存') : '导出并分享',
    );
  }

  Future<String?> _exportEntry(
    DiagnosticEntry entry,
    ExportDelivery delivery,
  ) async {
    final report = _log.buildEntryReport(entry);
    if (delivery == ExportDelivery.save) {
      return _saveReport(report, prefix: 'njust_diagnostic_entry');
    }
    return _shareReport(report, prefix: 'njust_diagnostic_entry');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _log,
      builder: (context, child) {
        final entries = _log.recentFirst;
        return Scaffold(
          appBar: AppBar(
            title: const Text('诊断日志'),
            backgroundColor: Colors.transparent,
            actions: [
              if (!kIsWeb)
                IconButton(
                  tooltip: '保存全部日志',
                  onPressed: entries.isEmpty
                      ? null
                      : () => unawaited(_exportAll(ExportDelivery.save)),
                  icon: const Icon(Icons.download_rounded),
                ),
              if (!kIsWeb)
                IconButton(
                  tooltip: '分享全部日志',
                  onPressed: entries.isEmpty
                      ? null
                      : () => unawaited(_exportAll(ExportDelivery.share)),
                  icon: const Icon(Icons.ios_share_rounded),
                )
              else
                IconButton(
                  tooltip: '下载全部日志',
                  onPressed: entries.isEmpty
                      ? null
                      : () => unawaited(_exportAll(ExportDelivery.save)),
                  icon: const Icon(Icons.download_rounded),
                ),
              IconButton(
                tooltip: '清空',
                onPressed: entries.isEmpty ? null : _confirmClear,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
          // 用 builder 惰性构建：内存窗口较大时也不会一次性建出所有卡片。
          body: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              12,
              12,
              12,
              24 + bottomSafePadding(context),
            ),
            itemCount:
                (entries.isEmpty ? 2 : entries.length + 1) +
                (_log.hasAlerts ? 1 : 0),
            itemBuilder: (context, index) {
              final alertOffset = _log.hasAlerts ? 1 : 0;
              // 有告警时置顶：它回答的是"现在出了什么问题"。
              if (alertOffset == 1 && index == 0) {
                return _buildAlertBanner(context);
              }
              final itemIndex = index - alertOffset;
              // 开关与存储信息始终可见，便于关闭记录或查看占用。
              if (itemIndex == 0) {
                return _buildExportBar(context, entries.length);
              }
              if (entries.isEmpty) return _buildEmptyState(context);
              final entry = entries[itemIndex - 1];
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _DiagnosticCard(
                  entry: entry,
                  onSave: () => _exportEntry(entry, ExportDelivery.save),
                  onShare: () => _exportEntry(entry, ExportDelivery.share),
                ),
              );
            },
          ),
        );
      },
    );
  }

  /// 置顶告警条：把「现在出了什么问题」放在最显眼的位置。
  Widget _buildAlertBanner(BuildContext context) {
    final alerts = _log.alerts;
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.accentTint(
          context,
        ).withValues(alpha: AppColors.isDark(context) ? 0.16 : 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 6),
              Text(
                '需要留意（${alerts.length}）',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final alert in alerts)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                ' ${alert.displayTitle}'
                '${alert.message.isEmpty ? '' : '：${alert.message}'}',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final message = _log.isEnabled
        ? '暂无记录。\n复现一次问题后，这里会保留完整的请求与响应内容，可导出 txt 文件后分享反馈。'
        : '日志记录默认关闭。\n遇到问题时，先打开上方开关，再复现一次问题。';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 28),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          height: 1.6,
          color: AppColors.textSecondary(context),
        ),
      ),
    );
  }

  Widget _buildExportBar(BuildContext context, int count) {
    final textSecondary = AppColors.textSecondary(context);
    final policy = _log.policy;
    final info = _storage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '记录诊断日志',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    TextSpan(
                      text: '\n默认关闭。需要反馈问题时再打开；关闭后不再写入新日志，已保存内容仍可导出',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Switch(
              value: _log.isEnabled,
              onChanged: (value) => _log.setEnabled(value),
            ),
          ],
        ),
        if (!_log.isEnabled)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '日志记录已关闭，当前不会写入新内容。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppColors.warning(context),
              ),
            ),
          ),
        Text(
          '界面显示最近 $count 条  磁盘 ${info?.segmentCount ?? 0} 段 / '
          '${formatDiagnosticBytes(info?.bytes ?? 0)}'
          '${info?.oldestAt == null ? '' : '  最早 ${formatDiagnosticTime(info!.oldestAt!)}'}',
          style: TextStyle(fontSize: 11.5, height: 1.45, color: textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          '自动清理：每段上限 ${formatDiagnosticBytes(policy.segmentMaxBytes)}，'
          '最多 ${policy.maxSegments} 段（约 ${formatDiagnosticBytes(policy.maxTotalBytes)}），'
          '保留 ${policy.maxAge.inDays} 天',
          style: TextStyle(fontSize: 11.5, height: 1.45, color: textSecondary),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => unawaited(_exportAll(ExportDelivery.save)),
            icon: Icon(
              kIsWeb ? Icons.download_rounded : Icons.save_alt_rounded,
              size: 18,
            ),
            label: Text(kIsWeb ? '下载全部日志' : '保存全部日志'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentButtonSurface(context),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => unawaited(_exportAll(ExportDelivery.share)),
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: const Text('分享全部日志'),
            ),
          ),
        ],
        if (_exportHint != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider(context)),
            ),
            child: SelectableText(
              _exportHint!,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DiagnosticCard extends StatefulWidget {
  const _DiagnosticCard({
    required this.entry,
    required this.onSave,
    required this.onShare,
  });

  final DiagnosticEntry entry;

  /// 保存这一条日志，返回要就近展示的提示。
  final Future<String?> Function() onSave;

  /// 分享这一条日志，返回要就近展示的提示。
  final Future<String?> Function() onShare;

  @override
  State<_DiagnosticCard> createState() => _DiagnosticCardState();
}

class _DiagnosticCardState extends State<_DiagnosticCard> {
  String? _hint;
  bool _busy = false;

  Future<void> _handle(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _hint = '正在导出…';
    });
    final hint = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _hint = hint;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final record = entry.http;
    final textSecondary = AppColors.textSecondary(context);
    final accent = entry.isError
        ? AppColors.danger(context)
        : entry.isAction
        ? AppColors.isDark(context)
            ? const Color(0xFF9CC4FF)
            : const Color(0xFF3A6EA5)
        : entry.isResult
        ? AppColors.success(context)
        : AppColors.accentDeep(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          iconColor: textSecondary,
          collapsedIconColor: textSecondary,
          title: Text(
            '${formatDiagnosticTime(entry.at)}  '
            '${entry.tag}${entry.step.isEmpty ? (record == null ? '记录' : '请求') : entry.step}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              record == null
                  ? entry.detail.replaceAll('\n', '  ')
                  : '${record.method} ${record.url.split('?').first}\n'
                        '→ ${record.statusLine}${record.sizeLabel}',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: textSecondary,
              ),
            ),
          ),
          children: [
            if (record != null) ...[
              _block(context, '请求地址', record.url),
              _block(context, '请求头', _headers(record.requestHeaders)),
              _block(context, '请求体', record.requestBody),
              _block(context, '响应头', _headers(record.responseHeaders)),
              _block(
                context,
                (record.response?.title.isNotEmpty ?? false)
                    ? '响应体  ${record.response!.title}'
                    : '响应体',
                _responseMeta(record),
                onOpen: (record.response?.body.isNotEmpty ?? false)
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _DiagnosticTextPage(
                            title: '响应体',
                            text: record.response!.body,
                          ),
                        ),
                      )
                    : null,
              ),
            ] else
              _block(context, '详情', entry.detail),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_handle(widget.onSave)),
                    icon: Icon(
                      kIsWeb ? Icons.download_rounded : Icons.save_alt_rounded,
                      size: 16,
                    ),
                    label: Text(
                      _busy ? '导出中…' : (kIsWeb ? '下载' : '保存'),
                    ),
                  ),
                ),
                if (!kIsWeb) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_handle(widget.onShare)),
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: const Text('分享'),
                    ),
                  ),
                ],
              ],
            ),
            if (_hint != null) ...[
              const SizedBox(height: 8),
              Text(
                _hint!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _headers(Map<String, String> headers) {
    if (headers.isEmpty) return '';
    return headers.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join('\n');
  }

  Widget _block(
    BuildContext context,
    String title,
    String content, {
    VoidCallback? onOpen,
  }) {
    if (content.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              // 长文本（如完整响应体）用独立页面查看，避免被卡片高度限制。
              if (onOpen != null)
                TextButton.icon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.open_in_full_rounded, size: 14),
                  label: const Text('查看完整内容'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accentDeep(context),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 240),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider(context)),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                content,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.45,
                  fontFamily: 'monospace',
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 完整文本查看页：显示未截断的响应体等长文本，并可一键复制全文。
class _DiagnosticTextPage extends StatelessWidget {
  const _DiagnosticTextPage({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('$title  ${text.length} 字'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '复制全文',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (!context.mounted) return;
              AppToast.show(context, '已复制全文');
            },
            icon: const Icon(Icons.copy_all_rounded),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          14,
          8,
          14,
          24 + bottomSafePadding(context),
        ),
        child: SelectableText(
          text,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            fontFamily: 'monospace',
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }
}
