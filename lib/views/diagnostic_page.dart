import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/diagnostic_export_service.dart';
import '../services/diagnostic_log.dart';

/// 把响应体摘要渲染成详情页可读文本。
String _responseSummary(DiagnosticHttpRecord record) {
  final response = record.response;
  if (response == null || response.kind == 'empty') return '[空]';
  final buffer = StringBuffer()
    ..writeln('类型: ${response.kind}')
    ..writeln('大小: ${response.byteLength} B（${response.textLength} 字符）')
    ..writeln('字符集: ${response.charset}')
    ..writeln('sha256: ${response.sha256}');
  if (response.title.isNotEmpty) {
    buffer.writeln('页面标题: ${response.title}');
  }
  if (response.encodingSuspect) {
    buffer.writeln('注意: 中文可能因字符集（教务旧页多为 GBK）显示为乱码，并非页面改版。');
  }
  buffer.writeln('正文: ${response.bodyTruncated ? '已截断' : '完整保留'}');
  if (response.fields.isNotEmpty) {
    buffer
      ..writeln('结构:')
      ..write(const JsonEncoder.withIndent('  ').convert(response.fields));
  }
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.card(dialogContext),
        title: const Text('清空诊断日志'),
        content: const Text('将删除已保存的全部日志段，操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _log.clear();
    if (!mounted) return;
    setState(() => _exportHint = null);
    await _refreshStorage();
    if (!mounted) return;
    _showMessage('已清空全部诊断日志');
  }

  void _showMessage(String message, {String? copyFallback}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: copyFallback == null
              ? null
              : SnackBarAction(
                  label: '改为复制',
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: copyFallback)),
                ),
        ),
      );
  }

  /// 导出为 txt 文件后调用系统分享。长文本不适合放剪贴板，
  /// 只有平台不支持分享文件时才退回复制。
  ///
  /// 分享面板会盖住 App，且 `share()` 要等用户操作后才返回，
  /// 所以提示返回给调用方就近常驻展示，而不是只弹 SnackBar。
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

  Future<void> _shareAll() async {
    final appVersion = await AppScope.of(context).about.localVersion();
    if (!mounted) return;
    final confirmed = await _confirmShare();
    if (!confirmed || !mounted) return;
    setState(() => _exportHint = '正在导出…');
    final report = await _log.buildReport(appVersion: appVersion);
    if (!mounted) return;
    final hint = await _shareReport(report, prefix: 'njust_diagnostic');
    if (!mounted) return;
    setState(() => _exportHint = hint);
  }

  Future<bool> _confirmShare() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.card(dialogContext),
        title: const Text('分享诊断日志'),
        content: const Text(
          '将导出为 txt 文件并打开系统分享面板，可直接发送给作者。\n\n'
          '内容已按规则脱敏：账号、密码、Cookie 与 Token 已清除，学号与姓名已打码。\n\n'
          '为便于判断教务页面是否改版，响应体会保留完整正文（已脱敏），'
          '因此文件中可能包含课程、教师等业务信息，请谨慎分享。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('导出并分享'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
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
              IconButton(
                tooltip: '导出全部并分享',
                onPressed: entries.isEmpty ? null : _shareAll,
                icon: const Icon(Icons.ios_share_rounded),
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
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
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
                  onShare: () => _shareReport(
                    _log.buildEntryReport(entry),
                    prefix: 'njust_diagnostic_entry',
                  ),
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
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: Colors.orange.shade800,
              ),
              const SizedBox(width: 6),
              Text(
                '需要留意（${alerts.length}）',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.orange.shade900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final alert in alerts)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '· ${alert.displayTitle}'
                '${alert.message.isEmpty ? '' : '：${alert.message}'}',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: Colors.orange.shade900,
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
                color: const Color(0xFFB26A00),
              ),
            ),
          ),
        Text(
          '界面显示最近 $count 条 · 磁盘 ${info?.segmentCount ?? 0} 段 / '
          '${formatDiagnosticBytes(info?.bytes ?? 0)}'
          '${info?.oldestAt == null ? '' : ' · 最早 ${formatDiagnosticTime(info!.oldestAt!)}'}',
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
            onPressed: _shareAll,
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: const Text('导出并分享全部日志'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryDeep,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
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
  const _DiagnosticCard({required this.entry, required this.onShare});

  final DiagnosticEntry entry;

  /// 触发导出分享，返回要就近展示的提示。
  final Future<String?> Function() onShare;

  @override
  State<_DiagnosticCard> createState() => _DiagnosticCardState();
}

class _DiagnosticCardState extends State<_DiagnosticCard> {
  String? _hint;
  bool _sharing = false;

  Future<void> _handleShare() async {
    setState(() {
      _sharing = true;
      _hint = '正在导出…';
    });
    final hint = await widget.onShare();
    if (!mounted) return;
    setState(() {
      _sharing = false;
      _hint = hint;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final record = entry.http;
    final textSecondary = AppColors.textSecondary(context);
    final accent = entry.isError
        ? const Color(0xFFB42318)
        : entry.isAction
        ? const Color(0xFF3A6EA5)
        : entry.isResult
        ? const Color(0xFF2E9E6B)
        : AppColors.primaryDeep;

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
              if (record.requestBodyHidden)
                _block(context, '请求体', '[包含账号或密码，已隐藏]')
              else
                _block(context, '请求体', record.requestBody),
              _block(context, '响应头', _headers(record.responseHeaders)),
              _block(
                context,
                (record.response?.title.isNotEmpty ?? false)
                    ? '响应体 · ${record.response!.title}'
                    : '响应体',
                _responseSummary(record),
                onOpen: (record.response?.body.isNotEmpty ?? false)
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _DiagnosticTextPage(
                            title: '响应体（已脱敏）',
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
                    onPressed: _sharing ? null : _handleShare,
                    icon: const Icon(Icons.ios_share_rounded, size: 16),
                    label: Text(_sharing ? '导出中…' : '导出这条并分享'),
                  ),
                ),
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
                    foregroundColor: AppColors.primaryDeep,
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
        title: Text('$title · ${text.length} 字'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '复制全文',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('已复制全文')));
            },
            icon: const Icon(Icons.copy_all_rounded),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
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
