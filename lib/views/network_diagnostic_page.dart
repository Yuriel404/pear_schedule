import '../widgets/app_text.dart';
import '../widgets/app_selectable_text.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/network_diagnostic.dart';
import '../viewmodels/network_diagnostic_view_model.dart';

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
    return AppPage(
      title: '网络诊断',
      content: (contentPadding) => Padding(
        padding: contentPadding,
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, child) {
            return ListView(
              padding: EdgeInsets.fromLTRB(0, 12, 0, 24),
              children: [
                _buildSummaryCard(context, viewModel),
                const SizedBox(height: 16),
                ..._buildTargetCards(context, viewModel),
                const SizedBox(height: 16),
                _buildFooter(context, viewModel),
              ],
            );
          },
        ),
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

    return SizedBox(
      width: double.infinity,
      child: MiuixCard(
        insideMargin: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (running)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: MiuixCircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(_overallIcon(overall), size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText(
                    overall.label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      color: running ? textSecondary : accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AppText(
              '用于检测梨课程相关服务的网络可达性。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: textSecondary,
              ),
            ),
            if (running && viewModel.activeHost.isNotEmpty) ...[
              const SizedBox(height: 4),
              AppText(
                '正在检测 ${viewModel.activeHost}…',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: MiuixButton(
                onPressed: running ? null : viewModel.run,
                colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.refresh_rounded, size: 18),
                    const SizedBox(width: 8),
                    AppText(running ? '正在检测…' : '重新检测'),
                  ],
                ),
              ),
            ),
          ],
        ),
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
          AppText(
            '最后检测：${_formatSince(finishedAt)}',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
        const SizedBox(height: 8),
        AppText(
          '诊断结果仅反映当前网络环境，不代表对应服务的业务状态。',
          style: TextStyle(fontSize: 12, height: 1.5, color: textSecondary),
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
          MiuixPressable(
            borderRadius: BorderRadius.circular(18),
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          target.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w400,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        AppText(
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
        return AppText(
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
            child: MiuixCircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 6),
          AppText(
            '正在检测…',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.normal,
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
        AppText(
          total == null
              ? result.status.label
              : '${result.status.label} · $total ms',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w400,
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
        child: AppText(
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
          'TCP ${connection.tcpSuccess ? '成功' : '失败'} · '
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
                '${http.method.isEmpty ? '' : ' · ${http.method}'}'
                '${http.statusCode == null ? '' : ' · 状态 ${http.statusCode}'}'
                '${http.redirects > 0 ? ' · 跳转 ${http.redirects} 次' : ''}'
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
          AppText(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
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
                    child: AppSelectableText(
                      content[index],
                      style: TextStyle(
                        fontSize: 12,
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

String _ms(int? value) => value == null ? '' : ' · $value ms';

Color _statusColor(BuildContext context, NetworkDiagnosticStatus status) =>
    switch (status) {
      NetworkDiagnosticStatus.reachable => AppColors.success(context),
      NetworkDiagnosticStatus.timeout => AppColors.warning(context),
      NetworkDiagnosticStatus.dnsFailure ||
      NetworkDiagnosticStatus.connectFailure ||
      NetworkDiagnosticStatus.tlsFailure ||
      NetworkDiagnosticStatus.unknownFailure => AppColors.destructive(context),
    };

IconData _statusIcon(NetworkDiagnosticStatus status) => switch (status) {
  NetworkDiagnosticStatus.reachable => Icons.check_circle_rounded,
  NetworkDiagnosticStatus.timeout => Icons.schedule_rounded,
  _ => Icons.cancel_rounded,
};

Color _overallColor(BuildContext context, NetworkDiagnosticOverall overall) =>
    switch (overall) {
      NetworkDiagnosticOverall.allReachable => AppColors.success(context),
      NetworkDiagnosticOverall.partial => AppColors.warning(context),
      NetworkDiagnosticOverall.noneReachable => AppColors.destructive(context),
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
