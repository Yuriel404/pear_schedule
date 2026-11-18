import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/cached_image_store.dart';
import '../services/image_save_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';

/// 校园日历与地图的 CDN 图片；换图只需改这三处地址。
const _campusCalendarUrl =
    'https://course-cdn.njust.store/NJUSTSchedule/imgs/Calendar.jpg';
const _campusMapUrl =
    'https://course-cdn.njust.store/NJUSTSchedule/imgs/CampusMap.jpg';
const _campusMap2Url =
    'https://course-cdn.njust.store/NJUSTSchedule/imgs/CampusMap2.jpg';

/// 预览页双指捏合可放大的上限。
const _campusImageMaxScale = 5.0;

/// 预览页的解码取样倍率：放大到该倍率时仍是 1:1 像素，再往上会开始变软。
///
/// 取 3 时江阴地图解码开销约 25 MiB（原图 134.8 MiB）。
const _campusImageDecodedScale = 3.0;

class CampusToolsPage extends StatefulWidget {
  const CampusToolsPage({super.key});

  @override
  State<CampusToolsPage> createState() => _CampusToolsPageState();
}

/// 校历预览页：供设置页等外部入口直接打开，不必经过校园工具列表。
class CampusCalendarPage extends StatelessWidget {
  const CampusCalendarPage({super.key});

  @override
  Widget build(BuildContext context) {
    AppScope.maybeOf(context)?.diagnostics.addAction('打开图片预览', detail: '校历');
    return const _CampusImagePreviewPage(
      title: '校历',
      imageUrl: _campusCalendarUrl,
    );
  }
}

/// 把校园图片保存到相册；[context] 只用于 SnackBar 与诊断日志。
///
/// 不在这里做防重入：调用方（各页面实例）各自持有一个保存标志，
/// 避免不同页面实例之间互相阻塞。
Future<void> _saveCampusImageToGallery(
  BuildContext context, {
  required String title,
  required String url,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  // 诊断是旁路信息：即使宿主没有提供 AppScope，也不该影响保存本身。
  final diagnostics = AppScope.maybeOf(context)?.diagnostics;
  diagnostics?.addAction('保存图片到相册', detail: title);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text('正在保存「$title」…'),
      duration: const Duration(seconds: 2),
    ),
  );

  try {
    // 优先复用磁盘缓存，因此离线也能保存已看过的图片。
    final bytes = await loadCachedImageBytes(url);
    final result = await saveImageToGallery(
      bytes: bytes,
      fileName: buildImageSaveFileName(title: title, timestamp: DateTime.now()),
      sourceUrl: url,
    );
    if (!context.mounted) {
      return;
    }
    diagnostics?.addAction('保存图片到相册  完成', detail: '$title：${result.message}');
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(result.message),
        duration: const Duration(seconds: 5),
        // 带按钮时 persist 默认是 true（= 永不自动消失），这里显式关掉：
        // 保存结果只是回执，不该一直占着屏幕底部。
        persist: false,
        action: result.canOpen
            ? SnackBarAction(
                label: '打开',
                onPressed: () => openSavedImage(result),
              )
            : null,
      ),
    );
  } catch (error) {
    if (!context.mounted) {
      return;
    }
    diagnostics?.addAction(
      '保存图片到相册  失败',
      detail: '$title：${error.toString().replaceFirst('Exception: ', '')}',
      isError: true,
    );
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text('保存失败：$error')));
  }
}

class _CampusToolsPageState extends State<CampusToolsPage> {
  static const _images = <_CampusImageEntry>[
    _CampusImageEntry(
      title: '校历',
      url: _campusCalendarUrl,
      emptyHint: '请在 campus_tools_page.dart 中填写校历图片链接',
    ),
    _CampusImageEntry(
      title: '南京地图',
      url: _campusMapUrl,
      emptyHint: '请在 campus_tools_page.dart 中填写校园地图图片链接',
    ),
    _CampusImageEntry(
      title: '江阴地图',
      url: _campusMap2Url,
      emptyHint: '请在 campus_tools_page.dart 中填写校园地图图片链接',
    ),
  ];

  /// 递增后各卡片会重新读取图片。
  int _reloadToken = 0;

  /// 防止连续长按触发多次保存。
  bool _saving = false;

  /// 下拉刷新：强制重新拉取每张图片，再让卡片重新读取。
  ///
  /// 重新读取走的是刚写入的缓存，因此不会重复下载。
  Future<void> _handleRefresh() async {
    final messenger = ScaffoldMessenger.of(context);
    // 诊断是旁路信息：即使宿主没有提供 AppScope，也不该影响保存/刷新本身。
    final diagnostics = AppScope.maybeOf(context)?.diagnostics;
    final urls = _images
        .map((image) => image.url)
        .where((url) => url.trim().isNotEmpty)
        .toList();
    final succeeded = await Future.wait(urls.map(_refreshOne));
    if (!mounted) {
      return;
    }
    setState(() => _reloadToken++);

    final failedUrls = [
      for (var index = 0; index < urls.length; index++)
        if (!succeeded[index]) urls[index],
    ];
    diagnostics?.addAction(
      '下拉刷新校园工具图片',
      detail: failedUrls.isEmpty
          ? '${urls.length} 张全部刷新成功'
          : '${failedUrls.length}/${urls.length} 张失败：${failedUrls.join('、')}',
      isError: failedUrls.isNotEmpty,
    );
    if (failedUrls.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text('有 ${failedUrls.length} 张图片未刷新成功，请检查网络后重试')),
      );
    }
  }

  Future<bool> _refreshOne(String url) async {
    try {
      await loadCachedImageBytes(url, forceRefresh: true);
      return true;
    } catch (error) {
      debugPrint('[campus-tools] 刷新图片失败 $url：$error');
      return false;
    }
  }

  Future<void> _handleSave(_CampusImageEntry image) async {
    if (_saving) {
      return;
    }
    _saving = true;
    try {
      await _saveCampusImageToGallery(
        context,
        title: image.title,
        url: image.url,
      );
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('校园工具'),
        backgroundColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: _handleRefresh,
        child: ListView(
          // 内容不足一屏时也要能下拉。
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            16 + bottomSafePadding(context),
          ),
          children: [
            for (final image in _images) ...[
              _CampusToolImageCard(
                entry: image,
                reloadToken: _reloadToken,
                onSave: () => _handleSave(image),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              '下拉可刷新图片，长按图片可保存到相册；点开后可双指缩放',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CampusImageEntry {
  const _CampusImageEntry({
    required this.title,
    required this.url,
    required this.emptyHint,
  });

  final String title;
  final String url;
  final String emptyHint;
}

class _CampusToolImageCard extends StatelessWidget {
  const _CampusToolImageCard({
    required this.entry,
    required this.reloadToken,
    required this.onSave,
  });

  final _CampusImageEntry entry;
  final int reloadToken;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final hasUrl = entry.url.trim().isNotEmpty;
    final preview = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: DecoratedBox(
          decoration: BoxDecoration(color: AppColors.cardSoft(context)),
          child: hasUrl
              ? CachedNetworkImage(
                  url: entry.url,
                  reloadToken: reloadToken,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  placeholder: const Center(child: CircularProgressIndicator()),
                  errorBuilder: (context, error) {
                    return const _ImageMessage(message: '图片加载失败');
                  },
                )
              : _ImageMessage(message: entry.emptyHint),
        ),
      ),
    );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      // 整张卡片都可交互：点开预览，长按保存到相册。
      // 不再只把图片区域做成热区，避免长按标题或留白时没有反应。
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: hasUrl
              ? () {
                  AppScope.maybeOf(
                    context,
                  )?.diagnostics.addAction('打开图片预览', detail: entry.title);
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _CampusImagePreviewPage(
                        title: entry.title,
                        imageUrl: entry.url,
                      ),
                    ),
                  );
                }
              : null,
          onLongPress: hasUrl
              ? () {
                  HapticFeedback.mediumImpact();
                  onSave();
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 12),
                preview,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CampusImagePreviewPage extends StatefulWidget {
  const _CampusImagePreviewPage({required this.title, required this.imageUrl});

  final String title;
  final String imageUrl;

  @override
  State<_CampusImagePreviewPage> createState() =>
      _CampusImagePreviewPageState();
}

class _CampusImagePreviewPageState extends State<_CampusImagePreviewPage> {
  /// 防止连续长按 / 连点保存按钮触发多次保存。
  bool _saving = false;

  void _save() {
    if (_saving) {
      return;
    }
    _saving = true;
    HapticFeedback.mediumImpact();
    _saveCampusImageToGallery(
      context,
      title: widget.title,
      url: widget.imageUrl,
    ).whenComplete(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            onPressed: _save,
            icon: const Icon(Icons.save_alt),
            tooltip: '保存到相册',
          ),
        ],
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: AppColors.cardSoft(context),
        child: GestureDetector(
          // 预览页是看大图的地方，长按同样保存到相册。
          // opaque 让留白区域也能响应；长按与缩放/拖动靠手势竞技区分：
          // 按住不动由长按胜出，一有位移则交给 InteractiveViewer。
          behavior: HitTestBehavior.opaque,
          onLongPress: _save,
          child: InteractiveViewer(
            minScale: 1,
            maxScale: _campusImageMaxScale,
            // 放大后可以单指拖动查看局部。
            child: Center(
              child: CachedNetworkImage(
                url: widget.imageUrl,
                fit: BoxFit.contain,
                alignment: Alignment.center,
                decodedScale: _campusImageDecodedScale,
                placeholder: const Center(child: CircularProgressIndicator()),
                errorBuilder: (context, error) {
                  return const _ImageMessage(message: '图片加载失败');
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageMessage extends StatelessWidget {
  const _ImageMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }
}
