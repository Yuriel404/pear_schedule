import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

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
import '../widgets/app_empty_state.dart';
import '../widgets/app_field.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_soft_panel.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/image_preview_dialog.dart';
import '../widgets/jwc_notice_table_view.dart';
import '../widgets/jwc_pdf_preview.dart';
import '../widgets/list_skeleton.dart';
import 'jwc_notice_webview_page.dart';

const int _jwcNoticePageSize = 20;

enum _AttachmentAction { previewPdf, downloadAndOpen, openInBrowser }

String _friendlyError(Object error) {
  if (error is JwcNoticesApiException) return error.message;
  return '$error';
}

/// 教务通知列表页（公开数据，不需要登录）。
///
/// 数据来自 `tools/njust-mirrors` 的只读接口；新通知以本地记录的未读 ID
/// 为准：首次打开只建立基线，之后检查到的新文章会带“新”标志与顶部横幅，
/// 打开详情或点“全部已读”后消失。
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
  List<JwcNoticeSummary> _items = const [];
  int _total = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  int _listToken = 0;

  @override
  void initState() {
    super.initState();
    _repository.addListener(_onRepositoryChanged);
    unawaited(_refresh());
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

  Future<void> _refresh() async {
    if (_loading) return;
    final token = ++_listToken;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final source = await _repository.fetchSource();
      if (!mounted || token != _listToken) return;
      if (_selectedGroup.isNotEmpty &&
          !source.groups.any((group) => group.key == _selectedGroup)) {
        _selectedGroup = '';
      }
      // 源目录请求已刷新 generated_at 版本，后续列表与新通知检查共享同一 v。
      final checkFuture = _checkNewSafe(refreshSource: false);
      final page = await _repository.loadPage(
        group: _selectedGroup,
        query: _query,
        limit: _jwcNoticePageSize,
        offset: 0,
      );
      if (!mounted || token != _listToken) return;
      setState(() {
        _groups = source.groups;
        _items = page.items;
        _total = page.total;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
      final check = await checkFuture;
      if (!mounted || token != _listToken) return;
      if (check != null && check.newCount > 0) {
        AppToast.show(context, '发现 ${check.newCount} 条新通知');
      }
    } catch (error) {
      if (!mounted || token != _listToken) return;
      final message = _friendlyError(error);
      setState(() {
        _loading = false;
        if (_items.isEmpty) _error = message;
      });
      if (_items.isNotEmpty) {
        AppToast.show(context, '刷新失败：$message', error: true);
      }
    }
  }

  Future<void> _loadList({bool reset = false}) async {
    if (reset) {
      final token = ++_listToken;
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _items = const [];
        _total = 0;
        _hasMore = false;
      });
      try {
        final page = await _repository.loadPage(
          group: _selectedGroup,
          query: _query,
          limit: _jwcNoticePageSize,
          offset: 0,
        );
        if (!mounted || token != _listToken) return;
        setState(() {
          _items = page.items;
          _total = page.total;
          _hasMore = page.hasMore;
          _loading = false;
          _error = null;
        });
      } catch (error) {
        if (!mounted || token != _listToken) return;
        setState(() {
          _loading = false;
          _error = _friendlyError(error);
        });
      }
      return;
    }

    if (_loading || _loadingMore || !_hasMore) return;
    final token = _listToken;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final page = await _repository.loadPage(
        group: _selectedGroup,
        query: _query,
        limit: _jwcNoticePageSize,
        offset: _items.length,
      );
      if (!mounted || token != _listToken) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
        _hasMore = page.hasMore;
        _loadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || token != _listToken) return;
      setState(() {
        _loadingMore = false;
        _error = _friendlyError(error);
      });
    }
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
    unawaited(_loadList(reset: true));
  }

  void _clearSearch() {
    _searchController.clear();
    if (_query.isEmpty) {
      setState(() {});
      return;
    }
    setState(() => _query = '');
    unawaited(_loadList(reset: true));
  }

  void _selectGroup(String key) {
    if (_loading || key == _selectedGroup) return;
    setState(() => _selectedGroup = key);
    unawaited(_loadList(reset: true));
  }

  Future<void> _markAllRead() async {
    final cleared = await _repository.markAllRead();
    if (!mounted || cleared == 0) return;
    AppToast.show(context, '已全部标为已读');
  }

  Future<void> _openDetail(JwcNoticeSummary item) async {
    unawaited(_repository.markRead(item.id));
    if (kIsWeb) {
      // Web 端只保留列表，点击直接新标签页打开学校原站，不请求详情。
      await openJwcOriginal(context, url: item.url, title: item.title);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            JwcNoticeDetailPage(repository: _repository, summary: item),
        settings: RouteSettings(name: '/jwc-notices/${item.id}'),
      ),
    );
  }

  Future<void> _openOriginalFromList(JwcNoticeSummary item) async {
    unawaited(_repository.markRead(item.id));
    await openJwcOriginal(context, url: item.url, title: item.title);
  }

  @override
  Widget build(BuildContext context) {
    final unread = _repository.unreadCount;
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
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => unawaited(_refresh()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AppPageBody(
        maxWidth: 840,
        child: SizedBox.expand(
          child: Column(
            children: [
              if (_searchOpen) _buildSearchField(context),
              _buildGroupBar(context),
              if (unread > 0) _buildNewBanner(context, unread),
              Expanded(child: _buildBody(context)),
            ],
          ),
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
            onPressed: _loading
                ? null
                : () => _submitSearch(_searchController.text),
            child: const Text('搜索'),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupBar(BuildContext context) {
    final selected = AppColors.accentDeep(context);
    final options = <({String key, String label})>[
      (key: '', label: '全部'),
      for (final group in _groups) (key: group.key, label: group.name),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Row(
        children: [
          for (final option in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(option.label),
                selected: option.key == _selectedGroup,
                onSelected: (_) => _selectGroup(option.key),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                labelStyle: AppType.caption.copyWith(
                  fontWeight: option.key == _selectedGroup
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: option.key == _selectedGroup
                      ? selected
                      : AppColors.textPrimary(context),
                ),
                backgroundColor: AppColors.cardSoft(context),
                selectedColor: selected.withValues(alpha: 0.12),
                side: BorderSide(
                  color: option.key == _selectedGroup
                      ? selected.withValues(alpha: 0.35)
                      : AppColors.divider(context),
                ),
              ),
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

  Widget _buildBody(BuildContext context) {
    if (_loading && _items.isEmpty) {
      return const ListSkeleton(itemCount: 5);
    }
    if (_error != null && _items.isEmpty) {
      return _buildError(context);
    }
    if (_items.isEmpty) {
      return _buildEmpty(context);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: Row(
            children: [
              Text(
                '共 $_total 条',
                style: AppType.caption.copyWith(
                  color: AppColors.textSecondary(context),
                ),
              ),
              const Spacer(),
              if (_query.isNotEmpty)
                Flexible(
                  child: Text(
                    '“$_query”',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption.copyWith(
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              24 + bottomSafePadding(context),
            ),
            itemCount: _items.length + 1,
            itemBuilder: (context, index) {
              if (index < _items.length) {
                final item = _items[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _JwcNoticeCard(
                    key: ValueKey('jwc-notice-${item.id}'),
                    item: item,
                    isNew: _repository.isUnread(item.id),
                    onTap: () => unawaited(_openDetail(item)),
                    onOpenOriginal: kIsWeb
                        ? null
                        : () => unawaited(_openOriginalFromList(item)),
                  ),
                );
              }
              return _buildFooter(context);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final hasKeyword = _query.isNotEmpty;
    return AppEmptyState(
      icon: Icons.campaign_outlined,
      title: hasKeyword ? '没有找到相关通知' : '暂无教务通知',
      message: hasKeyword ? '换个关键词试试' : '稍后再来看看',
      scrollable: true,
      actions: [
        if (hasKeyword)
          TextButton(onPressed: _clearSearch, child: const Text('清空搜索')),
        if (!_loading)
          FilledButton.tonalIcon(
            onPressed: () => unawaited(_refresh()),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('刷新'),
          ),
      ],
    );
  }

  Widget _buildError(BuildContext context) {
    return AppEmptyState(
      icon: Icons.cloud_off_rounded,
      title: '加载失败',
      message: _error ?? '请检查网络后重试',
      scrollable: true,
      actions: [
        FilledButton.icon(
          onPressed: () => unawaited(_refresh()),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('重试'),
        ),
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    if (_loadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accentDeep(context),
            ),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: Text(
            '已显示全部 $_total 条',
            style: AppType.caption.copyWith(
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: TextButton(
            onPressed: () => unawaited(_loadList()),
            child: const Text('加载失败，点此重试'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: () => unawaited(_loadList()),
          icon: const Icon(Icons.expand_more_rounded, size: 18),
          label: const Text('加载更多'),
        ),
      ),
    );
  }
}

class _JwcNoticeCard extends StatelessWidget {
  const _JwcNoticeCard({
    super.key,
    required this.item,
    required this.isNew,
    required this.onTap,
    this.onOpenOriginal,
  });

  final JwcNoticeSummary item;
  final bool isNew;
  final VoidCallback onTap;

  /// 原生端列表直接查看原站的兜底入口；Web 端为 null。
  final VoidCallback? onOpenOriginal;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final summary = item.summary.trim();
    final categoryLabel = item.categoryLabel.isEmpty
        ? item.group
        : item.categoryLabel;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(16),
            border: isNew
                ? Border.all(color: accent.withValues(alpha: 0.35))
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isNew) ...[
                    _JwcMetaTag(label: '新', accent: accent),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      item.title,
                      style: AppType.bodyDense.copyWith(
                        height: 1.45,
                        fontWeight: isNew ? FontWeight.w700 : FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: secondary.withValues(alpha: 0.6),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (categoryLabel.isNotEmpty)
                          _JwcMetaTag(label: categoryLabel, accent: accent),
                        if (item.date.isNotEmpty)
                          Text(
                            item.date,
                            style: AppType.caption.copyWith(color: secondary),
                          ),
                        if (item.attachmentsCount > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.attach_file_rounded,
                                size: 13,
                                color: secondary,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '${item.attachmentsCount}',
                                style: AppType.caption.copyWith(
                                  color: secondary,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (onOpenOriginal != null)
                    TextButton(
                      onPressed: onOpenOriginal,
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('查看原文'),
                    ),
                ],
              ),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.caption.copyWith(
                    color: secondary,
                    height: 1.55,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _JwcMetaTag extends StatelessWidget {
  const _JwcMetaTag({required this.label, required this.accent});

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: AppType.micro.copyWith(
          color: accent,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}

class _JwcInfoChip extends StatelessWidget {
  const _JwcInfoChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.small),
        border: Border.all(
          color: AppColors.divider(context).withValues(alpha: 0.6),
          width: 0.5,
        ),
      ),
      child: Text(
        '$label：$value',
        style: AppType.caption.copyWith(
          color: AppColors.textPrimary(context),
          height: 1.35,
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
                title: const Text('下载并打开'),
                subtitle: const Text('下载到临时目录后交给系统应用打开'),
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
          IconButton(
            tooltip: '查看原文',
            onPressed: sourceUrl.isEmpty
                ? null
                : () => unawaited(_openOriginal(sourceUrl)),
            icon: const Icon(Icons.open_in_new_rounded),
          ),
        ],
      ),
      body: AppPageBody(
        maxWidth: 840,
        child: _loading && detail == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null && detail == null
            ? _buildError(context, sourceUrl)
            : _buildDetail(context, detail!),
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
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final categoryLabel = detail.categoryLabel.isEmpty
        ? detail.group
        : detail.categoryLabel;
    final contentText = detail.contentText.trim();
    final contentBlocks = parseJwcNoticeContent(detail.contentHtml);
    final metaEntries = [
      for (final entry in detail.meta.entries)
        if (entry.key.trim().isNotEmpty && entry.value.trim().isNotEmpty) entry,
    ];
    final attachments = detail.attachments;
    final sourceUrl = detail.url.trim();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xxxl + bottomSafePadding(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(
            detail.title,
            style: AppType.section.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: AppColors.textPrimary(context),
            ),
          ),
          if (categoryLabel.isNotEmpty ||
              detail.date.isNotEmpty ||
              metaEntries.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            if (metaEntries.isNotEmpty) ...[
              Text(
                '发布信息',
                style: AppType.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: secondary,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (categoryLabel.isNotEmpty)
                  _JwcMetaTag(label: categoryLabel, accent: accent),
                if (detail.date.isNotEmpty)
                  Text(
                    detail.date,
                    style: AppType.caption.copyWith(color: secondary),
                  ),
                for (final entry in metaEntries)
                  _JwcInfoChip(label: entry.key, value: entry.value),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppSectionCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            child: _buildContentBody(
              context,
              detail,
              contentBlocks,
              contentText,
            ),
          ),
          if (attachments.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            AppSectionCard(
              title: '附件（${attachments.length}）',
              density: AppSectionDensity.compact,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
          const SizedBox(height: AppSpacing.lg),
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
        return SelectableText(
          contentText,
          style: AppType.body.copyWith(
            height: 1.75,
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
      height: 1.75,
      color: AppColors.textPrimary(context),
    );
    final children = <Widget>[];
    for (final block in blocks) {
      if (block is JwcNoticeTextBlock) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 10));
        children.add(SelectableText(block.text, style: bodyStyle));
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
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppSoftPanel(
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            onTap: busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 11,
              ),
              child: Row(
                children: [
                  Icon(Icons.attach_file_rounded, size: 18, color: accent),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.bodyDense.copyWith(
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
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
    return AppSoftPanel(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () =>
              unawaited(showImagePreview(context, url: url, title: title)),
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
        ),
      ),
    );
  }
}
