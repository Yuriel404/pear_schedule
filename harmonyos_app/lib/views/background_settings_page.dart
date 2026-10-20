import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/bottom_safe_area.dart';

class BackgroundSettingsPage extends StatelessWidget {
  const BackgroundSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).backgroundSettings,
      builder: (context, child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('课表背景'),
            backgroundColor: Colors.transparent,
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  16 + bottomSafePadding(context),
                ),
                children: [
                  _BackgroundContent(
                    availableHeight: constraints.maxHeight,
                    hasImage: AppScope.of(
                      context,
                    ).backgroundSettings.hasScheduleBackground,
                    imageBytes: AppScope.of(
                      context,
                    ).backgroundSettings.scheduleBackgroundBytes,
                    imageOpacity: AppScope.of(
                      context,
                    ).backgroundSettings.scheduleBackgroundOpacity,
                    onPick: AppScope.of(
                      context,
                    ).backgroundSettings.pickScheduleBackground,
                    onClear: AppScope.of(
                      context,
                    ).backgroundSettings.clearScheduleBackground,
                    onOpacityChanged: AppScope.of(
                      context,
                    ).backgroundSettings.setScheduleBackgroundOpacity,
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _BackgroundContent extends StatelessWidget {
  const _BackgroundContent({
    required this.availableHeight,
    required this.hasImage,
    required this.imageBytes,
    required this.imageOpacity,
    required this.onPick,
    required this.onClear,
    required this.onOpacityChanged,
  });

  final double availableHeight;
  final bool hasImage;
  final Uint8List? imageBytes;
  final double imageOpacity;
  final Future<void> Function() onPick;
  final Future<void> Function() onClear;
  final ValueChanged<double> onOpacityChanged;

  @override
  Widget build(BuildContext context) {
    final previewHeight = availableHeight.isFinite
        ? (availableHeight * 0.34).clamp(180.0, 260.0).toDouble()
        : 220.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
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
            '自定义课表背景',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: previewHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.cardSoft(context),
                  image: hasImage
                      ? DecorationImage(
                          image: MemoryImage(imageBytes!),
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                          opacity: imageOpacity,
                        )
                      : null,
                ),
                child: hasImage
                    ? Container(
                        alignment: Alignment.bottomLeft,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.28),
                            ],
                          ),
                        ),
                        child: const Text(
                          '当前背景预览',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    : Center(
                        child: Text(
                          '还没有设置课表背景',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: onPick,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryDeep,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(hasImage ? '重新选择图片' : '从相册选择'),
                ),
              ),
              if (hasImage) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onClear,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('清除背景'),
                  ),
                ),
              ],
            ],
          ),
          // 透明度与选图/清除同页：拖动滑条时预览实时变化，所见即所得。
          // 注意：imageOpacity 是图片不透明度（1 = 最清晰，0 = 不可见），
          // 与 DecorationImage.opacity 一致，因此左端「透明」右端「不透明」。
          if (hasImage) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  '透明',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '${(imageOpacity * 100).round()}%',
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  '不透明',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            Slider(
              value: imageOpacity,
              min: 0.0,
              max: 1.0,
              divisions: 25,
              activeColor: AppColors.primaryDeep,
              onChanged: onOpacityChanged,
            ),
          ],
        ],
      ),
    );
  }
}
