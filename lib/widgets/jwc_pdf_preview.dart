import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../services/external_link_service.dart';
import '../services/jwc_pdf_loader.dart';
import 'app_toast.dart';

/// 正文内嵌 PDF 的原生预览块：下载字节后用 pdfx/系统 PDF 能力绘制。
class JwcPdfPreview extends StatefulWidget {
  const JwcPdfPreview({
    super.key,
    required this.url,
    this.title = '',
    this.height = 440,
  });

  final String url;
  final String title;
  final double height;

  @override
  State<JwcPdfPreview> createState() => _JwcPdfPreviewState();
}

class _JwcPdfPreviewState extends State<JwcPdfPreview> {
  Uint8List? _bytes;
  PdfControllerPinch? _controller;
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
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _controller = null;
        _bytes = null;
      });
    }
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    try {
      final bytes = await loadJwcPdfBytes(widget.url);
      if (!mounted) return;
      final controller = PdfControllerPinch(
        document: PdfDocument.openData(bytes),
      );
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
    final accent = AppColors.accentDeep(context);
    final title = widget.title.trim().isEmpty ? 'PDF 文档' : widget.title.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.picture_as_pdf_outlined, size: 20, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppType.bodyDense.copyWith(
                  color: AppColors.textPrimary(context),
                  fontWeight: FontWeight.w600,
                ),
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
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            height: widget.height,
            color: AppColors.cardSoft(context),
            child: _buildBody(context),
          ),
        ),
      ],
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
            const SizedBox(height: 8),
            Text(
              error,
              style: AppType.caption.copyWith(
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return PdfViewPinch(
      controller: controller,
      padding: 8,
      minScale: 0.8,
      backgroundDecoration: BoxDecoration(color: AppColors.cardSoft(context)),
      onDocumentError: (_) {
        if (!mounted) return;
        setState(() => _error = 'PDF 解析失败，请重试');
      },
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
  PdfControllerPinch? _controller;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final bytes = widget.bytes;
    if (bytes != null) {
      _setBytes(bytes);
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _setBytes(Uint8List bytes) {
    final controller = PdfControllerPinch(
      document: PdfDocument.openData(bytes),
    );
    setState(() {
      _controller = controller;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _load() async {
    final old = _controller;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _controller = null;
      });
    }
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    try {
      final bytes = await loadJwcPdfBytes(widget.url);
      if (!mounted) return;
      _setBytes(bytes);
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
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.picture_as_pdf_outlined,
                size: 48,
                color: AppColors.textSecondary(context),
              ),
              const SizedBox(height: 12),
              Text(error),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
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
    return PdfViewPinch(
      controller: controller,
      padding: 8,
      minScale: 0.8,
      backgroundDecoration: BoxDecoration(color: AppColors.cardSoft(context)),
      onDocumentError: (_) {
        if (!mounted) return;
        setState(() => _error = 'PDF 解析失败，请重试');
      },
    );
  }
}
