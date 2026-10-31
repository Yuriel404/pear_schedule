import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/lost_found_item.dart';
import '../viewmodels/lost_found_view_model.dart';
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
      if (mounted) viewModel.load();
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('关闭这条记录'),
        content: Text('「${item.displayTitle}」将不再出现在失物招领列表里，确定吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('关闭'),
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
        ..showSnackBar(const SnackBar(content: Text('已关闭')));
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
    final uri = Uri.parse(
      'https://ehall.njust.edu.cn/publicappnew/sys/swzlxt/index.do?THEME=magenta&EMAP_LANG=zh',
    );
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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(
            children: [
              // 第一项是「全部」：默认把失物和招领一起看，再按需收窄。
              for (final type in <LostFoundType?>[
                null,
                ...LostFoundType.values,
              ]) ...[
                ChoiceChip(
                  label: Text(type?.label ?? '全部'),
                  selected: viewModel.type == type,
                  onSelected: (_) => viewModel.setType(type),
                ),
                const SizedBox(width: 8),
              ],
              FilterChip(
                label: const Text('我发布的'),
                selected: viewModel.mine,
                onSelected: viewModel.setMine,
              ),
              const Spacer(),
              Text(
                '共 ${viewModel.total} 条',
                style: TextStyle(fontSize: 11, color: secondary),
              ),
            ],
          ),
        ),
        // 「我发布的」只按类型分页，类别与关键词没有意义。
        if (!viewModel.mine) ...[
          const SizedBox(height: 4),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: LostFoundCategory.all.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final category = LostFoundCategory.all[index];
                return FilterChip(
                  label: Text(category.label),
                  selected: viewModel.itemType == category.code,
                  onSelected: (_) => viewModel.setItemType(category.code),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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
                focusedBorder: _searchBorder(AppColors.primaryDeep, 1.2),
              ),
            ),
          ),
        ],
      ],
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
    if (viewModel.loading) {
      return const Center(child: CircularProgressIndicator());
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
        final item = viewModel.items[index];
        return _LostFoundCard(
          item: item,
          imageFuture: viewModel.thumbnailOf(item),
          onClose: viewModel.mine ? () => _confirmClose(item) : null,
          onEdit: viewModel.mine ? () => _editItem(item) : null,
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
      },
    );
  }
}

class _LostFoundCard extends StatelessWidget {
  const _LostFoundCard({
    required this.item,
    required this.onTap,
    required this.imageFuture,
    this.onClose,
    this.onEdit,
  });

  final LostFoundItem item;
  final VoidCallback onTap;
  final Future<Uint8List?> imageFuture;
  final VoidCallback? onClose;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return Padding(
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
                // 有配图时图在左、文字在右：原来图单独占一行、只有 88 宽，
                // 右边一大片空白，整个列表看着就散了。
                if (item.imageToken != null) ...[
                  _LostFoundThumb(future: imageFuture),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryDeep.withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.categoryLabel,
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.primaryDeep,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            item.displayTime,
                            style: TextStyle(fontSize: 10.5, color: secondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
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
                                label: '已找到',
                                onTap: onClose!,
                              ),
                          ],
                        ),
                      ],
                    ],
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
            Icon(icon, size: 14, color: AppColors.primaryDeep),
            const SizedBox(width: 3),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryDeep,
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryDeep.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _detail!.categoryLabel,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _detail!.displayTime,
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
                        value: _detail!.contactPhone,
                        onTap: _detail!.contactPhone.isEmpty
                            ? null
                            : () => _copy(_detail!.contactPhone),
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
                  color: onTap == null ? primary : AppColors.primaryDeep,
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
