import 'package:flutter/material.dart';

import 'cached_network_image.dart';

/// 全屏图片预览。
///
/// 交互与咨询页、校历页的图片查看保持一致：黑底铺满、双指捏合缩放、
/// 放大后单指拖动，点任意位置或右上角按钮关闭。
Future<void> showImagePreview(
  BuildContext context, {
  required String url,
  double maxScale = 4,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    builder: (dialogContext) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(dialogContext).pop(),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: maxScale,
                child: Center(
                  child: CachedNetworkImage(
                    url: url,
                    fit: BoxFit.contain,
                    // 放大时仍有细节，代价是解码占用按倍率平方增长。
                    decodedScale: 2,
                    placeholder: const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                    errorBuilder: (context, error) => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          '图片加载失败',
                          style: TextStyle(color: Colors.white70, fontSize: 14),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
