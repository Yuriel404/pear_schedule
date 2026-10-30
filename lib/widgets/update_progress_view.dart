import 'app_text.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../app/app_colors.dart';
import '../models/update_progress.dart';

/// 统一的更新下载进度视图：进度条 + 「已下载 XX%」+ 速度 / 剩余时间 + 字节数。
///
/// 「更新弹窗」与「关于」页的更新区都用它，保证两处展示一致。总量未知或
/// [progress] 为 null 时回退到不确定进度条（不显示百分比与速度）。
class UpdateProgressView extends StatelessWidget {
  const UpdateProgressView({super.key, required this.progress});

  /// 进度数据源；为 null 时只显示不确定进度条。
  final ValueListenable<UpdateProgress?>? progress;

  @override
  Widget build(BuildContext context) {
    final listenable = progress;
    if (listenable == null) {
      return MiuixLinearProgressIndicator(height: 3);
    }
    return ValueListenableBuilder<UpdateProgress?>(
      valueListenable: listenable,
      builder: (context, value, _) {
        final fraction = value?.fraction;
        final secondary = AppColors.textSecondary(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (fraction == null)
              MiuixLinearProgressIndicator(height: 3)
            else
              MiuixLinearProgressIndicator(progress: fraction, height: 3),
            if (value != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  AppText(
                    value.percentLabel ?? '正在下载…',
                    style: TextStyle(fontSize: 12, color: secondary),
                  ),
                  const Spacer(),
                  if (_rateLabel(value).isNotEmpty)
                    AppText(
                      _rateLabel(value),
                      style: TextStyle(fontSize: 12, color: secondary),
                    ),
                ],
              ),
              if (value.total != null) ...[
                const SizedBox(height: 2),
                AppText(
                  value.sizeLabel,
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  /// 右侧一行：速度与预计剩余时间（缺哪项就省哪项）。
  String _rateLabel(UpdateProgress progress) {
    final speed = progress.speedLabel;
    if (speed == null) return '';
    final remaining = progress.remaining;
    if (remaining == null) return speed;
    return '$speed · 剩余 ${_durationLabel(remaining)}';
  }

  String _durationLabel(Duration duration) {
    if (duration.inSeconds <= 0) return '即将完成';
    if (duration.inSeconds < 60) return '${duration.inSeconds} 秒';
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return seconds == 0 ? '$minutes 分' : '$minutes 分 $seconds 秒';
  }
}
