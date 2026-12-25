import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/credential_models.dart';
import '../viewmodels/credential_manager_view_model.dart';
import '../widgets/app_section_card.dart';
import '../widgets/bottom_safe_area.dart';

/// 「凭据管理器」：查看本机控制的 CASTGC / Cookie / ST 状态与日志，
/// 凭据原文默认掩码，经确认弹窗后才在当前页面显示。
class CredentialManagerPage extends StatefulWidget {
  const CredentialManagerPage({super.key});

  @override
  State<CredentialManagerPage> createState() => _CredentialManagerPageState();
}

class _CredentialManagerPageState extends State<CredentialManagerPage> {
  bool _requested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_requested) return;
    _requested = true;
    unawaited(AppScope.of(context).credentialManager.restore());
  }

  @override
  Widget build(BuildContext context) {
    final manager = AppScope.of(context).credentialManager;
    return Scaffold(
      appBar: AppBar(
        title: const Text('凭据管理器'),
        backgroundColor: Colors.transparent,
      ),
      body: ListenableBuilder(
        listenable: manager,
        builder: (context, _) {
          final records = manager.records;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + bottomSafePadding(context),
            ),
            children: [
              _buildSummary(context, manager),
              const SizedBox(height: 16),
              _sectionLabel(context, '凭据状态', '${records.length} 项'),
              const SizedBox(height: 8),
              if (records.isEmpty)
                _emptyCard(context, '暂无凭据')
              else
                for (var index = 0; index < records.length; index++) ...[
                  if (index > 0) const SizedBox(height: 10),
                  _CredentialCard(
                    key: ValueKey(records[index].id),
                    record: records[index],
                    manager: manager,
                  ),
                ],
              const SizedBox(height: 20),
              _buildLogs(context, manager),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSummary(
    BuildContext context,
    CredentialManagerViewModel manager,
  ) {
    final lastUpdate = manager.lastUpdateMessage;
    final succeeded = manager.lastUpdateSucceeded;
    return AppSectionCard(
      title: '本机凭据',
      trailing: _StatusPill(
        label: '${manager.activeCount} 项有效',
        color: manager.activeCount > 0
            ? AppColors.success(context)
            : AppColors.textSecondary(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lastUpdate != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color:
                    (succeeded == true
                            ? AppColors.success(context)
                            : AppColors.danger(context))
                        .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color:
                      (succeeded == true
                              ? AppColors.success(context)
                              : AppColors.danger(context))
                          .withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                lastUpdate,
                style: TextStyle(
                  color: succeeded == true
                      ? AppColors.success(context)
                      : AppColors.danger(context),
                  fontSize: 12.5,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: manager.isUpdating || !manager.canRefresh
                  ? null
                  : manager.refreshNow,
              icon: manager.isUpdating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded, size: 18),
              label: Text(manager.isUpdating ? '正在更新…' : '更新凭据'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentButtonSurface(context),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLogs(BuildContext context, CredentialManagerViewModel manager) {
    final events = manager.events.take(60).toList(growable: false);
    final textSecondary = AppColors.textSecondary(context);
    return AppSectionCard(
      title: '最近日志',
      child: events.isEmpty
          ? Text(
              '暂无日志',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: textSecondary,
              ),
            )
          : Column(
              children: [
                for (var index = 0; index < events.length; index++) ...[
                  if (index > 0)
                    Divider(
                      height: 14,
                      color: AppColors.divider(context).withValues(alpha: 0.6),
                    ),
                  _EventRow(event: events[index]),
                ],
              ],
            ),
    );
  }

  Widget _sectionLabel(BuildContext context, String title, String trailing) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
        ),
        Text(
          trailing,
          style: TextStyle(
            fontSize: 12,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }

  Widget _emptyCard(BuildContext context, String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Text(
        message,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.5,
          color: AppColors.textSecondary(context),
        ),
      ),
    );
  }
}

class _CredentialCard extends StatefulWidget {
  const _CredentialCard({
    super.key,
    required this.record,
    required this.manager,
  });

  final CredentialRecord record;
  final CredentialManagerViewModel manager;

  @override
  State<_CredentialCard> createState() => _CredentialCardState();
}

class _CredentialCardState extends State<_CredentialCard> {
  bool _revealed = false;

  CredentialRecord get record => widget.record;
  CredentialManagerViewModel get manager => widget.manager;

  @override
  void didUpdateWidget(covariant _CredentialCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record.fingerprint != record.fingerprint ||
        oldWidget.record.rawValue != record.rawValue ||
        oldWidget.record.status != record.status) {
      _revealed = false;
    }
  }

  bool get _hasValue => (record.rawValue ?? '').isNotEmpty;

  Future<void> _toggleReveal() async {
    if (_revealed) {
      setState(() => _revealed = false);
      return;
    }
    if (!_hasValue) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(_dialogTitle(record.kind)),
        content: Text(_secretWarning(record.kind)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('仍要显示'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() => _revealed = true);
    }
  }

  String _dialogTitle(CredentialKind kind) => switch (kind) {
    CredentialKind.castgc => '显示 CASTGC？',
    CredentialKind.cookie => '显示 Cookie？',
    CredentialKind.serviceTicket => '显示 ST？',
  };

  String _secretWarning(CredentialKind kind) => switch (kind) {
    CredentialKind.castgc =>
      'CASTGC 等同于账号密码，拥有最高权限。任何获取到该值的人都可以登录你的统一身份认证并访问关联系统。',
    CredentialKind.cookie => 'Cookie 包含你的登录会话信息。任何获取到该值的人都可能访问你的账号。',
    CredentialKind.serviceTicket => 'ST 可用于访问对应的业务系统。任何获取到该值的人都可能使用该票据。',
  };

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor(context, record.status);
    final events = manager
        .eventsFor(record.id)
        .take(10)
        .toList(growable: false);
    return Material(
      color: AppColors.card(context),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.divider(context)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.fromLTRB(14, 6, 12, 6),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          onExpansionChanged: (expanded) {
            if (!expanded && _revealed) {
              setState(() => _revealed = false);
            }
          },
          leading: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.appIconBackground(context),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              _kindIcon(record.kind),
              size: 19,
              color: AppColors.appIconForeground(context),
            ),
          ),
          title: Text(
            record.kind == CredentialKind.castgc ? 'CASTGC' : record.name,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              record.scope,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          trailing: _StatusPill(label: record.status.label, color: statusColor),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_hasValue) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '凭据值',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (_revealed)
                          SelectableText(
                            record.rawValue!,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.45,
                              fontFamily: 'monospace',
                              color: AppColors.textPrimary(context),
                            ),
                          )
                        else
                          Text(
                            '******',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.45,
                              letterSpacing: 1.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _toggleReveal,
                    child: Text(_revealed ? '隐藏' : '显示'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _InfoChip(
                  label: '获取时间',
                  value: _formatDateTime(record.acquiredAt),
                ),
                _InfoChip(
                  label: '更新时间',
                  value: _formatDateTime(record.updatedAt),
                ),
                _InfoChip(label: '到期时间', value: _expiryText(record)),
                _InfoChip(
                  label: '最近使用',
                  value: _formatDateTime(record.lastUsedAt),
                ),
                _InfoChip(label: '使用次数', value: '${record.useCount}'),
              ],
            ),
            if ((record.error ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                record.error!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: AppColors.danger(context),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              '日志',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            if (events.isEmpty)
              Text(
                '暂无日志',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary(context),
                ),
              )
            else
              for (final event in events) ...[
                _EventRow(event: event),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }

  static IconData _kindIcon(CredentialKind kind) => switch (kind) {
    CredentialKind.castgc => Icons.key_rounded,
    CredentialKind.cookie => Icons.cookie_outlined,
    CredentialKind.serviceTicket => Icons.confirmation_number_outlined,
  };

  static Color _statusColor(BuildContext context, CredentialStatus status) =>
      switch (status) {
        CredentialStatus.active => AppColors.success(context),
        CredentialStatus.expired => AppColors.warning(context),
        CredentialStatus.invalid => AppColors.danger(context),
        CredentialStatus.missing ||
        CredentialStatus.unsupported => AppColors.textSecondary(context),
      };

  static String _expiryText(CredentialRecord record) {
    if (record.kind == CredentialKind.serviceTicket) {
      final expires = record.expiresAt;
      return expires == null ? '一次性' : _formatDateTime(expires);
    }
    final expires = record.expiresAt;
    if (expires == null) return '会话级';
    return _formatDateTime(expires);
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});

  final CredentialEvent event;

  @override
  Widget build(BuildContext context) {
    final color = event.success
        ? AppColors.textSecondary(context)
        : AppColors.danger(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color:
                (event.success
                        ? AppColors.accent(context)
                        : AppColors.danger(context))
                    .withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            event.action.label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              // 深色下 accentDeep 仍是暗紫（#6F5CBF），低对比难读；跟随主题前景。
              color: event.success
                  ? AppColors.accent(context)
                  : AppColors.danger(context),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.message,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: color,
                  fontWeight: event.success ? FontWeight.w500 : FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${_formatDateTime(event.at)}  ${event.credentialName}',
                style: TextStyle(
                  fontSize: 10.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _formatDateTime(DateTime? value) {
  if (value == null) return '—';
  String two(int number) => number.toString().padLeft(2, '0');
  final local = value.toLocal();
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}
