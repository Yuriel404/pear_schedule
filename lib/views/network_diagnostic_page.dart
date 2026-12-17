import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_page_route.dart';
import '../app/app_scope.dart';
import '../models/credential_models.dart';
import '../services/network_diagnostic.dart';
import '../viewmodels/network_diagnostic_view_model.dart';
import '../widgets/app_section_card.dart';
import '../widgets/bottom_safe_area.dart';
import 'credential_manager_page.dart';

/// 「网络诊断」页面。
///
/// 只做**网络可达性**诊断：判断当前设备能否通过网络访问梨课程依赖的服务。
/// 不判断服务是否正常、账号是否有效、页面是否为错误页，也不根据 HTTP 状态码
/// 推断业务状态——只要收到服务器的 HTTP 响应，就认为网络路径可达。
class NetworkDiagnosticPage extends StatefulWidget {
  const NetworkDiagnosticPage({super.key});

  @override
  State<NetworkDiagnosticPage> createState() => _NetworkDiagnosticPageState();
}

class _NetworkDiagnosticPageState extends State<NetworkDiagnosticPage> {
  bool _autoStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_autoStarted) return;
    _autoStarted = true;
    // 进入页面自动检测一次；已经有一轮结果时不重复发起。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final viewModel = AppScope.of(context).networkDiagnostic;
      if (!viewModel.hasResults && !viewModel.isRunning) {
        viewModel.run();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = AppScope.of(context).networkDiagnostic;
    return Scaffold(
      appBar: AppBar(
        title: const Text('网络诊断'),
        backgroundColor: Colors.transparent,
      ),
      body: ListenableBuilder(
        listenable: viewModel,
        builder: (context, child) {
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + bottomSafePadding(context),
            ),
            children: [
              _buildSummaryCard(context, viewModel),
              const SizedBox(height: 16),
              ..._buildTargetCards(context, viewModel),
              const SizedBox(height: 16),
              _buildPortSection(context, viewModel),
              const SizedBox(height: 16),
              _buildCredentialSection(context, viewModel),
              const SizedBox(height: 16),
              _buildFooter(context, viewModel),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSummaryCard(
    BuildContext context,
    NetworkDiagnosticViewModel viewModel,
  ) {
    final overall = viewModel.overall;
    final running = viewModel.isRunning;
    final accent = _overallColor(context, overall);
    final textSecondary = AppColors.textSecondary(context);

    return AppSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (running)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(_overallIcon(overall), size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  overall.label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: running ? textSecondary : accent,
                  ),
                ),
              ),
            ],
          ),
          if (running && viewModel.activeHost.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '正在检测 ${viewModel.activeHost}…',
              style: TextStyle(fontSize: 12, height: 1.5, color: textSecondary),
            ),
          ] else if (viewModel.isCredentialRunning) ...[
            const SizedBox(height: 4),
            Text(
              '正在测试 CASTGC / Cookie / ST…',
              style: TextStyle(fontSize: 12, height: 1.5, color: textSecondary),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: viewModel.isBusy ? null : viewModel.run,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                running
                    ? '正在检测…'
                    : viewModel.isCredentialRunning
                    ? '正在测试凭据…'
                    : '重新检测',
              ),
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

  List<Widget> _buildTargetCards(
    BuildContext context,
    NetworkDiagnosticViewModel viewModel,
  ) {
    final resultsByHost = {
      for (final result in viewModel.results) result.target.host: result,
    };
    final cards = <Widget>[];
    for (var index = 0; index < viewModel.targets.length; index++) {
      final target = viewModel.targets[index];
      if (index > 0) cards.add(const SizedBox(height: 10));
      cards.add(
        _NetworkTargetCard(
          target: target,
          result: resultsByHost[target.host],
          running: viewModel.isRunning,
        ),
      );
    }
    return cards;
  }

  Widget _buildPortSection(
    BuildContext context,
    NetworkDiagnosticViewModel viewModel,
  ) {
    final textSecondary = AppColors.textSecondary(context);
    final resultsByKey = {
      for (final result in viewModel.portResults)
        '${result.target.host}:${result.port}': result,
    };
    return AppSectionCard(
      title: 'TCP 端口',
      child: Column(
        children: [
          for (
            var index = 0;
            index < viewModel.portTargets.length;
            index++
          ) ...[
            if (index > 0)
              Divider(
                height: 20,
                color: AppColors.divider(context).withValues(alpha: 0.6),
              ),
            Builder(
              builder: (context) {
                final target = viewModel.portTargets[index];
                final results = [
                  for (final port in target.ports)
                    resultsByKey['${target.host}:$port'],
                ];
                final openCount = results
                    .where((result) => result?.status.isOpen == true)
                    .length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                target.name,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                target.host,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (viewModel.portResults.isNotEmpty)
                          Text(
                            '$openCount/${target.ports.length} 开放',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final port in target.ports)
                          _buildPortChip(
                            context,
                            port,
                            resultsByKey['${target.host}:$port'],
                            pending:
                                viewModel.isRunning &&
                                resultsByKey['${target.host}:$port'] == null,
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPortChip(
    BuildContext context,
    int port,
    NetworkPortResult? result, {
    required bool pending,
  }) {
    final status = result?.status;
    final color = status == null
        ? AppColors.textSecondary(context)
        : _portStatusColor(context, status);
    final label = status == null
        ? '$port ${pending ? '检测中' : '待检测'}'
        : '$port ${status.label}';
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
    final detail = result?.errorMessage;
    if (detail == null || detail.isEmpty) return chip;
    return Tooltip(message: detail, child: chip);
  }

  Widget _buildCredentialSection(
    BuildContext context,
    NetworkDiagnosticViewModel viewModel,
  ) {
    final textSecondary = AppColors.textSecondary(context);
    final checks = viewModel.credentialChecks;
    return AppSectionCard(
      title: '登录凭据测试',
      trailing: TextButton(
        onPressed: () => Navigator.of(context).push(
          appPageRoute<void>(
            context: context,
            builder: (_) => const CredentialManagerPage(),
            settings: const RouteSettings(name: '/credential-manager'),
          ),
        ),
        child: const Text('凭据管理器'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (checks.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                viewModel.isCredentialRunning
                    ? '正在测试…'
                    : viewModel.hasCredentialTests
                    ? '尚未测试'
                    : '未接入',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: textSecondary,
                ),
              ),
            )
          else
            for (var index = 0; index < checks.length; index++) ...[
              if (index > 0)
                Divider(
                  height: 18,
                  color: AppColors.divider(context).withValues(alpha: 0.6),
                ),
              _buildCredentialCheck(context, checks[index]),
            ],
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: viewModel.isBusy || !viewModel.hasCredentialTests
                  ? null
                  : viewModel.runCredentialTests,
              icon: const Icon(Icons.verified_user_outlined, size: 18),
              label: Text(viewModel.isCredentialRunning ? '正在测试凭据…' : '重新测试凭据'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.accentDeep(context),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCredentialCheck(
    BuildContext context,
    CredentialDiagnosticCheck check,
  ) {
    final color = _credentialStatusColor(context, check.status);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            _credentialStatusIcon(check.status),
            size: 17,
            color: color,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    check.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    check.status.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  if (check.durationMs != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${check.durationMs} ms',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                check.summary,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: AppColors.textPrimary(context),
                ),
              ),
              for (final detail in check.details)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    detail,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFooter(
    BuildContext context,
    NetworkDiagnosticViewModel viewModel,
  ) {
    final textSecondary = AppColors.textSecondary(context);
    final finishedAt = viewModel.finishedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (finishedAt != null)
          Text(
            '最后检测：${_formatSince(finishedAt)}',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
      ],
    );
  }
}

/// 单个目标的卡片：默认只展示名称、域名与结论，点开后查看分层详情。
class _NetworkTargetCard extends StatefulWidget {
  const _NetworkTargetCard({
    required this.target,
    required this.result,
    required this.running,
  });

  final NetworkDiagnosticTarget target;
  final NetworkDiagnosticResult? result;
  final bool running;

  @override
  State<_NetworkTargetCard> createState() => _NetworkTargetCardState();
}

class _NetworkTargetCardState extends State<_NetworkTargetCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          target.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          target.host,
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                        const SizedBox(height: 8),
                        _buildStatusLine(context),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) _buildDetails(context),
        ],
      ),
    );
  }

  Widget _buildStatusLine(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    final result = widget.result;
    if (result == null) {
      if (!widget.running) {
        return Text(
          '等待检测',
          style: TextStyle(fontSize: 13, color: textSecondary),
        );
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 6),
          Text(
            '正在检测…',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textSecondary,
            ),
          ),
        ],
      );
    }

    final color = _statusColor(context, result.status);
    final total = result.totalMs;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(_statusIcon(result.status), size: 15, color: color),
        const SizedBox(width: 5),
        Text(
          total == null
              ? result.status.label
              : '${result.status.label}  $total ms',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildDetails(BuildContext context) {
    final result = widget.result;
    final textSecondary = AppColors.textSecondary(context);
    if (result == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Text(
          '尚无检测结果。',
          style: TextStyle(fontSize: 12, color: textSecondary),
        ),
      );
    }

    final dns = result.dns;
    final connection = result.connection;
    final http = result.http;
    final blocks = <Widget>[];

    if (dns != null) {
      blocks.add(
        _detailBlock(context, 'DNS', [
          dns.success
              ? '解析成功${_ms(dns.durationMs)}'
              : '解析失败${_ms(dns.durationMs)}',
          if (dns.addresses.isNotEmpty) '地址 ${dns.addresses.join('、')}',
          ..._errorLines(dns.errorType, dns.errorMessage),
        ]),
      );
    }
    if (connection != null) {
      blocks.add(
        _detailBlock(context, '连接', [
          'TCP ${connection.tcpSuccess ? '成功' : '失败'}  '
              'TLS ${connection.tlsSuccess ? '成功' : '失败'}'
              '${_ms(connection.durationMs)}',
          if (connection.tcpDurationMs != null)
            'TCP ${connection.tcpDurationMs} ms',
          if (connection.tlsDurationMs != null)
            'TLS ${connection.tlsDurationMs} ms',
          ..._errorLines(connection.errorType, connection.errorMessage),
        ]),
      );
    }
    if (http != null) {
      blocks.add(
        _detailBlock(context, 'HTTP', [
          '地址 ${widget.target.uri}',
          if (http.gotResponse)
            '已收到响应'
                '${http.method.isEmpty ? '' : '  ${http.method}'}'
                '${http.statusCode == null ? '' : '  状态 ${http.statusCode}'}'
                '${http.redirects > 0 ? '  跳转 ${http.redirects} 次' : ''}'
                '${_ms(http.durationMs)}'
          else
            '未收到响应${_ms(http.durationMs)}',
          if (http.finalUri != null)
            '${http.redirects > 0 ? '最终地址' : '跳转目标'} ${http.finalUri}',
          ..._errorLines(http.errorType, http.errorMessage),
        ]),
      );
    }
    // Web 等环境无法分层检测时明确说明，而不是伪造 DNS / 连接结果。
    if (dns == null && connection == null) {
      blocks.add(
        _detailBlock(context, '说明', [
          '当前平台无法分层检测 DNS / TCP / TLS，仅检测 HTTP 请求是否收到响应。',
        ]),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: blocks,
      ),
    );
  }

  Widget _detailBlock(BuildContext context, String title, List<String> lines) {
    final content = lines
        .where((line) => line.trim().isNotEmpty)
        .toList(growable: false);
    if (content.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < content.length; index++)
                  Padding(
                    padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
                    child: SelectableText(
                      content[index],
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 原始异常只出现在详情里，普通状态行只显示面向用户的状态名。
List<String> _errorLines(String? errorType, String? errorMessage) {
  return [
    if ((errorType ?? '').isNotEmpty) '类型 $errorType',
    if ((errorMessage ?? '').isNotEmpty) errorMessage!,
  ];
}

String _ms(int? value) => value == null ? '' : '  $value ms';

Color _statusColor(BuildContext context, NetworkDiagnosticStatus status) =>
    switch (status) {
      NetworkDiagnosticStatus.reachable => AppColors.success(context),
      NetworkDiagnosticStatus.timeout => AppColors.warning(context),
      NetworkDiagnosticStatus.dnsFailure ||
      NetworkDiagnosticStatus.connectFailure ||
      NetworkDiagnosticStatus.tlsFailure ||
      NetworkDiagnosticStatus.unknownFailure => AppColors.danger(context),
    };

IconData _statusIcon(NetworkDiagnosticStatus status) => switch (status) {
  NetworkDiagnosticStatus.reachable => Icons.check_circle_rounded,
  NetworkDiagnosticStatus.timeout => Icons.schedule_rounded,
  _ => Icons.cancel_rounded,
};

Color _portStatusColor(BuildContext context, NetworkPortStatus status) =>
    switch (status) {
      NetworkPortStatus.open => AppColors.success(context),
      NetworkPortStatus.timeout => AppColors.warning(context),
      NetworkPortStatus.unreachable => AppColors.danger(context),
      NetworkPortStatus.closed ||
      NetworkPortStatus.unsupported => AppColors.textSecondary(context),
    };

Color _credentialStatusColor(
  BuildContext context,
  CredentialDiagnosticStatus status,
) => switch (status) {
  CredentialDiagnosticStatus.passed => AppColors.success(context),
  CredentialDiagnosticStatus.warning => AppColors.warning(context),
  CredentialDiagnosticStatus.failed => AppColors.danger(context),
  CredentialDiagnosticStatus.skipped => AppColors.textSecondary(context),
};

IconData _credentialStatusIcon(CredentialDiagnosticStatus status) =>
    switch (status) {
      CredentialDiagnosticStatus.passed => Icons.check_circle_rounded,
      CredentialDiagnosticStatus.warning => Icons.error_rounded,
      CredentialDiagnosticStatus.failed => Icons.cancel_rounded,
      CredentialDiagnosticStatus.skipped => Icons.remove_circle_outline_rounded,
    };

Color _overallColor(BuildContext context, NetworkDiagnosticOverall overall) =>
    switch (overall) {
      NetworkDiagnosticOverall.allReachable => AppColors.success(context),
      NetworkDiagnosticOverall.partial => AppColors.warning(context),
      NetworkDiagnosticOverall.noneReachable => AppColors.danger(context),
      _ => AppColors.textSecondary(context),
    };

IconData _overallIcon(NetworkDiagnosticOverall overall) => switch (overall) {
  NetworkDiagnosticOverall.allReachable => Icons.check_circle_rounded,
  NetworkDiagnosticOverall.partial => Icons.error_rounded,
  NetworkDiagnosticOverall.noneReachable => Icons.cancel_rounded,
  _ => Icons.wifi_tethering_rounded,
};

/// 相对时间：刚刚 / N 分钟前 / N 小时前 / 月-日 时:分。
String _formatSince(DateTime time) {
  final difference = DateTime.now().difference(time);
  if (difference.inSeconds < 60) return '刚刚';
  if (difference.inMinutes < 60) return '${difference.inMinutes} 分钟前';
  if (difference.inHours < 24) return '${difference.inHours} 小时前';
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}
