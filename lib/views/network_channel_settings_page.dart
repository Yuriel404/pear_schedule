import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/network_channel_probe.dart';
import '../services/webvpn_channel.dart';
import '../widgets/bottom_safe_area.dart';

/// 「网络连接方式」设置页。
///
/// 校内服务默认直连。学校把部分系统限制为仅校园网可达时，改经 WebVPN 转发。
/// 两种方式各自需要维护一套登录，所以默认不切换，交给用户自己判断。
///
/// 页面底部提供一次真实请求的自检：直连、门票、目标站分别报告，避免把
/// 「网不通」「换不出票」「站点拒绝」混成一句「打不开」。
class NetworkChannelSettingsPage extends StatelessWidget {
  const NetworkChannelSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    final settings = dependencies.settingsRepository;
    final probe = dependencies.networkChannel;

    return ListenableBuilder(
      listenable: Listenable.merge([settings, probe]),
      builder: (context, _) {
        final mode = settings.networkChannel;
        return Scaffold(
          appBar: AppBar(
            title: const Text('网络连接方式'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              _SectionCard(
                title: '连接方式',
                description: '切换后需要重新登录学校系统。',
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in NetworkChannel.values)
                        ChoiceChip(
                          label: Text(option.label),
                          selected: option == mode,
                          onSelected: (_) => settings.setNetworkChannel(option),
                          selectedColor: AppColors.accent(
                            context,
                          ).withValues(alpha: 0.18),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    mode.description,
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _SectionCard(
                title: '通道自检',
                description: '向教务系统发一条读请求，分段报告结果。不改动登录状态。',
                children: [
                  _ProbeReportView(report: probe.report),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: probe.isRunning ? null : probe.run,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accent(context),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(probe.isRunning ? '正在检测…' : '测试当前通道'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 与设置页其他二级页一致的白底卡片。
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.description,
    required this.children,
  });

  final String title;
  final String description;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }
}

/// 自检结果：未测过时给一句提示，测过则逐条列出。
class _ProbeReportView extends StatelessWidget {
  const _ProbeReportView({required this.report});

  final ChannelProbeReport? report;

  @override
  Widget build(BuildContext context) {
    final current = report;
    if (current == null) {
      return Text(
        '尚未检测。',
        style: TextStyle(color: AppColors.textSecondary(context), fontSize: 13),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < current.steps.length; index += 1) ...[
          if (index > 0) const SizedBox(height: 12),
          _ProbeStepTile(step: current.steps[index]),
        ],
      ],
    );
  }
}

class _ProbeStepTile extends StatelessWidget {
  const _ProbeStepTile({required this.step});

  final ChannelProbeStep step;

  @override
  Widget build(BuildContext context) {
    // 状态色沿用项目里既有的深色取值：高饱和的 Material 原色在浅底上发飘，
    // 深色模式下也压不住。
    final color = switch (step.outcome) {
      ChannelProbeOutcome.ok => const Color(0xFF2E7D32),
      ChannelProbeOutcome.warning => const Color(0xFFB26A00),
      ChannelProbeOutcome.failed => Theme.of(context).colorScheme.error,
      ChannelProbeOutcome.skipped => AppColors.textSecondary(context),
    };
    final trailing = step.durationMs == null ? '' : '${step.durationMs} ms';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(top: 6),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      step.title,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (trailing.isNotEmpty)
                    Text(
                      trailing,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                step.detail,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
