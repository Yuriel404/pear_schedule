import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_page_route.dart';
import '../app/app_typography.dart';
import '../models/employment_info.dart';
import '../repositories/employment_repository.dart';
import '../widgets/app_content_skeleton.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/press_scale.dart';
import 'employment_info_page.dart';

/// 就业信息的一个栏目页：独立持有列表、分页、加载与错误状态。
///
/// 每个栏目常驻在 PageView 中，左右滑动切换时不丢滚动位置；冷启动先用本地
/// 第一页缓存回显，再静默请求网络刷新。
class EmploymentColumnPane extends StatefulWidget {
  const EmploymentColumnPane({
    super.key,
    required this.repository,
    required this.column,
    required this.keyword,
    this.onClearSearch,
  });

  final EmploymentRepository repository;
  final EmploymentColumn column;
  final String keyword;

  /// 空态里「清空搜索」的父级动作。
  final VoidCallback? onClearSearch;

  @override
  State<EmploymentColumnPane> createState() => EmploymentColumnPaneState();
}

class EmploymentColumnPaneState extends State<EmploymentColumnPane>
    with AutomaticKeepAliveClientMixin {
  List<EmploymentItem> _items = const [];
  EmploymentPage? _page;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  int _token = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _seedFromCache();
    unawaited(_reload());
  }

  void _seedFromCache() {
    final cached = widget.repository.cachedPage(widget.column);
    if (cached == null) return;
    _items = cached.records;
    _page = cached;
  }

  @override
  void didUpdateWidget(covariant EmploymentColumnPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keyword != widget.keyword) {
      _token++;
      setState(() {
        _items = const [];
        _page = null;
        _error = null;
        _loading = false;
        _loadingMore = false;
      });
      unawaited(_reload());
    }
  }

  Future<void> refreshFromUser() => _reload(showToast: true);

  Future<void> _reload({bool showToast = false}) async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
    });
    try {
      final result = await widget.repository.loadPage(
        widget.column,
        page: 1,
        keyword: widget.keyword,
      );
      if (!mounted || token != _token) return;
      setState(() {
        _items = result.records;
        _page = result;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      final message = '$error';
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
    if (_loading || _loadingMore || _page?.hasMore != true) return;
    final token = _token;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final result = await widget.repository.loadPage(
        widget.column,
        page: (_page?.page ?? 1) + 1,
        keyword: widget.keyword,
      );
      if (!mounted || token != _token) return;
      setState(() {
        _items = [..._items, ...result.records];
        _page = result;
        _error = null;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _loadingMore = false;
        _error = '$error';
      });
    }
  }

  void _openDetail(BuildContext context, EmploymentItem item) {
    unawaited(
      Navigator.of(context).push<void>(
        appPageRoute<void>(
          context: context,
          builder: (_) => EmploymentDetailPage(
            repository: widget.repository,
            column: item.column,
            id: item.id,
            item: item,
          ),
          settings: RouteSettings(name: '/employment-detail/${item.column.id}'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AppRefreshView(
      onRefresh: () => _reload(showToast: true),
      child: AppAnimatedContent(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _items.isEmpty) {
      return const AppContentListSkeleton(
        key: ValueKey('employment-list-skeleton'),
        itemCount: 5,
        showLead: true,
      );
    }
    if (_error != null && _items.isEmpty) {
      return KeyedSubtree(
        key: const ValueKey('employment-error'),
        child: _buildError(context),
      );
    }
    if (_items.isEmpty) {
      return KeyedSubtree(
        key: const ValueKey('employment-empty'),
        child: _buildEmpty(context),
      );
    }
    return KeyedSubtree(
      key: ValueKey('employment-content-${widget.column.id}-${widget.keyword}'),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Row(
              children: [
                Text(
                  '共 ${_page?.total ?? _items.length} 条',
                  style: AppType.caption.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const Spacer(),
                if (widget.keyword.isNotEmpty)
                  Flexible(
                    child: Text(
                      '“${widget.keyword}”',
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
              key: PageStorageKey('employment-list-${widget.column.id}'),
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
                    key: ValueKey(
                      'employment-reveal-${item.column.id}-${item.id}',
                    ),
                    index: index,
                    child: EmploymentListCard(
                      key: ValueKey('employment-${item.column.id}-${item.id}'),
                      item: item,
                      onTap: () => _openDetail(context, item),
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
    final hasKeyword = widget.keyword.isNotEmpty;
    return AppEmptyState(
      icon: Icons.work_outline_rounded,
      title: hasKeyword
          ? '没有找到相关${widget.column.label}'
          : '暂无${widget.column.label}',
      message: hasKeyword ? '换个关键词试试' : '稍后再来看看',
      scrollable: true,
      actions: [
        if (hasKeyword)
          TextButton(
            onPressed: () => widget.onClearSearch?.call(),
            child: const Text('清空搜索'),
          ),
        if (!_loading)
          FilledButton.tonalIcon(
            onPressed: () => unawaited(_reload()),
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
    if (_page?.hasMore != true) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: Text(
            '已显示全部 ${_page?.total ?? _items.length} 条',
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

/// 就业信息列表卡片。七个栏目的数据字段不同，但列表观感统一。
class EmploymentListCard extends StatelessWidget {
  const EmploymentListCard({
    super.key,
    required this.item,
    required this.onTap,
  });

  final EmploymentItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final date = item.dateLabel?.trim() ?? '';
    final location = item.location?.trim() ?? '';
    final subtitle = item.subtitle?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        clipBehavior: Clip.antiAlias,
        child: PressScale(
          borderRadius: BorderRadius.circular(AppRadius.card),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.imageUrl != null) ...[
                  _EmploymentLead(item: item),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.bodyDense.copyWith(
                          fontSize: 14.5,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.caption.copyWith(color: secondary),
                        ),
                      ],
                      if (date.isNotEmpty || location.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            if (date.isNotEmpty)
                              _EmploymentMeta(
                                icon: Icons.schedule_rounded,
                                text: date,
                              ),
                            if (location.isNotEmpty)
                              _EmploymentMeta(
                                icon: Icons.place_outlined,
                                text: location,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, size: 18, color: secondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmploymentLead extends StatelessWidget {
  const _EmploymentLead({required this.item});

  final EmploymentItem item;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.field),
      child: SizedBox(
        width: 64,
        height: 64,
        child: CachedNetworkImage(
          url: item.imageUrl!,
          fit: BoxFit.cover,
          errorBuilder: (context, _) => const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _EmploymentMeta extends StatelessWidget {
  const _EmploymentMeta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: secondary),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.caption.copyWith(color: secondary),
          ),
        ),
      ],
    );
  }
}
