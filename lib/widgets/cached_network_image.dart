import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../services/cached_image_store.dart';

/// 图片字节加载器，便于测试时替换掉真实网络访问。
typedef CachedImageBytesLoader = Future<Uint8List> Function(String url);

/// 带磁盘缓存、并按布局尺寸解码的网络图片。
///
/// 与 [Image.network] 相比有几点关键差异：
///
/// 1. 字节优先从磁盘缓存读取，并在需要时主动向服务端校验内容是否已更新；
/// 2. 解码尺寸被限制在布局范围内，避免超大图（例如 7500×4710，解码后约
///    135 MiB）挤爆 [ImageCache] 并带来高额解码开销。
///
/// 第 2 点同时解决了缓存穿透问题：解码后的体积回到与显示尺寸相当的量级后，
/// 缓存才真正留得住。
class CachedNetworkImage extends StatefulWidget {
  const CachedNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.decodedScale = 1.0,
    this.reloadToken = 0,
    this.placeholder,
    this.errorBuilder,
    this.loader,
  });

  final String url;
  final BoxFit fit;
  final AlignmentGeometry alignment;

  /// 解码尺寸相对布局尺寸的倍数。
  ///
  /// 大于 1 可以为放大查看保留更多细节（例如可缩放的图片预览页），
  /// 代价是解码后的内存占用按倍数平方增长。
  final double decodedScale;

  /// 递增该值会让组件重新读取图片。
  ///
  /// 用于下拉刷新这类场景：外部已把新内容写入缓存，这里只需重新读一次。
  final int reloadToken;

  /// 字节尚未就绪时显示的内容。
  final Widget? placeholder;

  /// 加载失败时显示的内容；未提供则渲染为空。
  final Widget Function(BuildContext context, Object error)? errorBuilder;

  /// 覆盖默认的字节加载逻辑，仅用于测试。
  final CachedImageBytesLoader? loader;

  @override
  State<CachedNetworkImage> createState() => _CachedNetworkImageState();
}

class _CachedNetworkImageState extends State<CachedNetworkImage> {
  late Future<Uint8List> _bytesFuture;

  @override
  void initState() {
    super.initState();
    _bytesFuture = _loadBytes();
  }

  @override
  void didUpdateWidget(CachedNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.loader != widget.loader ||
        oldWidget.reloadToken != widget.reloadToken) {
      _bytesFuture = _loadBytes();
    }
  }

  Future<Uint8List> _loadBytes() =>
      (widget.loader ?? loadCachedImageBytes)(widget.url);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _bytesFuture,
      builder: (context, snapshot) {
        final error = snapshot.error;
        if (error != null) {
          return _buildError(context, error);
        }

        final bytes = snapshot.data;
        if (bytes == null) {
          return widget.placeholder ?? const SizedBox.shrink();
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final scale =
                widget.decodedScale * MediaQuery.devicePixelRatioOf(context);
            final targetWidth = _targetPixels(constraints.maxWidth, scale);
            final targetHeight = _targetPixels(constraints.maxHeight, scale);

            final ImageProvider provider =
                targetWidth == null && targetHeight == null
                ? MemoryImage(bytes)
                : ResizeImage(
                    MemoryImage(bytes),
                    width: targetWidth,
                    height: targetHeight,
                    // fit 保证按比例缩放到目标盒子内，不会拉伸变形。
                    policy: ResizeImagePolicy.fit,
                  );

            return Image(
              image: provider,
              fit: widget.fit,
              alignment: widget.alignment,
              errorBuilder: (context, error, stackTrace) =>
                  _buildError(context, error),
            );
          },
        );
      },
    );
  }

  Widget _buildError(BuildContext context, Object error) {
    return widget.errorBuilder?.call(context, error) ?? const SizedBox.shrink();
  }

  /// 把逻辑像素换算成解码用的物理像素。约束无限或非正时返回 null，
  /// 表示不限制该方向。
  int? _targetPixels(double logicalSize, double scale) {
    if (!logicalSize.isFinite || logicalSize <= 0) {
      return null;
    }
    final rounded = (logicalSize * scale).round();
    if (rounded < 1) {
      return 1;
    }
    return rounded > 16384 ? 16384 : rounded;
  }
}
