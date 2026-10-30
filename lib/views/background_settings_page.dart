import '../widgets/app_text.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Colors;

import '../app/app_colors.dart';
import '../app/app_scope.dart';

class BackgroundSettingsPage extends StatelessWidget {
  const BackgroundSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).backgroundSettings,
      builder: (context, child) {
        return AppPage(
          title: '课表背景',
          content: (contentPadding) => Padding(
            padding: contentPadding,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return ListView(
                  padding: EdgeInsets.fromLTRB(0, 12, 0, 16),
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

    return SizedBox(
      width: double.infinity,
      child: MiuixCard(
        insideMargin: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              '自定义课表背景',
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 18,
                fontWeight: FontWeight.w400,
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
                          child: const AppText(
                            '当前背景预览',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        )
                      : Center(
                          child: AppText(
                            '还没有设置课表背景',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontWeight: FontWeight.w400,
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
                  child: MiuixButton(
                    onPressed: onPick,
                    colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                    child: AppText(hasImage ? '重新选择图片' : '从相册选择'),
                  ),
                ),
                if (hasImage) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: MiuixButton(
                      onPressed: onClear,
                      role: MiuixActionRole.destructive,
                      child: const AppText('清除背景'),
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
                  AppText(
                    '透明',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                  const Spacer(),
                  AppText(
                    '${(imageOpacity * 100).round()}%',
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const Spacer(),
                  AppText(
                    '不透明',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                ],
              ),
              MiuixSlider(
                value: imageOpacity,
                min: 0.0,
                max: 1.0,
                steps: 25,
                onValueChanged: onOpacityChanged,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
