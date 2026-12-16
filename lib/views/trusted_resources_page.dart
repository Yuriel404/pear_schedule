import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../data/trusted_resources.dart';
import '../widgets/bottom_safe_area.dart';

/// 「可信资源」：本应用使用的、由南京理工大学或梨课程管理并维护的网络资源。
///
/// 入口在「关于」页。数据全部来自 [trustedResourceGroups]，页面只负责排版，
/// 不在这里写死任何地址。
class TrustedResourcesPage extends StatelessWidget {
  const TrustedResourcesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('可信资源'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.xxl + bottomSafePadding(context),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              trustedResourceIntro,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          for (
            var index = 0;
            index < trustedResourceGroups.length;
            index++
          ) ...[
            if (index > 0) const SizedBox(height: AppSpacing.xl),
            _ResourceGroupSection(group: trustedResourceGroups[index]),
          ],
        ],
      ),
    );
  }
}

/// 一个维护方的资源组：分组标题 + 一行说明 + 一张资源卡。
class _ResourceGroupSection extends StatelessWidget {
  const _ResourceGroupSection({required this.group});

  final TrustedResourceGroup group;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.card);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                group.title,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                group.summary,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: radius,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Column(
              children: [
                for (var index = 0; index < group.entries.length; index++) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: AppSpacing.cardPadding,
                      color: AppColors.divider(context),
                    ),
                  _ResourceRow(entry: group.entries[index]),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 单条资源：主机名在上、用途在下。
class _ResourceRow extends StatelessWidget {
  const _ResourceRow({required this.entry});

  final TrustedResourceEntry entry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.cardPadding,
        vertical: AppSpacing.md,
      ),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.host,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
            const SizedBox(height: AppSpacing.xxs + 2),
            Text(
              entry.description,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
