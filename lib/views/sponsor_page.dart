import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../widgets/bottom_safe_area.dart';

/// 「关于 → 支持开发」：展示赞助码的独立页。
///
/// 与感谢名单分开：感谢名单是致谢贡献者，这里是支持开发费用，语义不同。原来是
/// 「关于」首页底部一张整幅二维码卡片，占去大半屏；现在收成一行入口，点进来再
/// 全屏展示，首页回到「信息 + 入口」的定位。
class SponsorPage extends StatelessWidget {
  const SponsorPage({super.key});

  static const String imageAsset = 'assets/images/sponsor_card.jpg';
  static const double _imageSize = 200;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('支持开发'),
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
              '觉得好用的话，可以扫码请作者喝杯咖啡。',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              // 与关于页一致：平面卡片，不投影。
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.medium),
                child: Image.asset(
                  imageAsset,
                  width: _imageSize,
                  height: _imageSize,
                  fit: BoxFit.cover,
                  semanticLabel: '赞助二维码',
                  errorBuilder: (context, error, stackTrace) =>
                      const _SponsorPlaceholder(size: _imageSize),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 赞助图缺失时的占位：与图片同尺寸，避免卡片高度跳变。
class _SponsorPlaceholder extends StatelessWidget {
  const _SponsorPlaceholder({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      color: AppColors.cardSoft(context),
      child: Text(
        '赞助图片暂未配置。',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 12,
          height: 1.45,
        ),
      ),
    );
  }
}
