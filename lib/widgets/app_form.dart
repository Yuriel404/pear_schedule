import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import 'app_section_card.dart';

/// 发布类表单的分区卡片。
///
/// 失物招领与师生服务平台的发布页此前各写一份「白底、圆角 18、内边距 14、
/// 标题 13」的私有 `_section`；字号、圆角与标题层级略有出入。这里统一走
/// [AppSectionCard] 的外壳与 [AppType] 的排版，页面只负责传字段。
class AppFormSection extends StatelessWidget {
  const AppFormSection({
    super.key,
    this.title,
    required this.children,
    this.padding = const EdgeInsets.all(14),
  });

  final String? title;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppSectionCard(
        title: title,
        density: AppSectionDensity.compact,
        elevated: false,
        padding: padding,
        crossAxisAlignment: CrossAxisAlignment.start,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < children.length; index++) ...[
              if (index > 0)
                const SizedBox(height: AppSpacing.sm + AppSpacing.xxs),
              children[index],
            ],
          ],
        ),
      ),
    );
  }
}

/// 发布类表单的底部提交栏。
class AppFormSubmitBar extends StatelessWidget {
  const AppFormSubmitBar({
    super.key,
    required this.label,
    required this.submitting,
    required this.onPressed,
  });

  final String label;
  final bool submitting;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: submitting ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentButtonSurface(context),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.field),
            ),
          ),
          child: submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(label),
        ),
      ),
    );
  }
}

/// 发布类表单的配图选择器。
///
/// 统一成 84×84 的缩略图网格：失物招领（最多 1 张）与师生服务平台（最多
/// 3 张）用同一套尺寸、圆角、移除按钮和添加入口。只负责展示与回调，选图与
/// 上传仍由各页面的业务代码处理。
class AppPhotoPicker extends StatelessWidget {
  const AppPhotoPicker({
    super.key,
    required this.images,
    required this.maxImages,
    required this.onPick,
    required this.onRemove,
    this.onTapImage,
    this.picking = false,
    this.imageSize = 84,
  });

  final List<Uint8List> images;
  final int maxImages;
  final VoidCallback onPick;
  final ValueChanged<int> onRemove;

  /// 点缩略图查看大图。不传时缩略图只做展示。
  final ValueChanged<int>? onTapImage;
  final bool picking;
  final double imageSize;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (var index = 0; index < images.length; index += 1)
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.medium),
                child: GestureDetector(
                  onTap: onTapImage == null ? null : () => onTapImage!(index),
                  child: Image.memory(
                    images[index],
                    width: imageSize,
                    height: imageSize,
                    fit: BoxFit.cover,
                    cacheWidth: (imageSize * 4).round(),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: Semantics(
                  button: true,
                  label: '移除第 ${index + 1} 张配图',
                  child: IconButton(
                    onPressed: () => onRemove(index),
                    tooltip: '移除配图',
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    padding: const EdgeInsets.all(4),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 16),
                  ),
                ),
              ),
            ],
          ),
        if (images.length < maxImages)
          Semantics(
            button: true,
            label: '添加配图',
            child: InkWell(
              onTap: picking ? null : onPick,
              borderRadius: BorderRadius.circular(AppRadius.medium),
              child: Container(
                width: imageSize,
                height: imageSize,
                decoration: BoxDecoration(
                  color: AppColors.cardSoft(context),
                  borderRadius: BorderRadius.circular(AppRadius.medium),
                ),
                child: picking
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : Icon(Icons.add_rounded, color: secondary),
              ),
            ),
          ),
      ],
    );
  }
}
