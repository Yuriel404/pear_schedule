import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_page_route.dart';
import '../app/app_typography.dart';
import '../models/jwc_notice.dart';
import '../repositories/jwc_notices_repository.dart';
import '../services/jwc_notices_service.dart';
import '../widgets/app_content_skeleton.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/press_scale.dart';
import 'jwc_notice_webview_page.dart';
import 'jwc_notices_page.dart';

String _friendlyError(Object error) {
  if (error is JwcNoticesApiException) return error.message;
  return '$error';
}

/// 教务通知的一个栏目页：独立持有列表、分页、加载与错误状态。
///
/// 每个栏目常驻在 PageView 中，左右滑动切换时不丢滚动位置；冷启动先用缓存
/// 回显并在后台刷新数据源版本与第一页。
class JwcNoticeListPane extends StatefulWidget {
  const JwcNoticeListPane({
    super.key,
    required this.repository,
    required this.groupKey,
    required this.query,
    this.pageSize = 20,
    this.onRefreshSource,
    this.onClearSearch,
  });

  final JwcNoticesRepository repository;
  final String groupKey;
  final String query;
  final int pageSize;
  final Future<void> Function()? onRefreshSource;
  final VoidCallback? onClearSearch;

  @override
  State<JwcNoticeListPane> createState() => JwcNoticeListPaneState();
}

class JwcNoticeListPaneState extends State<JwcNoticeListPane>
    with AutomaticKeepAliveClientMixin {
  List<JwcNoticeSummary> _items = const [];
  int _total = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  int _token = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_onRepositoryChanged);
    _seedFromCache();
    unawaited(_reload(refreshSource: true));
  }

  @override
  void dispose() {
    widget.repository.removeListener(_onRepositoryChanged);
    super.dispose();
  }

  void _onRepositoryChanged() {
    if (mounted) setState(() {});
  }

  void _seedFromCache() {
    final cached = widget.repository.cachedPage(group: widget.groupKey);
    if (cached == null) return;
    _items = cached.items;
    _total = cached.total;
    _hasMore = cached.hasMore;
  }

  @override
  void didUpdateWidget(covariant JwcNoticeListPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupKey != widget.groupKey ||
        oldWidget.query != widget.query ||
        oldWidget.pageSize != widget.pageSize) {
      _token++;
      setState(() {
        _items = const [];
        _total = 0;
        _hasMore = false;
        _error = null;
        _loading = false;
        _loadingMore = false;
      });
      _seedFromCache();
      unawaited(_reload());
    }
  }

  Future<void> refreshFromUser() =>
      _reload(showToast: true, forceRefresh: true, refreshSource: true);

  Future<void> _reload({
    bool showToast = false,
    bool forceRefresh = false,
    bool refreshSource = false,
  }) async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
    });
    try {
      if (refreshSource) {
        try {
          await widget.onRefreshSource?.call();
        } catch (_) {
          // 数据源刷新失败时仍尝试用当前版本加载列表。
        }
        if (!mounted || token != _token) return;
      }
      final page = await widget.repository.loadPage(
        group: widget.groupKey,
        query: widget.query,
        limit: widget.pageSize,
        offset: 0,
        forceRefresh: forceRefresh,
      );
      if (!mounted || token != _token) return;
      setState(() {
        _items = page.items;
        _total = page.total;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      final message = _friendlyError(error);
      setState(() {
        _loading = false;
        if (_items.isEmpty) _error = message;
      });
      if (_items.isNotEmpty && showToast) {
        AppToast.show(context, '刷新失败：$message', error: true);
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final token = _token;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final page = await widget.repository.loadPage(
        group: widget.groupKey,
        query: widget.query,
        limit: widget.pageSize,
        offset: _items.length,
      );
      if (!mounted || token != _token) return;
      setState(() {
        _items = [..._items, ...page.items];
        _total = page.total;
        _hasMore = page.hasMore;
        _loadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loadingMore = false;
        _error = _friendlyError(error);
      });
    }
  }

  Future<void> _openDetail(JwcNoticeSummary item) async {
    unawaited(widget.repository.markRead(item.id));
    if (kIsWeb) {
      // Web 端只保留列表，点击直接新标签页打开学校原站，不请求详情。
      await openJwcOriginal(context, url: item.url, title: item.title);
      return;
    }
    await Navigator.of(context).push<void>(
      appPageRoute<void>(
        context: context,
        builder: (_) =>
            JwcNoticeDetailPage(repository: widget.repository, summary: item),
        settings: RouteSettings(name: '/jwc-notices/${item.id}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AppRefreshView(
      onRefresh: refreshFromUser,
      child: AppAnimatedContent(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _items.isEmpty) {
      return const AppContentListSkeleton(
        key: ValueKey('jwc-list-skeleton'),
        itemCount: 5,
      );
    }
    if (_error != null && _items.isEmpty) {
      return KeyedSubtree(
        key: const ValueKey('jwc-error'),
        child: _buildError(context),
      );
    }
    if (_items.isEmpty) {
      return KeyedSubtree(
        key: const ValueKey('jwc-empty'),
        child: _buildEmpty(context),
      );
    }
    return KeyedSubtree(
      key: ValueKey('jwc-content-${widget.groupKey}-${widget.query}'),
      child: Column(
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
                if (widget.query.isNotEmpty)
                  Flexible(
                    child: Text(
                      '“${widget.query}”',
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
              key: PageStorageKey(
                'jwc-list-${widget.groupKey}-${widget.query}',
              ),
              physics: const AlwaysScrollableScrollPhysics(),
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
                  return AppItemReveal(
                    key: ValueKey('jwc-notice-reveal-${item.id}'),
                    index: index,
                    child: _JwcNoticeCard(
                      key: ValueKey('jwc-notice-${item.id}'),
                      item: item,
                      isNew: widget.repository.isUnread(item.id),
                      onTap: () => unawaited(_openDetail(item)),
                    ),
                  );
                }
                return _buildFooter(context);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final hasKeyword = widget.query.isNotEmpty;
    return AppEmptyState(
      icon: Icons.campaign_outlined,
      title: hasKeyword ? '没有找到相关通知' : '暂无教务通知',
      message: hasKeyword ? '换个关键词试试' : '稍后再来看看',
      scrollable: true,
      actions: [
        if (hasKeyword)
          TextButton(
            onPressed: widget.onClearSearch,
            child: const Text('清空搜索'),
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
          onPressed: () => unawaited(_reload()),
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
            onPressed: () => unawaited(_loadMore()),
            child: const Text('加载失败，点此重试'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: () => unawaited(_loadMore()),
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
  });

  final JwcNoticeSummary item;
  final bool isNew;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final categoryLabel = item.categoryLabel.isEmpty
        ? item.group
        : item.categoryLabel;
    final radius = BorderRadius.circular(AppRadius.card);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: isNew
              ? BorderSide(color: accent.withValues(alpha: 0.35))
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: PressScale(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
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
                Wrap(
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
                            style: AppType.caption.copyWith(color: secondary),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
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
