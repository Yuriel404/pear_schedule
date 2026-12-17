import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_typography.dart';
import '../services/external_link_service.dart';
import '../services/jwc_pdf_loader.dart';
import 'app_soft_panel.dart';
import 'app_toast.dart';

/// 正文内嵌 PDF 的原生预览块：下载字节后用 pdfx/系统 PDF 能力绘制。
class JwcPdfPreview extends StatefulWidget {
  const JwcPdfPreview({
    super.key,
    required this.url,
    this.title = '',
    this.height = 460,
  });

  final String url;
  final String title;
  final double height;

  @override
  State<JwcPdfPreview> createState() => _JwcPdfPreviewState();
}

class _JwcPdfPreviewState extends State<JwcPdfPreview> {
  Uint8List? _bytes;
  PdfController? _controller;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final old = _controller;
    if (!_loading) {
      setState(() {
        _loading = true;
        _error = null;
        _controller = null;
        _bytes = null;
      });
    } else {
      _error = null;
      _controller = null;
      _bytes = null;
    }
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    try {
      final bytes = await loadJwcPdfBytes(widget.url);
      if (!mounted) return;
      final controller = PdfController(document: PdfDocument.openData(bytes));
      setState(() {
        _bytes = bytes;
        _controller = controller;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'PDF 加载失败，请重试';
      });
    }
  }

  void _openFullscreen() {
    final bytes = _bytes;
    if (bytes == null) return;
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => JwcPdfViewerPage(
            title: widget.title.trim().isEmpty ? 'PDF 文档' : widget.title,
            bytes: bytes,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title.trim().isEmpty ? 'PDF 文档' : widget.title.trim();
    final secondary = AppColors.textSecondary(context);
    return AppSoftPanel(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(AppRadius.small),
                ),
                child: Icon(
                  Icons.picture_as_pdf_outlined,
                  size: 19,
                  color: AppColors.accentDeep(context),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PDF 文档',
                      style: AppType.caption.copyWith(
                        color: secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.bodyDense.copyWith(
                        color: AppColors.textPrimary(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (_bytes != null)
                TextButton.icon(
                  onPressed: _openFullscreen,
                  icon: const Icon(Icons.fullscreen_rounded, size: 18),
                  label: const Text('全屏'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            child: Container(
              width: double.infinity,
              height: widget.height,
              color: AppColors.cardSoft(context),
              child: _buildBody(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.picture_as_pdf_outlined,
              size: 40,
              color: AppColors.textSecondary(context),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              error,
              style: AppType.caption.copyWith(
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.tonal(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return Column(
      children: [
        Expanded(
          child: JwcPdfView(
            controller: controller,
            onDocumentError: (_) {
              if (!mounted) return;
              setState(() => _error = 'PDF 解析失败，请重试');
            },
          ),
        ),
        JwcPdfPageControls(controller: controller),
      ],
    );
  }
}

/// 全屏 PDF 阅读页；可从正文中的 PDF 预览块或附件操作进入。
class JwcPdfViewerPage extends StatefulWidget {
  const JwcPdfViewerPage({
    super.key,
    required this.title,
    this.bytes,
    this.url = '',
  });

  final String title;
  final Uint8List? bytes;
  final String url;

  @override
  State<JwcPdfViewerPage> createState() => _JwcPdfViewerPageState();
}

class _JwcPdfViewerPageState extends State<JwcPdfViewerPage> {
  PdfController? _controller;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final bytes = widget.bytes;
    if (bytes != null) {
      _controller = PdfController(document: PdfDocument.openData(bytes));
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final old = _controller;
    if (!_loading) {
      setState(() {
        _loading = true;
        _error = null;
        _controller = null;
      });
    } else {
      _error = null;
      _controller = null;
    }
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    try {
      final bytes = await loadJwcPdfBytes(widget.url);
      if (!mounted) return;
      final controller = PdfController(document: PdfDocument.openData(bytes));
      setState(() {
        _controller = controller;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'PDF 加载失败，请重试';
      });
    }
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null) return;
    final ok = await ExternalLinkService().open(uri);
    if (!ok && mounted) {
      AppToast.show(context, '无法打开链接，请稍后重试', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title.trim().isEmpty ? 'PDF 文档' : widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (widget.url.trim().isNotEmpty)
            IconButton(
              tooltip: '在浏览器中打开',
              onPressed: () => unawaited(_openInBrowser()),
              icon: const Icon(Icons.open_in_browser_rounded),
            ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.picture_as_pdf_outlined,
                size: 48,
                color: AppColors.textSecondary(context),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(error),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.md,
                alignment: WrapAlignment.center,
                children: [
                  if (widget.url.trim().isNotEmpty)
                    FilledButton.tonal(
                      onPressed: () => unawaited(_load()),
                      child: const Text('重试'),
                    ),
                  if (widget.url.trim().isNotEmpty)
                    OutlinedButton(
                      onPressed: () => unawaited(_openInBrowser()),
                      child: const Text('在浏览器中打开'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return Column(
      children: [
        Expanded(
          child: JwcPdfView(
            controller: controller,
            onDocumentError: (_) {
              if (!mounted) return;
              setState(() => _error = 'PDF 解析失败，请重试');
            },
          ),
        ),
        JwcPdfPageControls(controller: controller),
      ],
    );
  }
}

/// 水平分页的 PDF 视图：[PdfView] 负责手势缩放和滑动翻页，页面边界不越出视口。
class JwcPdfView extends StatelessWidget {
  const JwcPdfView({super.key, required this.controller, this.onDocumentError});

  final PdfController controller;
  final void Function(Object error)? onDocumentError;

  @override
  Widget build(BuildContext context) {
    return PdfView(
      controller: controller,
      scrollDirection: Axis.horizontal,
      pageSnapping: true,
      physics: const PageScrollPhysics(parent: ClampingScrollPhysics()),
      backgroundDecoration: BoxDecoration(color: AppColors.cardSoft(context)),
      onDocumentError: onDocumentError,
      builders: PdfViewBuilders<DefaultBuilderOptions>(
        options: const DefaultBuilderOptions(
          loaderSwitchDuration: Duration(milliseconds: 150),
        ),
        pageLoaderBuilder: (context) =>
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        pageBuilder: (context, pageImage, index, document) =>
            PhotoViewGalleryPageOptions(
              imageProvider: PdfPageImageProvider(
                pageImage,
                index,
                document.id,
              ),
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.contained * 3,
              initialScale: PhotoViewComputedScale.contained,
              filterQuality: FilterQuality.medium,
            ),
      ),
    );
  }
}

/// 页码与点击翻页控制条。
class JwcPdfPageControls extends StatelessWidget {
  const JwcPdfPageControls({super.key, required this.controller});

  final PdfController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        border: Border(
          top: BorderSide(color: AppColors.divider(context), width: 0.7),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: PdfPageNumber(
        controller: controller,
        builder: (context, loadingState, page, pagesCount) {
          final total = pagesCount ?? 0;
          final canPrevious = page > 1;
          final canNext = total > 0 && page < total;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '上一页',
                visualDensity: VisualDensity.compact,
                onPressed: canPrevious
                    ? () => unawaited(
                        controller.previousPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        ),
                      )
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                total > 0 ? '$page / $total' : '$page',
                style: AppType.number.copyWith(
                  fontSize: 12,
                  height: 1,
                  color: AppColors.textPrimary(context),
                ),
              ),
              IconButton(
                tooltip: '下一页',
                visualDensity: VisualDensity.compact,
                onPressed: canNext
                    ? () => unawaited(
                        controller.nextPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        ),
                      )
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          );
        },
      ),
    );
  }
}
