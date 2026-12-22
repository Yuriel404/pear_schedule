import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';

/// 批量保存 / 提交 / 核对时的全页进度遮罩。
class EvaluationBatchProgressOverlay extends StatelessWidget {
  const EvaluationBatchProgressOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final viewModel = AppScope.of(context).evaluation;
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        if (!viewModel.isBatchRunning) return const SizedBox.shrink();
        final total = viewModel.batchTotal;
        final done = viewModel.batchDone;
        final progress = total > 0 ? done / total : null;
        return Positioned.fill(
          child: Stack(
            children: [
              const ModalBarrier(dismissible: false, color: Color(0x8A000000)),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          viewModel.batchProgressTitle,
                          style: AppType.section.copyWith(
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 16),
                        LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          total > 0 ? '$done / $total' : '请稍候',
                          style: AppType.secondary.copyWith(
                            color: AppColors.textSecondary(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (viewModel.batchProgressEntries.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Divider(height: 1, color: AppColors.divider(context)),
                          const SizedBox(height: 8),
                          for (final entry
                              in viewModel.batchProgressEntries.reversed.take(
                                4,
                              ))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Icon(
                                    entry.success
                                        ? Icons.check_circle_rounded
                                        : Icons.error_rounded,
                                    size: 16,
                                    color: entry.success
                                        ? AppColors.success(context)
                                        : AppColors.danger(context),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      entry.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.caption.copyWith(
                                        color: AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    entry.status,
                                    style: AppType.caption.copyWith(
                                      color: entry.success
                                          ? AppColors.success(context)
                                          : AppColors.danger(context),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ] else if (viewModel.batchCurrentTitle != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            viewModel.batchCurrentTitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.caption.copyWith(
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
