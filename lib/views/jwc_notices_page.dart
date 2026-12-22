import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/runtime_support.dart';
import '../models/jwc_notice.dart';
import '../models/jwc_notice_content.dart';
import '../repositories/jwc_notices_repository.dart';
import '../services/external_link_service.dart';
import '../services/jwc_attachment_opener.dart';
import '../services/jwc_notices_service.dart';
import '../widgets/app_column_pager.dart';
import '../widgets/app_content_skeleton.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_field.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/image_preview_dialog.dart';
import '../widgets/jwc_notice_table_view.dart';
import '../widgets/jwc_pdf_preview.dart';
import 'jwc_notice_webview_page.dart';
import 'jwc_notices_pane.dart';

const int _jwcNoticePageSize = 20;

enum _AttachmentAction { previewPdf, downloadAndOpen, openInBrowser }

enum _JwcDetailMenuAction { share, viewOriginal }

class _JwcMenuRow extends StatelessWidget {
  const _JwcMenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
    );
  }
}

String _friendlyError(Object error) {
  if (error is JwcNoticesApiException) return error.message;
  return '$error';
}

/// 教务通知列表页（公开数据，不需要登录）。
///
/// 数据来自 `tools/njust-mirrors` 的只读接口；新通知以本地记录的未读 ID
/// 为准：首次打开只建立基线，之后检查到的新文章会带“新”标志与顶部横幅，
/// 打开详情或点“全部已读”后消失。
///
/// 多个栏目共用一套栏目标签，支持左右滑动切换；每个栏目独立分页、独立刷新，
/// 冷启动先展示本地缓存并在后台预取相邻栏目。
class JwcNoticesPage extends StatefulWidget {
  const JwcNoticesPage({super.key, this.repository});

  /// 供测试注入。
  final JwcNoticesRepository? repository;

  @override
  State<JwcNoticesPage> createState() => _JwcNoticesPageState();
}

class _JwcNoticesPageState extends State<JwcNoticesPage> {
  late final JwcNoticesRepository _repository =
      widget.repository ?? AppScope.of(context).jwcNotices;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _searchOpen = false;
  String _query = '';
  String _selectedGroup = '';
  List<JwcNoticeGroup> _groups = const [];
  Future<void>? _sourceTask;

  @override
  void initState() {
    super.initState();
    _repository.addListener(_onRepositoryChanged);
    final cached = _repository.cachedSource;
    if (cached != null) _groups = cached.groups;
    _preloadAround(_selectedGroup);
    unawaited(_refreshSource());
  }

  @override
  void dispose() {
    _repository.removeListener(_onRepositoryChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onRepositoryChanged() {
    if (mounted) setState(() {});
  }

  Future<JwcNoticesCheckResult?> _checkNewSafe({
    bool refreshSource = true,
  }) async {
    try {
      return await _repository.checkForNew(refreshSource: refreshSource);
    } catch (_) {
      // 新通知检测失败不阻塞列表；可能是服务未启动或暂时无网络。
      return null;
    }
  }

  Future<void> _refreshSource({bool showToast = true}) {
    final running = _sourceTask;
    if (running != null) return running;
    final future = _runRefreshSource(showToast);
    _sourceTask = future;
    future.whenComplete(() {
      if (identical(_sourceTask, future)) _sourceTask = null;
    });
    return future;
  }

  Future<void> _runRefreshSource(bool showToast) async {
    try {
      final source = await _repository.fetchSource();
      if (!mounted) return;
      final keys = {for (final group in source.groups) group.key};
      setState(() {
        _groups = source.groups;
        if (_selectedGroup.isNotEmpty && !keys.contains(_selectedGroup)) {
          _selectedGroup = '';
        }
      });
      _preloadAround(_selectedGroup);
      final check = await _checkNewSafe(refreshSource: false);
      if (!mounted || check == null) return;
      if (check.newCount > 0 && showToast) {
        AppToast.show(context, '发现 ${check.newCount} 条新通知');
      }
    } catch (error) {
      if (!mounted) return;
      if (_groups.isEmpty && showToast) {
        AppToast.show(context, '刷新失败：${_friendlyError(error)}', error: true);
      }
    }
  }

  void _preloadAround(String groupKey) {
    final keys = <String>['', for (final group in _groups) group.key];
    final index = keys.indexOf(groupKey);
    if (index < 0) return;
    unawaited(() async {
      if (index > 0) {
        await _repository.preloadFirstPage(group: keys[index - 1]);
      }
      if (index + 1 < keys.length) {
        await _repository.preloadFirstPage(group: keys[index + 1]);
      }
    }());
  }

  void _selectGroup(String key) {
    if (key == _selectedGroup) return;
    setState(() => _selectedGroup = key);
    _preloadAround(key);
  }

  void _toggleSearch() {
    setState(() => _searchOpen = !_searchOpen);
    if (_searchOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    } else {
      _searchFocus.unfocus();
    }
  }

  void _submitSearch(String value) {
    FocusScope.of(context).unfocus();
    final keyword = value.trim();
    setState(() {
      _searchOpen = false;
      _query = keyword;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    if (_query.isEmpty) {
      setState(() {});
      return;
    }
    setState(() => _query = '');
  }

  Future<void> _markAllRead() async {
    final cleared = await _repository.markAllRead();
    if (!mounted || cleared == 0) return;
    AppToast.show(context, '已全部标为已读');
  }

  @override
  Widget build(BuildContext context) {
    final unread = _repository.unreadCount;
    final tabs = <AppColumnTab>[
      const AppColumnTab(key: '', label: '全部'),
      for (final group in _groups)
        AppColumnTab(key: group.key, label: group.name),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('教务通知'),
        actions: [
          IconButton(
            tooltip: _searchOpen ? '收起搜索' : '搜索',
            icon: Icon(
              _searchOpen ? Icons.search_off_rounded : Icons.search_rounded,
            ),
            onPressed: _toggleSearch,
          ),
        ],
      ),
      body: AppPageBody(
        maxWidth: 840,
        child: Column(
          children: [
            if (_searchOpen) _buildSearchField(context),
            Expanded(
              child: AppColumnPager(
                tabs: tabs,
                selectedKey: _selectedGroup,
                onSelected: _selectGroup,
                header: unread > 0 ? _buildNewBanner(context, unread) : null,
                itemBuilder: (context, tab, index) => JwcNoticeListPane(
                  key: ValueKey(
                    'jwc-pane-${tab.key.isEmpty ? 'all' : tab.key}',
                  ),
                  repository: _repository,
                  groupKey: tab.key,
                  query: _query,
                  pageSize: _jwcNoticePageSize,
                  onRefreshSource: () => _refreshSource(),
                  onClearSearch: _clearSearch,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: AppTextField(
              controller: _searchController,
              hintText: '搜索标题、正文或附件',
              prefixIcon: Icons.search_rounded,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: _submitSearch,
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: _clearSearch,
                    ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: () => _submitSearch(_searchController.text),
            child: const Text('搜索'),
          ),
        ],
      ),
    );
  }

  Widget _buildNewBanner(BuildContext context, int unread) {
    final accent = AppColors.accentDeep(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.22)),
        ),
        child: Row(
          children: [
            Icon(Icons.campaign_rounded, size: 18, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '有 $unread 条新通知待查看',
                style: AppType.secondary.copyWith(
                  color: AppColors.textPrimary(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () => unawaited(_markAllRead()),
              style: TextButton.styleFrom(
                foregroundColor: accent,
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('全部已读'),
            ),
          ],
        ),
      ),
    );
  }
}

class _JwcMetaPill extends StatelessWidget {
  const _JwcMetaPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Text(
        '$label：$value',
        style: AppType.caption.copyWith(
          color: AppColors.textSecondary(context),
        ),
      ),
    );
  }
}

/// 通知详情页。标题与日期先用列表数据展示，正文、附件与发布信息按需加载。
class JwcNoticeDetailPage extends StatefulWidget {
  const JwcNoticeDetailPage({
    super.key,
    required this.repository,
    required this.summary,
  });

  final JwcNoticesRepository repository;
  final JwcNoticeSummary summary;

  @override
  State<JwcNoticeDetailPage> createState() => _JwcNoticeDetailPageState();
}

class _JwcNoticeDetailPageState extends State<JwcNoticeDetailPage> {
  JwcNoticeDetail? _detail;
  String? _error;
  bool _loading = true;
  String? _openingAttachment;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await widget.repository.loadDetail(widget.summary.id);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  String _sourceUrl(JwcNoticeDetail? detail) {
    final detailUrl = detail?.url.trim() ?? '';
    if (detailUrl.isNotEmpty) return detailUrl;
    return widget.summary.url.trim();
  }

  Future<void> _openUrl(String raw) async {
    final value = raw.trim();
    final uri = Uri.tryParse(value);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      if (mounted) AppToast.show(context, '链接无效，无法打开', error: true);
      return;
    }
    final opened = await ExternalLinkService().open(uri);
    if (!opened && mounted) {
      AppToast.show(context, '无法打开链接，请稍后重试', error: true);
    }
  }

  Future<void> _openOriginal(String raw) async {
    await openJwcOriginal(
      context,
      url: raw.trim(),
      title: widget.summary.title,
    );
  }

  Future<void> _shareOriginal(String raw) async {
    final url = raw.trim();
    if (url.isEmpty) return;
    try {
      await SharePlus.instance.share(
        ShareParams(text: url, subject: widget.summary.title),
      );
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '分享失败，请稍后重试', error: true);
      }
    }
  }

  bool _isImageAttachment(String name, Uri uri) {
    const imageExtensions = ['.jpg', '.jpeg', '.png', '.gif', '.webp'];
    final candidates = [name.toLowerCase(), uri.path.toLowerCase()];
    for (final candidate in candidates) {
      final path = candidate.split('/').last;
      for (final extension in imageExtensions) {
        if (path.endsWith(extension)) return true;
      }
    }
    return false;
  }

  Future<void> _openAttachment(JwcNoticeAttachment attachment) async {
    final url = widget.repository.attachmentUrl(attachment).trim();
    final name = attachment.name.trim().isEmpty ? '附件' : attachment.name.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      if (mounted) AppToast.show(context, '附件地址不可用', error: true);
      return;
    }

    if (_isImageAttachment(name, uri)) {
      try {
        await showImagePreview(context, url: url, title: name);
      } catch (_) {
        if (mounted) AppToast.show(context, '图片加载失败', error: true);
      }
      return;
    }

    if (_openingAttachment != null) return;
    final accent = AppColors.accentDeep(context);
    final isPdf = _isPdfPath(name) || _isPdfPath(url);
    final action = await showModalBottomSheet<_AttachmentAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.attach_file_rounded, color: accent),
                title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: const Text('通知附件'),
              ),
              const Divider(height: 1),
              if (isPdf)
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: const Text('应用内预览'),
                  subtitle: const Text('使用 App 内 PDF 阅读器'),
                  onTap: () => Navigator.of(
                    sheetContext,
                  ).pop(_AttachmentAction.previewPdf),
                ),
              ListTile(
                leading: const Icon(Icons.download_rounded),
                title: const Text('用其他应用打开'),
                subtitle: const Text('下载后弹出系统应用选择器'),
                enabled: RuntimeSupport.supportsFileOpen,
                onTap: RuntimeSupport.supportsFileOpen
                    ? () => Navigator.of(
                        sheetContext,
                      ).pop(_AttachmentAction.downloadAndOpen)
                    : null,
              ),
              ListTile(
                leading: const Icon(Icons.open_in_browser_rounded),
                title: const Text('在浏览器中打开'),
                subtitle: const Text('使用系统浏览器或下载管理器'),
                onTap: () => Navigator.of(
                  sheetContext,
                ).pop(_AttachmentAction.openInBrowser),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == _AttachmentAction.previewPdf) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => JwcPdfViewerPage(title: name, url: url),
        ),
      );
      return;
    }
    if (action == _AttachmentAction.openInBrowser) {
      await _openUrl(url);
      return;
    }
    if (!RuntimeSupport.supportsFileOpen) {
      _showAttachmentBrowserFallback(url, message: '当前平台不支持直接打开附件');
      return;
    }
    await _downloadAndOpenAttachment(url, name);
  }

  void _showAttachmentBrowserFallback(String url, {required String message}) {
    if (!mounted) return;
    AppToast.show(
      context,
      message,
      error: true,
      action: SnackBarAction(
        label: '浏览器打开',
        onPressed: () => unawaited(_openUrl(url)),
      ),
    );
  }

  Future<void> _downloadAndOpenAttachment(String url, String name) async {
    if (_openingAttachment != null) return;
    final progress = ValueNotifier<double?>(null);
    final navigator = Navigator.of(context, rootNavigator: true);
    var dialogOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('正在下载附件'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 14),
                ValueListenableBuilder<double?>(
                  valueListenable: progress,
                  builder: (context, value, child) {
                    final percent = value == null
                        ? null
                        : '${(value * 100).clamp(0, 100).round()}%';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(value: value),
                        const SizedBox(height: 6),
                        Text(
                          percent == null ? '正在准备下载…' : '已下载 $percent',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    setState(() => _openingAttachment = url);
    var opened = false;
    try {
      opened = await openJwcAttachmentNatively(
        url: url,
        fileName: name,
        onProgress: (value) {
          progress.value = value;
        },
      );
    } catch (_) {
      opened = false;
    } finally {
      if (dialogOpen) {
        try {
          navigator.pop();
        } catch (_) {}
        dialogOpen = false;
      }
      if (mounted) setState(() => _openingAttachment = null);
      // 等弹窗退场动画结束后再释放进度值，避免退场帧仍监听已 dispose 的 notifier。
      unawaited(
        Future<void>.delayed(
          const Duration(milliseconds: 800),
          progress.dispose,
        ),
      );
    }
    if (!mounted) return;
    if (opened) {
      AppToast.show(context, '附件已打开');
      return;
    }
    _showAttachmentBrowserFallback(url, message: '附件下载失败或无法用系统应用打开');
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final sourceUrl = _sourceUrl(detail);
    return Scaffold(
      appBar: AppBar(
        title: const Text('通知详情'),
        actions: [
          PopupMenuButton<_JwcDetailMenuAction>(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) {
              switch (action) {
                case _JwcDetailMenuAction.share:
                  unawaited(_shareOriginal(sourceUrl));
                case _JwcDetailMenuAction.viewOriginal:
                  unawaited(_openOriginal(sourceUrl));
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _JwcDetailMenuAction.share,
                enabled: sourceUrl.isNotEmpty,
                child: const _JwcMenuRow(
                  icon: Icons.share_outlined,
                  label: '分享',
                ),
              ),
              PopupMenuItem(
                value: _JwcDetailMenuAction.viewOriginal,
                enabled: sourceUrl.isNotEmpty,
                child: const _JwcMenuRow(
                  icon: Icons.open_in_new_rounded,
                  label: '查看原文',
                ),
              ),
            ],
          ),
        ],
      ),
      body: AppPageBody(
        maxWidth: 720,
        child: AppAnimatedContent(
          child: _loading && detail == null
              ? const AppArticleSkeleton(key: ValueKey('jwc-article-skeleton'))
              : _error != null && detail == null
              ? KeyedSubtree(
                  key: const ValueKey('jwc-detail-error'),
                  child: _buildError(context, sourceUrl),
                )
              : AppRefreshView(
                  key: ValueKey('jwc-detail-content-${widget.summary.id}'),
                  onRefresh: _load,
                  child: _buildDetail(context, detail!),
                ),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context, String sourceUrl) {
    return AppEmptyState(
      icon: Icons.cloud_off_rounded,
      title: '详情加载失败',
      message: _error ?? '请检查网络后重试',
      scrollable: true,
      actions: [
        FilledButton.icon(
          onPressed: () => unawaited(_load()),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('重试'),
        ),
        if (sourceUrl.isNotEmpty)
          TextButton(
            onPressed: () => unawaited(_openOriginal(sourceUrl)),
            child: const Text('查看原文'),
          ),
      ],
    );
  }

  Widget _buildDetail(BuildContext context, JwcNoticeDetail detail) {
    final contentText = detail.contentText.trim();
    final contentBlocks = parseJwcNoticeContent(detail.contentHtml);
    final metaEntries = [
      for (final entry in detail.meta.entries)
        if (entry.key.trim().isNotEmpty && entry.value.trim().isNotEmpty) entry,
    ];
    final attachments = detail.attachments;
    final sourceUrl = detail.url.trim();

    return SelectionArea(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          96 + bottomSafePadding(context),
        ),
        children: [
          Text(
            detail.title,
            style: AppType.section.copyWith(
              height: 1.35,
              color: AppColors.textPrimary(context),
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (metaEntries.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final entry in metaEntries)
                  _JwcMetaPill(label: entry.key, value: entry.value),
              ],
            ),
          ],
          const SizedBox(height: 14),
          AppSectionCard(
            padding: const EdgeInsets.all(16),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            child: _buildContentBody(
              context,
              detail,
              contentBlocks,
              contentText,
            ),
          ),
          if (attachments.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppSectionCard(
              title: '附件',
              density: AppSectionDensity.compact,
              child: Column(
                children: [
                  for (final attachment in attachments)
                    Builder(
                      builder: (context) {
                        final url = widget.repository.attachmentUrl(attachment);
                        return _JwcAttachmentTile(
                          name: attachment.name.isEmpty
                              ? '附件'
                              : attachment.name,
                          busy: _openingAttachment == url,
                          onTap: () => unawaited(_openAttachment(attachment)),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: sourceUrl.isEmpty
                  ? null
                  : () => unawaited(_openOriginal(sourceUrl)),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('查看原文'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContentBody(
    BuildContext context,
    JwcNoticeDetail detail,
    List<JwcNoticeContentBlock> blocks,
    String contentText,
  ) {
    if (blocks.isEmpty) {
      if (contentText.isNotEmpty) {
        return Text(
          contentText,
          style: AppType.body.copyWith(
            height: 1.8,
            color: AppColors.textPrimary(context),
          ),
        );
      }
      // 兼容尚未生成正文 PDF 占位标记的旧快照：纯 PDF 通知仍直接显示 PDF 预览。
      final fallbackPdfs = <Widget>[];
      for (final attachment in detail.attachments) {
        final url = widget.repository.attachmentUrl(attachment).trim();
        final name = attachment.name.trim();
        if (_isPdfPath(url) || _isPdfPath(name)) {
          fallbackPdfs.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: JwcPdfPreview(
                url: url,
                title: name.isEmpty ? 'PDF 文档' : name,
              ),
            ),
          );
        }
      }
      if (fallbackPdfs.isNotEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: fallbackPdfs,
        );
      }
      return _buildNoContentNotice(context, detail);
    }

    final bodyStyle = AppType.body.copyWith(
      height: 1.8,
      color: AppColors.textPrimary(context),
    );
    final children = <Widget>[];
    for (final block in blocks) {
      if (block is JwcNoticeTextBlock) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 10));
        children.add(_buildTextParagraphs(context, block.text, bodyStyle));
      } else if (block is JwcNoticeTableBlock) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 10));
        children.add(JwcNoticeTableView(table: block.table));
      } else if (block is JwcNoticeImageBlock) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 10));
        children.add(
          _JwcInlineImage(
            url: block.url,
            title: block.alt.isEmpty ? '正文图片' : block.alt,
          ),
        );
      } else if (block is JwcNoticePdfBlock) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 10));
        children.add(
          JwcPdfPreview(
            url: block.url,
            title: block.title.isEmpty ? 'PDF 文档' : block.title,
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  bool _isPdfPath(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    return (uri?.path ?? trimmed).toLowerCase().endsWith('.pdf');
  }

  Widget _buildTextParagraphs(
    BuildContext context,
    String text,
    TextStyle style,
  ) {
    final paragraphs = text
        .split(RegExp(r'\n\s*\n'))
        .map((paragraph) => paragraph.trim())
        .where((paragraph) => paragraph.isNotEmpty)
        .toList(growable: false);
    if (paragraphs.isEmpty) return const SizedBox.shrink();
    if (paragraphs.length == 1) {
      return Text(paragraphs.first, style: style);
    }
    final children = <Widget>[];
    for (var index = 0; index < paragraphs.length; index++) {
      if (index > 0) children.add(const SizedBox(height: AppSpacing.lg));
      children.add(Text(paragraphs[index], style: style));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildNoContentNotice(BuildContext context, JwcNoticeDetail detail) {
    final secondary = AppColors.textSecondary(context);
    String message;
    if (!detail.hasDetail) {
      switch (detail.detailStatus) {
        case 'external':
          message = '这条通知来自学院或其他子站，当前仅收录了列表信息和原文地址。点击「打开原文」查看完整内容。';
          break;
        case 'failed':
          message = '正文暂未抓取成功，服务端稍后会自动重试；也可以点击「打开原文」查看。';
          break;
        default:
          message = '正文尚未抓取，你可以稍后重试或点击「打开原文」查看。';
          break;
      }
    } else if (detail.attachments.isNotEmpty) {
      message = '本条通知的正文为附件，请通过下方附件查看。';
    } else {
      message = '详情已抓取，但正文内容为空。点击「打开原文」查看。';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: AppType.bodyDense.copyWith(color: secondary, height: 1.6),
      ),
    );
  }
}

class _JwcAttachmentTile extends StatelessWidget {
  const _JwcAttachmentTile({
    required this.name,
    required this.onTap,
    this.busy = false,
  });

  final String name;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.medium),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.attach_file_rounded, size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption.copyWith(
                      height: 1.4,
                      color: accent,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (busy)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  )
                else
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 16,
                    color: AppColors.textSecondary(context),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 原生详情页的正文图片缩略图：按正文顺序展示，点击进入全屏查看器。
class _JwcInlineImage extends StatelessWidget {
  const _JwcInlineImage({required this.url, required this.title});

  final String url;
  final String title;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(showImagePreview(context, url: url, title: title)),
      child: SizedBox(
        width: double.infinity,
        height: 220,
        child: CachedNetworkImage(
          url: url,
          fit: BoxFit.contain,
          placeholder: const Center(child: CircularProgressIndicator()),
          errorBuilder: (context, error) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.broken_image_outlined,
                  color: AppColors.textSecondary(context),
                ),
                const SizedBox(height: 6),
                Text(
                  '图片加载失败',
                  style: AppType.caption.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
