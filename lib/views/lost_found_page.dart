import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/feature_entries.dart';
import '../models/lost_found_item.dart';
import '../viewmodels/lost_found_view_model.dart';
import '../widgets/list_skeleton.dart';
import 'lost_found_publish_page.dart';

/// 失物招领（ehall 微应用 swzlxt）。
///
/// 只做只读浏览：列表筛选、关键词搜索、分页与详情。发布 / 认领需要在
/// 学校的页面上完成，App 里不提供写操作。
class LostFoundPage extends StatefulWidget {
  const LostFoundPage({super.key});

  @override
  State<LostFoundPage> createState() => _LostFoundPageState();
}

class _LostFoundPageState extends State<LostFoundPage> {
  late final LostFoundViewModel viewModel = AppScope.of(context).lostFound;
  final ScrollController _scroll = ScrollController();
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final diagnostics = AppScope.of(context).diagnostics;
      if (viewModel.isLoggedIn) {
        diagnostics.add(step: '失物招领页面', detail: '已登录，发起首次加载');
        viewModel.load();
      } else {
        // 未登录时页面会显示「登录后可用」，不会发任何请求。
        // 没有这一行的话，日志里"点进去什么都没有"和"请求挂住了"长得一样。
        diagnostics.add(
          step: '失物招领页面',
          detail: '未登录，不发起加载（页面显示登录提示）',
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      viewModel.loadMore();
    }
  }

  /// 编辑自己发布的记录：先取详情预填，保存后刷新列表。
  Future<void> _editItem(LostFoundItem item) async {
    LostFoundDetail? detail;
    try {
      detail = await viewModel.fetchDetail(item.wid, viewModel.typeOf(item));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      return;
    }
    if (!mounted) return;
    if (detail == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('这条记录已经不在了')));
      return;
    }
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            LostFoundPublishPage(
              editing: detail,
              editingType: viewModel.typeOf(item),
            ),
      ),
    );
    if (updated == true && mounted) {
      viewModel.load();
    }
  }

  /// 关闭自己发布的记录：先确认，再调删除接口并把它从列表移除。
  Future<void> _confirmClose(LostFoundItem item) async {
    // 招领是「已归还」、失物是「已找到」——学校页面上就是这么写的。
    final isFound = viewModel.typeOf(item) == LostFoundType.found;
    final actionLabel = isFound ? '已归还' : '已找到';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('标记为$actionLabel'),
        // 学校的这两个动作实际是删除记录，说清楚避免误操作。
        content: Text('「${item.displayTitle}」将从列表中移除，无法恢复。确定吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await viewModel.closeItem(item);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('已标记为$actionLabel')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
    }
  }

  Future<void> _openInBrowser(BuildContext context) async {
    // 用 ehall2 门户的服务页，而不是微应用内部的 mobile/lostFound/index.html：
    // 后者需要外部门户注入参数，浏览器单独打开是空的。
    final uri = Uri.parse(lostFoundPortalUrl);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('没有找到可用的浏览器')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('失物招领'),
            backgroundColor: Colors.transparent,
            actions: [
              IconButton(
                tooltip: '筛选',
                icon: const Icon(Icons.tune_rounded),
                onPressed: () => unawaited(_showFilterSheet()),
              ),
              IconButton(
                tooltip: '发布',
                icon: const Icon(Icons.add_rounded),
                onPressed: () async {
                  final published = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => const LostFoundPublishPage(),
                    ),
                  );
                  if (published == true && mounted) {
                    viewModel.load();
                  }
                },
              ),
              IconButton(
                tooltip: '刷新',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: viewModel.loading ? null : () => viewModel.load(),
              ),
            ],
          ),
          body: Column(
            children: [
              _buildFilters(context),
              Expanded(child: _buildBody(context)),
            ],
          ),
          // 底栏只回答「看谁发的」；「看什么类型」交给上面的 chip。
          // 两个维度分开之后，原来一行挤 4 个 chip 的溢出也消失了。
          bottomNavigationBar: NavigationBar(
            height: 64,
            selectedIndex: viewModel.mine ? 1 : 0,
            onDestinationSelected: (index) => viewModel.setMine(index == 1),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.list_alt_outlined),
                selectedIcon: Icon(Icons.list_alt_rounded),
                label: '全部内容',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: '我发布的',
              ),
            ],
          ),
        );
      },
    );
  }

  /// 搜索框与其它页面同一套外观：填充底色、无边框、聚焦主色描边。
  OutlineInputBorder _searchBorder(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: color == Colors.transparent
          ? BorderSide.none
          : BorderSide(color: color, width: width),
    );
  }

  Widget _buildFilters(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 「我发布的」接口不支持关键词与类别，所以只在「全部内容」下给搜索框。
        if (!viewModel.mine)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: viewModel.setSearchText,
              onSubmitted: (_) => viewModel.applySearch(),
              decoration: InputDecoration(
                hintText: '搜索物品名称或描述',
                hintStyle: TextStyle(fontSize: 13, color: secondary),
                isDense: true,
                filled: true,
                fillColor: AppColors.cardSoft(context),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: IconButton(
                  tooltip: '搜索',
                  icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                  onPressed: viewModel.applySearch,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: _searchBorder(Colors.transparent, 0),
                enabledBorder: _searchBorder(Colors.transparent, 0),
                focusedBorder: _searchBorder(AppColors.accentDeep(context), 1.2),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
          child: Text(
            '共 ${viewModel.total} 条',
            style: TextStyle(fontSize: 11, color: secondary),
          ),
        ),
      ],
    );
  }

  /// 筛选面板：类型与物品类别都收进来，顶部只留搜索框。
  ///
  /// 放在底部弹层而不是常驻一排 chip：选项一共 3 + 6 个，常驻会占掉
  /// 一大块屏幕，而用户多数时候只想直接看列表。
  Future<void> _showFilterSheet() async {
    final secondary = AppColors.textSecondary(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '类型',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final type in <LostFoundType?>[
                    null,
                    ...LostFoundType.values,
                  ])
                    ChoiceChip(
                      label: Text(type?.label ?? '全部'),
                      selected: viewModel.type == type,
                      onSelected: (_) => viewModel.setType(type),
                    ),
                ],
              ),
              // 类别只对「全部内容」有意义。
              if (!viewModel.mine) ...[
                const SizedBox(height: 20),
                Text(
                  '物品类别',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in LostFoundCategory.all)
                      FilterChip(
                        label: Text(category.label),
                        selected: viewModel.itemType == category.code,
                        onSelected: (_) =>
                            viewModel.setItemType(category.code),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    viewModel.setType(null);
                    if (!viewModel.mine) viewModel.setItemType('all');
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: secondary,
                    side: BorderSide.none,
                    backgroundColor: AppColors.cardSoft(context),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('重置筛选'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (!viewModel.isLoggedIn) {
      return const _Placeholder(
        icon: Icons.lock_outline_rounded,
        title: '登录后可用',
        message: '失物招领需要统一身份认证会话，请先在登录页连接。',
      );
    }
    // 首次请求要 2~3 秒，居中转圈会让整页看起来是空的；换成与真实卡片
    // 同形状的骨架。initialLoading 连 postFrame 发起 load 前的那一帧也挡住，
    // 不会先闪一下「没有找到相关记录」。
    if (viewModel.loading || viewModel.initialLoading) {
      return const ListSkeleton();
    }
    final error = viewModel.error;
    if (error != null && viewModel.items.isEmpty) {
      return _Placeholder(
        icon: Icons.error_outline_rounded,
        title: '暂时打不开失物招领',
        message:
            '学校对非浏览器请求做了限制，App 内暂时拿不到数据。\n'
            '可以先用浏览器打开，页面里能直接看。\n\n$error',
        action: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => viewModel.load(),
              child: const Text('重试'),
            ),
            TextButton(
              onPressed: () => _openInBrowser(context),
              child: const Text('在浏览器打开'),
            ),
          ],
        ),
      );
    }
    if (viewModel.isEmpty) {
      return const _Placeholder(
        icon: Icons.inbox_outlined,
        title: '没有找到相关记录',
        message: '换个类别或关键词试试。',
      );
    }
    final secondary = AppColors.textSecondary(context);
    // 「我发布的」：进行中的在上，已结束的归到「历史记录」并压暗。
    if (viewModel.mine) {
      final active = viewModel.activeItems;
      final closed = viewModel.closedItems;
      return ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          for (final item in active) _buildCard(context, item),
          if (closed.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
              child: Row(
                children: [
                  Text(
                    '历史记录',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: secondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${closed.length} 条  已结束',
                    style: TextStyle(fontSize: 11, color: secondary),
                  ),
                ],
              ),
            ),
            for (final item in closed) _buildCard(context, item, dimmed: true),
          ],
        ],
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: viewModel.items.length + (viewModel.loadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= viewModel.items.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return _buildCard(context, viewModel.items[index]);
      },
    );
  }

  Widget _buildCard(
    BuildContext context,
    LostFoundItem item, {
    bool dimmed = false,
  }) {
    return _LostFoundCard(
      item: item,
      type: viewModel.typeOf(item),
      imageFuture: viewModel.thumbnailOf(item),
      dimmed: dimmed,
      // 已结束的记录仍可点开：详情里能重新发布，也能看清自己发过什么。
      // 但不能再次「关闭」，它已经是关闭状态了。
      onClose: viewModel.mine && !dimmed ? () => _confirmClose(item) : null,
      // 历史记录不给「编辑」：编辑接口会把 ZT 无条件写回 ON，
      // 等于偷偷复活，跟用户点「重新发布」的预期不一致。
      onEdit: viewModel.mine && !dimmed ? () => _editItem(item) : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LostFoundDetailPage(
            wid: item.wid,
            type: viewModel.typeOf(item),
            fallbackTitle: item.displayTitle,
          ),
        ),
      ),
    );
  }
}

class _LostFoundCard extends StatelessWidget {
  const _LostFoundCard({
    required this.item,
    required this.type,
    required this.onTap,
    required this.imageFuture,
    this.onClose,
    this.onEdit,
    this.dimmed = false,
  });

  final LostFoundItem item;

  /// 这条是失物还是招领。「全部」模式下两类混排，必须由外部带上。
  final LostFoundType type;

  /// 为 null 时不响应点击（历史记录用）。
  final VoidCallback? onTap;
  final Future<Uint8List?> imageFuture;
  final VoidCallback? onClose;
  final VoidCallback? onEdit;

  /// 历史记录：整体压暗，与进行中的记录区分开。
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return Opacity(
      opacity: dimmed ? 0.55 : 1,
      child: Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 类型徽标 + 类别 + 时间：三者都不能无限伸展，
                      // 否则长名称 + 大字体就会把这一行撑破。
                      Row(
                        children: [
                          _TypeBadge(type: type),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.categoryLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: secondary),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            item.displayTime,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: secondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // 标题不限行数：校区 + 地点 + 物品拼起来较长，
                      // 截断会把物品名切掉，反而看不出丢的是什么。
                      Text(
                        item.displayTitle,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                          height: 1.35,
                        ),
                      ),
                      if (item.description.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          item.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: secondary,
                            height: 1.45,
                          ),
                        ),
                      ],
                      if (onEdit != null || onClose != null) ...[
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (onEdit != null)
                              _CardAction(
                                icon: Icons.edit_outlined,
                                label: '编辑',
                                onTap: onEdit!,
                              ),
                            if (onClose != null)
                              _CardAction(
                                icon: Icons.check_circle_outline_rounded,
                                // 学校页面上：失物写「已找到」、招领写「已归还」。
                                label: type == LostFoundType.found
                                    ? '已归还'
                                    : '已找到',
                                onTap: onClose!,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                // 配图放在右侧：左侧留给文字，阅读时视线从左边起、不被图打断。
                if (item.imageToken != null) ...[
                  const SizedBox(width: 12),
                  _LostFoundThumb(future: imageFuture),
                ],
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// 「失物 / 招领」徽标。
///
/// 之前卡片上只有物品类别（校园卡、耳机…），看不出这条是「我丢了东西」还是
/// 「我捡到东西」——而这两者的行动完全不同，必须在扫列表时就能分辨。
class _TypeBadge extends StatelessWidget {
  const _TypeBadge({required this.type});

  final LostFoundType type;

  /// 失物用橙、招领用绿：橙代表「着急找回」，绿代表「可以认领」。
  static const Color _lostColor = Color(0xFFE0742F);
  static const Color _foundColor = Color(0xFF2E9E6B);

  @override
  Widget build(BuildContext context) {
    final isLost = type == LostFoundType.lost;
    final color = isLost ? _lostColor : _foundColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        isLost ? '失物' : '招领',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// 卡片右下角的小操作（编辑 / 已找到），比 TextButton.icon 紧凑一半。
class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.accentDeep(context)),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.accentDeep(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 列表缩略图：没有配图或加载失败时显示占位图标。
class _LostFoundThumb extends StatelessWidget {
  const _LostFoundThumb({required this.future});

  final Future<Uint8List?> future;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        // 加载中也占住 88×88：横向布局里图突然出现会把文字顶得跳一下。
        if (bytes == null) {
          return Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.image_outlined,
              size: 22,
              color: AppColors.textSecondary(context),
            ),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 88,
            height: 88,
            // 中图本身足够大，按 512 解码兼顾清晰度与内存。
            child: Image.memory(bytes, fit: BoxFit.cover, cacheWidth: 512),
          ),
        );
      },
    );
  }
}

/// 详情页：联系人、联系方式、领取地点与完整描述。
class LostFoundDetailPage extends StatefulWidget {
  const LostFoundDetailPage({
    super.key,
    required this.wid,
    required this.type,
    required this.fallbackTitle,
  });

  final String wid;
  final LostFoundType type;
  final String fallbackTitle;

  @override
  State<LostFoundDetailPage> createState() => _LostFoundDetailPageState();
}

class _LostFoundDetailPageState extends State<LostFoundDetailPage> {
  late final LostFoundViewModel _viewModel = AppScope.of(context).lostFound;
  LostFoundDetail? _detail;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _viewModel.fetchDetail(widget.wid, widget.type);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        if (detail == null) _error = '这条记录已经不在了';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已复制')));
  }

  /// 把已关闭的记录重新挂回前台。
  ///
  /// 接口是 `saveOrUpdateItemInfo.do` 带 `ZT=ON`，副作用是发布时间会被
  /// 刷新成当前时间——所以先跟用户确认一次。
  Future<void> _reactivate() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重新发布'),
        content: Text(
          '「${detail.displayTitle}」会重新出现在全校列表里，'
          '发布时间刷新为现在。确定吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('重新发布'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _viewModel.reactivate(detail, widget.type);
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已重新发布')));
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.fallbackTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.transparent,
        actions: [
          // 只有已关闭的记录（也就是从「我发布的 → 历史」进来的）才有这个入口。
          if (_detail?.isClosed == true)
            IconButton(
              tooltip: '重新发布',
              icon: const Icon(Icons.publish_rounded),
              onPressed: _busy ? null : () => unawaited(_reactivate()),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _Placeholder(
              icon: Icons.error_outline_rounded,
              title: '打不开这条记录',
              message: _error!,
              action: TextButton(onPressed: _load, child: const Text('重试')),
            )
          : _detail == null
          ? const _Placeholder(
              icon: Icons.inbox_outlined,
              title: '记录不存在',
              message: '可能已经被发布者删除。',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (_detail!.imageToken != null) ...[
                  FutureBuilder<Uint8List?>(
                    future: _viewModel.originalImageOf(_detail!),
                    builder: (context, snapshot) {
                      final bytes = snapshot.data;
                      if (bytes == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.memory(
                            bytes,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            cacheWidth: 1440,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                Text(
                  _detail!.displayTitle,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accentDeep(context).withValues(
                              alpha: 0.12,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _detail!.categoryLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.accentDeep(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _detail!.displayTime,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: AppColors.card(context),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      _InfoRow(label: '联系人', value: _detail!.contactName),
                      _InfoRow(
                        label: _detail!.contactTypeLabel.isEmpty
                            ? '联系方式'
                            : _detail!.contactTypeLabel,
                        value: _detail!.displayContactPhone,
                        onTap: _detail!.displayContactPhone.isEmpty
                            ? null
                            : () => _copy(_detail!.displayContactPhone),
                      ),
                      _InfoRow(
                        label: '领取地点',
                        value: _detail!.pickupPlace,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  decoration: BoxDecoration(
                    color: AppColors.card(context),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '物品描述',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        _detail!.description.isEmpty
                            ? '（没有更多描述）'
                            : _detail!.description,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.65,
                          color: titleColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final primary = AppColors.textPrimary(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: secondary),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: onTap,
              child: Text(
                value.isEmpty ? '—' : value,
                style: TextStyle(
                  fontSize: 14,
                  color: onTap == null ? primary : AppColors.accentDeep(context),
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: secondary),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: secondary, height: 1.5),
            ),
            if (action != null) ...[const SizedBox(height: 8), action!],
          ],
        ),
      ),
    );
  }
}
