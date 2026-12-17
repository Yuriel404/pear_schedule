import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

import '../app/app_typography.dart';
import '../services/cached_image_store.dart';
import '../services/image_save_service.dart';
import 'app_toast.dart';

/// 全屏图片预览。
///
/// 缩放、拖动和双击放大交给 `photo_view`（成熟的图片查看组件），本文件只补
/// 应用自己的外壳：黑底、标题、保存图片与关闭。保存通道复用
/// [saveImageToGallery]：Android / iOS 写入系统相册或照片，桌面端选择保存
/// 位置，Web 端触发浏览器下载。
///
/// 传 [url] 或 [bytes] 二选一；URL 会优先复用磁盘缓存，因此离线也能预览和
/// 保存已经看过的图片。
Future<void> showImagePreview(
  BuildContext context, {
  String? url,
  Uint8List? bytes,
  String? title,
  double maxScale = 4,
}) {
  assert(url != null || bytes != null, '图片预览至少要给 url 或 bytes');
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    builder: (dialogContext) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: _ImagePreview(
        url: url,
        bytes: bytes,
        title: title,
        maxScale: maxScale,
      ),
    ),
  );
}

class _ImagePreview extends StatefulWidget {
  const _ImagePreview({
    required this.url,
    required this.bytes,
    required this.title,
    required this.maxScale,
  });

  final String? url;
  final Uint8List? bytes;
  final String? title;
  final double maxScale;

  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  late final Future<Uint8List> _bytesFuture = widget.bytes != null
      ? Future<Uint8List>.value(widget.bytes)
      : loadCachedImageBytes(widget.url!);
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    AppToast.showOn(messenger, '正在保存图片…', duration: const Duration(seconds: 2));
    try {
      final bytes = widget.bytes ?? await loadCachedImageBytes(widget.url!);
      final result = await saveImageToGallery(
        bytes: bytes,
        fileName: buildImageSaveFileName(
          title: widget.title ?? '图片',
          timestamp: DateTime.now(),
          extension: _extensionOf(widget.url),
        ),
        sourceUrl: widget.url ?? '',
        mimeType: _mimeTypeOf(widget.url),
      );
      if (!mounted) return;
      AppToast.showOn(
        messenger,
        result.message,
        duration: const Duration(seconds: 5),
        action: result.canOpen
            ? SnackBarAction(
                label: '打开',
                onPressed: () => openSavedImage(result),
              )
            : null,
      );
    } catch (error) {
      if (!mounted) return;
      AppToast.showOn(messenger, '保存失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: FutureBuilder<Uint8List>(
            future: _bytesFuture,
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '图片加载失败',
                      style: AppType.caption.copyWith(color: Colors.white70),
                    ),
                  ),
                );
              }
              if (bytes == null) {
                return const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                );
              }
              return PhotoView(
                // 预览按屏幕宽度约 2 倍解码：既能支撑 4 倍放大，又不会像
                // 原图那样把上亿像素一次性解进内存。
                imageProvider: ResizeImage(
                  MemoryImage(bytes),
                  width:
                      (MediaQuery.sizeOf(context).width *
                              MediaQuery.devicePixelRatioOf(context) *
                              2)
                          .round(),
                  policy: ResizeImagePolicy.fit,
                ),
                backgroundDecoration: const BoxDecoration(color: Colors.black),
                minScale: PhotoViewComputedScale.contained,
                initialScale: PhotoViewComputedScale.contained,
                maxScale: PhotoViewComputedScale.contained * widget.maxScale,
                filterQuality: FilterQuality.medium,
              );
            },
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Row(
              children: [
                if (widget.title != null && widget.title!.isNotEmpty)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16, right: 8),
                      child: Text(
                        widget.title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                IconButton(
                  tooltip: _saving ? '正在保存' : '保存到相册',
                  onPressed: _saving ? null : _save,
                  color: Colors.white,
                  icon: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded),
                ),
                IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String _extensionOf(String? url) {
  final path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  if (path.endsWith('.png')) return 'png';
  if (path.endsWith('.webp')) return 'webp';
  if (path.endsWith('.gif')) return 'gif';
  return 'jpg';
}

String _mimeTypeOf(String? url) {
  return switch (_extensionOf(url)) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    _ => 'image/jpeg',
  };
}
