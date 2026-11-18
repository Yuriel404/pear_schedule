import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/background_image_transform.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/transformed_background_image.dart';

enum _BackgroundMediaChoice { image, video }

class BackgroundSettingsPage extends StatelessWidget {
  const BackgroundSettingsPage({super.key});

  Future<void> _pickAndEdit(BuildContext context) async {
    final dependencies = AppScope.of(context);
    final supportsVideo =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final choice = await showModalBottomSheet<_BackgroundMediaChoice>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: const Text('选择图片'),
                subtitle: const Text('保留原始分辨率，不压缩'),
                onTap: () =>
                    Navigator.of(context).pop(_BackgroundMediaChoice.image),
              ),
              if (supportsVideo)
                ListTile(
                  leading: const Icon(Icons.video_library_outlined),
                  title: const Text('选择视频'),
                  subtitle: const Text('静音循环播放，建议使用短片段'),
                  onTap: () =>
                      Navigator.of(context).pop(_BackgroundMediaChoice.video),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    final bytes = choice == _BackgroundMediaChoice.image
        ? await dependencies.backgroundSettings.selectScheduleBackgroundImage()
        : null;
    final videoPath = choice == _BackgroundMediaChoice.video
        ? await dependencies.backgroundSettings.selectScheduleBackgroundVideo()
        : null;
    if ((bytes == null && videoPath == null) || !context.mounted) return;
    final transform = await showDialog<BackgroundImageTransform>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BackgroundImageEditor(
        bytes: bytes,
        videoPath: videoPath,
        initial: BackgroundImageTransform.identity,
      ),
    );
    if (transform == null || !context.mounted) return;
    if (videoPath != null) {
      await dependencies.backgroundSettings.setScheduleBackgroundVideoPath(
        videoPath,
      );
    } else {
      await dependencies.backgroundSettings.setScheduleBackgroundBytes(bytes);
    }
    await dependencies.backgroundSettings.setScheduleBackgroundTransform(
      transform,
    );
  }

  Future<void> _adjust(BuildContext context) async {
    final dependencies = AppScope.of(context);
    final bytes = dependencies.backgroundSettings.scheduleBackgroundBytes;
    final videoPath =
        dependencies.backgroundSettings.scheduleBackgroundVideoPath;
    if (bytes == null && videoPath == null) return;
    final transform = await showDialog<BackgroundImageTransform>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BackgroundImageEditor(
        bytes: bytes,
        videoPath: videoPath,
        initial: dependencies.backgroundSettings.scheduleBackgroundTransform,
      ),
    );
    if (transform == null || !context.mounted) return;
    await dependencies.backgroundSettings.setScheduleBackgroundTransform(
      transform,
    );
  }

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
                    videoPath: AppScope.of(
                      context,
                    ).backgroundSettings.scheduleBackgroundVideoPath,
                    imageOpacity: AppScope.of(
                      context,
                    ).backgroundSettings.scheduleBackgroundOpacity,
                    imageTransform: AppScope.of(
                      context,
                    ).backgroundSettings.scheduleBackgroundTransform,
                    onPick: () => _pickAndEdit(context),
                    onAdjust: () => _adjust(context),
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
    required this.videoPath,
    required this.imageOpacity,
    required this.imageTransform,
    required this.onPick,
    required this.onAdjust,
    required this.onClear,
    required this.onOpacityChanged,
  });

  final double availableHeight;
  final bool hasImage;
  final Uint8List? imageBytes;
  final String? videoPath;
  final double imageOpacity;
  final BackgroundImageTransform imageTransform;
  final Future<void> Function() onPick;
  final Future<void> Function() onAdjust;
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
              child: ColoredBox(
                color: AppColors.cardSoft(context),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasImage)
                      TransformedBackgroundImage(
                        bytes: imageBytes,
                        videoPath: videoPath,
                        transform: imageTransform,
                        opacity: imageOpacity,
                      ),
                    if (hasImage)
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          width: double.infinity,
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
                        ),
                      )
                    else
                      Center(
                        child: Text(
                          '还没有设置课表背景',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            videoPath == null
                ? '图片按原始文件保存，不再做尺寸或质量压缩。'
                : '视频背景静音循环播放，离开应用时自动暂停；视频暂不参与云备份。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: onPick,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accentDeep(context),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(hasImage ? '更换背景' : '选择背景'),
                ),
              ),
              if (hasImage) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onAdjust,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('调整位置'),
                  ),
                ),
              ],
            ],
          ),
          if (hasImage) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '可拖动、双指缩放与旋转。视频建议使用短片段。',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onClear,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('清除'),
                ),
              ],
            ),
          ],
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
              activeColor: AppColors.accentDeep(context),
              onChanged: onOpacityChanged,
            ),
          ],
        ],
      ),
    );
  }
}

class _BackgroundImageEditor extends StatefulWidget {
  const _BackgroundImageEditor({
    this.bytes,
    this.videoPath,
    required this.initial,
  }) : assert(bytes != null || videoPath != null);

  final Uint8List? bytes;
  final String? videoPath;
  final BackgroundImageTransform initial;

  @override
  State<_BackgroundImageEditor> createState() => _BackgroundImageEditorState();
}

class _BackgroundImageEditorState extends State<_BackgroundImageEditor> {
  late BackgroundImageTransform _transform = widget.initial.normalized();
  late BackgroundImageTransform _gestureStart = _transform;
  Offset _focalStart = Offset.zero;
  Size _viewport = Size.zero;

  void _onScaleStart(ScaleStartDetails details) {
    _gestureStart = _transform;
    _focalStart = details.localFocalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final width = math.max(_viewport.width, 1);
    final height = math.max(_viewport.height, 1);
    final offset = details.localFocalPoint - _focalStart;
    setState(() {
      _transform = _gestureStart.copyWith(
        scale: _gestureStart.scale * details.scale,
        offsetX: _gestureStart.offsetX + offset.dx / width,
        offsetY: _gestureStart.offsetY + offset.dy / height,
        rotationDegrees:
            _gestureStart.rotationDegrees + details.rotation * 180 / math.pi,
      );
    });
  }

  void _rotate(double degrees) {
    setState(() {
      _transform = _transform.copyWith(
        rotationDegrees: _transform.rotationDegrees + degrees,
      );
    });
  }

  void _reset() {
    setState(() => _transform = BackgroundImageTransform.identity);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: const Color(0xFF111318),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                  const Expanded(
                    child: Text(
                      '调整背景',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '恢复默认',
                    onPressed: _reset,
                    icon: const Icon(Icons.restart_alt_rounded),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(_transform),
                    child: const Text('完成'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _viewport = constraints.biggest;
                    return GestureDetector(
                      onScaleStart: _onScaleStart,
                      onScaleUpdate: _onScaleUpdate,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ColoredBox(
                          color: Colors.black,
                          child: TransformedBackgroundImage(
                            bytes: widget.bytes,
                            videoPath: widget.videoPath,
                            transform: _transform,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Text('缩放', style: TextStyle(color: Colors.white70)),
                      Expanded(
                        child: Slider(
                          value: _transform.scale,
                          min: 1,
                          max: 4,
                          divisions: 30,
                          onChanged: (value) {
                            setState(() {
                              _transform = _transform.copyWith(scale: value);
                            });
                          },
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        child: Text(
                          '${_transform.scale.toStringAsFixed(1)}×',
                          textAlign: TextAlign.end,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '逆时针旋转',
                        onPressed: () => _rotate(-90),
                        icon: const Icon(Icons.rotate_left_rounded),
                      ),
                      const SizedBox(width: 18),
                      IconButton(
                        tooltip: '顺时针旋转',
                        onPressed: () => _rotate(90),
                        icon: const Icon(Icons.rotate_right_rounded),
                      ),
                    ],
                  ),
                  const Text(
                    '拖动调整位置，双指可缩放与自由旋转',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
