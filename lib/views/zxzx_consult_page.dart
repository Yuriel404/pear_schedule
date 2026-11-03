import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/zxzx_consult.dart';
import '../viewmodels/zxzx_consult_view_model.dart';
import 'zxzx_consult_ask_page.dart';

/// 师生服务平台（ehall 微应用 zxzxapp，在线咨询）。
///
/// 三个分区：咨询浏览（全校公开）、我的咨询（本人发布，可追问 / 删除）、
/// 常见问题。提问走移动端接口，与学校网页功能对齐。
class ZxzxConsultPage extends StatefulWidget {
  const ZxzxConsultPage({super.key});

  @override
  State<ZxzxConsultPage> createState() => _ZxzxConsultPageState();
}

class _ZxzxConsultPageState extends State<ZxzxConsultPage> {
  late final ZxzxConsultViewModel viewModel = AppScope.of(context).zxzxConsult;
  final ScrollController _browseScroll = ScrollController();
  final ScrollController _mineScroll = ScrollController();
  final ScrollController _faqScroll = ScrollController();
  final TextEditingController _search = TextEditingController();
  final TextEditingController _faqSearchText = TextEditingController();

  @override
  void initState() {
    super.initState();
    _browseScroll.addListener(() {
      if (_nearBottom(_browseScroll)) viewModel.loadMore();
    });
    _mineScroll.addListener(() {
      if (_nearBottom(_mineScroll)) viewModel.loadMineMore();
    });
    _faqScroll.addListener(() {
      if (_nearBottom(_faqScroll)) viewModel.loadFaqMore();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) viewModel.load();
    });
  }

  static bool _nearBottom(ScrollController controller) {
    if (!controller.hasClients) return false;
    return controller.position.pixels >=
        controller.position.maxScrollExtent - 200;
  }

  @override
  void dispose() {
    _browseScroll.dispose();
    _mineScroll.dispose();
    _faqScroll.dispose();
    _search.dispose();
    _faqSearchText.dispose();
    super.dispose();
  }

  Future<void> _openInBrowser(BuildContext context) async {
    final uri = Uri.parse(
      'https://ehall.njust.edu.cn/publicappnew/sys/zxzxapp/index.do',
    );
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      _snack('没有找到可用的浏览器');
    }
  }

  Future<void> _ask() async {
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ZxzxConsultAskPage()),
    );
    if (published != true || !mounted) return;
    // 新提问在「我的咨询」里立即可见；公开列表同步刷新一次。
    unawaited(viewModel.refreshMine());
    unawaited(viewModel.load());
  }

  Future<void> _confirmRemove(ZxzxConsultItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除这条咨询'),
        content: Text('「${item.displayTitle}」删除后无法恢复，确定吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await viewModel.removeMine(item);
      if (!mounted) return;
      _snack('已删除');
    } catch (error) {
      if (!mounted) return;
      _snack(viewModel.messageOf(error));
    }
  }

  Future<void> _followUp(ZxzxConsultItem item) async {
    final controller = TextEditingController();
    final content = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('追问'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          maxLength: 1200,
          decoration: const InputDecoration(
            hintText: '补充说明你的问题，方便部门准确答复',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              Navigator.of(dialogContext).pop(text);
            },
            child: const Text('提交'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (content == null || content.isEmpty || !mounted) return;
    try {
      await viewModel.followUp(item: item, content: content);
      if (!mounted) return;
      _snack('追问已提交，等待部门回复');
    } catch (error) {
      if (!mounted) return;
      _snack(viewModel.messageOf(error));
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        // 底栏的三个分区在页面内平级切换：在非浏览分区按返回键先回到浏览，
        // 再按一次才退出页面，与底栏的视觉层级一致。
        return PopScope(
          canPop: viewModel.section == ZxzxSection.browse,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) viewModel.setSection(ZxzxSection.browse);
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('师生服务平台'),
              backgroundColor: Colors.transparent,
              actions: [
                IconButton(
                  tooltip: '提问',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: _ask,
                ),
                IconButton(
                  tooltip: '刷新',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: viewModel.busy
                      ? null
                      : () {
                          switch (viewModel.section) {
                            case ZxzxSection.browse:
                              viewModel.load();
                            case ZxzxSection.mine:
                              viewModel.refreshMine();
                            case ZxzxSection.faq:
                              viewModel.applyFaqSearch();
                          }
                        },
                ),
              ],
            ),
            body: Column(
              children: [
                Expanded(child: _buildSection(context)),
                const SizedBox(height: 8),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              height: 64,
              selectedIndex: ZxzxSection.values.indexOf(viewModel.section),
              onDestinationSelected: (index) =>
                  viewModel.setSection(ZxzxSection.values[index]),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.forum_outlined),
                  selectedIcon: Icon(Icons.forum_rounded),
                  label: '咨询浏览',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: '我的咨询',
                ),
                NavigationDestination(
                  icon: Icon(Icons.help_outline_rounded),
                  selectedIcon: Icon(Icons.help_rounded),
                  label: '常见问题',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSection(BuildContext context) {
    if (!viewModel.isLoggedIn) {
      return const _Placeholder(
        icon: Icons.lock_outline_rounded,
        title: '登录后可用',
        message: '师生服务平台需要统一身份认证会话，请先在登录页连接。',
      );
    }
    switch (viewModel.section) {
      case ZxzxSection.browse:
        return _buildBrowse(context);
      case ZxzxSection.mine:
        return _buildMine(context);
      case ZxzxSection.faq:
        return _buildFaq(context);
    }
  }

  // ---------------------------------------------------------------------------
  // 咨询浏览
  // ---------------------------------------------------------------------------

  Widget _buildBrowse(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final zones = viewModel.zones;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '向学校各部门提问，问题与答复全校可见',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '共 ${viewModel.browseTotal} 条',
                style: TextStyle(fontSize: 11, color: secondary),
              ),
            ],
          ),
        ),
        if (zones.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              itemCount: zones.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return ChoiceChip(
                    label: const Text('全部'),
                    selected: viewModel.zone == null,
                    onSelected: (_) => viewModel.setZone(null),
                  );
                }
                final zone = zones[index - 1];
                return ChoiceChip(
                  label: Text(zone.name),
                  selected: viewModel.zone?.wid == zone.wid,
                  onSelected: (_) => viewModel.setZone(zone),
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
            decoration: _searchDecoration(context, '搜索标题或问题内容'),
          ),
        ),
        Expanded(child: _buildBrowseBody(context)),
      ],
    );
  }

  Widget _buildBrowseBody(BuildContext context) {
    if (viewModel.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = viewModel.error;
    if (error != null && viewModel.items.isEmpty) {
      return _Placeholder(
        icon: Icons.error_outline_rounded,
        title: '暂时打不开师生服务平台',
        message: '$error\n也可以先用浏览器打开学校页面查看。',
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
    if (viewModel.isBrowseEmpty) {
      return const _Placeholder(
        icon: Icons.inbox_outlined,
        title: '没有找到相关咨询',
        message: '换个咨询区或关键词试试。',
      );
    }
    return ListView.builder(
      controller: _browseScroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      itemCount: viewModel.items.length + (viewModel.loadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= viewModel.items.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final item = viewModel.items[index];
        return _ConsultCard(
          item: item,
          imageFuture: viewModel.thumbnailOf(item),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ZxzxConsultDetailPage(
                wid: item.wid,
                fallbackTitle: item.displayTitle,
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 我的咨询
  // ---------------------------------------------------------------------------

  Widget _buildMine(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '你发布过的咨询，可追问或删除',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ),
              Text(
                '共 ${viewModel.mineTotal} 条',
                style: TextStyle(fontSize: 11, color: secondary),
              ),
            ],
          ),
        ),
        Expanded(child: _buildMineBody(context)),
      ],
    );
  }

  Widget _buildMineBody(BuildContext context) {
    if (viewModel.mineLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = viewModel.mineError;
    if (error != null && viewModel.mineItems.isEmpty) {
      return _Placeholder(
        icon: Icons.error_outline_rounded,
        title: '暂时打不开我的咨询',
        message: error,
        action: TextButton(
          onPressed: () => viewModel.refreshMine(),
          child: const Text('重试'),
        ),
      );
    }
    if (viewModel.isMineEmpty) {
      return _Placeholder(
        icon: Icons.edit_note_outlined,
        title: '还没有发布过咨询',
        message: '向学校部门发起第一条咨询。',
        action: FilledButton.icon(
          onPressed: _ask,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('去提问'),
        ),
      );
    }
    return ListView.builder(
      controller: _mineScroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      itemCount:
          viewModel.mineItems.length + (viewModel.mineLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= viewModel.mineItems.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final item = viewModel.mineItems[index];
        return _ConsultCard(
          item: item,
          imageFuture: viewModel.thumbnailOf(item),
          actions: [
            _CardAction(
              icon: Icons.chat_bubble_outline_rounded,
              label: '追问',
              onTap: () => _followUp(item),
            ),
            _CardAction(
              icon: Icons.delete_outline_rounded,
              label: '删除',
              onTap: () => _confirmRemove(item),
            ),
          ],
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ZxzxConsultDetailPage(
                wid: item.wid,
                fallbackTitle: item.displayTitle,
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 常见问题
  // ---------------------------------------------------------------------------

  Widget _buildFaq(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '部门整理的高频问题，先查这里可能更快',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ),
              Text(
                '共 ${viewModel.faqTotal} 条',
                style: TextStyle(fontSize: 11, color: secondary),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: TextField(
            controller: _faqSearchText,
            textInputAction: TextInputAction.search,
            onChanged: viewModel.setFaqSearch,
            onSubmitted: (_) => viewModel.applyFaqSearch(),
            decoration: _searchDecoration(context, '搜索常见问题'),
          ),
        ),
        Expanded(child: _buildFaqBody(context)),
      ],
    );
  }

  Widget _buildFaqBody(BuildContext context) {
    if (viewModel.faqLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = viewModel.faqError;
    if (error != null && viewModel.faqs.isEmpty) {
      return _Placeholder(
        icon: Icons.error_outline_rounded,
        title: '暂时打不开常见问题',
        message: error,
        action: TextButton(
          onPressed: () => viewModel.applyFaqSearch(),
          child: const Text('重试'),
        ),
      );
    }
    if (viewModel.isFaqEmpty) {
      return const _Placeholder(
        icon: Icons.inbox_outlined,
        title: '没有找到相关问题',
        message: '换个关键词试试。',
      );
    }
    return ListView.builder(
      controller: _faqScroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      itemCount: viewModel.faqs.length + (viewModel.faqLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= viewModel.faqs.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final faq = viewModel.faqs[index];
        return _FaqCard(
          faq: faq,
          onTap: () => _showFaqSheet(context, faq),
        );
      },
    );
  }

  void _showFaqSheet(BuildContext context, ZxzxFaqItem faq) {
    final titleColor = AppColors.textPrimary(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final sheetSecondary = AppColors.textSecondary(sheetContext);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.heightOf(sheetContext) * 0.8,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              children: [
                Text(
                  faq.title,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                    color: titleColor,
                  ),
                ),
                if (faq.zoneName.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    faq.zoneName,
                    style: TextStyle(fontSize: 12, color: sheetSecondary),
                  ),
                ],
                const SizedBox(height: 12),
                SelectableText(
                  faq.content.isEmpty ? '（暂无解答内容）' : faq.content,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.7,
                    color: titleColor,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 搜索框与其它页面同一套外观：填充底色、无边框、聚焦主色描边。
  InputDecoration _searchDecoration(BuildContext context, String hint) {
    final secondary = AppColors.textSecondary(context);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: color == Colors.transparent
          ? BorderSide.none
          : BorderSide(color: color, width: width),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 13, color: secondary),
      isDense: true,
      filled: true,
      fillColor: AppColors.cardSoft(context),
      prefixIcon: const Icon(Icons.search_rounded, size: 20),
      suffixIcon: IconButton(
        tooltip: '搜索',
        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
        onPressed: viewModel.section == ZxzxSection.faq
            ? viewModel.applyFaqSearch
            : viewModel.applySearch,
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      border: border(Colors.transparent, 0),
      enabledBorder: border(Colors.transparent, 0),
      focusedBorder: border(AppColors.primaryDeep, 1.2),
    );
  }
}

// ---------------------------------------------------------------------------
// 列表卡片
// ---------------------------------------------------------------------------

class _ConsultCard extends StatelessWidget {
  const _ConsultCard({
    required this.item,
    required this.imageFuture,
    required this.onTap,
    this.actions,
  });

  final ZxzxConsultItem item;
  final Future<Uint8List?> imageFuture;
  final VoidCallback onTap;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final actions = this.actions;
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // 咨询区（部门）+ 状态徽标 + 时间：都不可无限伸展，
                    // 长名称 + 大字体时靠 Expanded 与省略号兜底。
                    if (item.zoneName.isNotEmpty) ...[
                      _ZoneBadge(name: item.zoneName),
                      const SizedBox(width: 6),
                    ],
                    _StateBadge(item: item),
                    const Spacer(),
                    Text(
                      item.displayTime,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
                if (item.content.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: secondary,
                      height: 1.45,
                    ),
                  ),
                ],
                if (item.replied && item.replyContent.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardSoft(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${item.replier.isEmpty ? '部门回复' : item.replier}：'
                      '${item.replyContent}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: secondary,
                      ),
                    ),
                  ),
                ],
                if (actions != null && actions.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: actions,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 咨询区（部门）徽标。
class _ZoneBadge extends StatelessWidget {
  const _ZoneBadge({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 160),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primaryDeep.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: AppColors.primaryDeep,
        ),
      ),
    );
  }
}

/// 回复状态徽标：已回复绿（可以去看答复）、待回复橙（还在等）。
class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.item});

  final ZxzxConsultItem item;

  static const Color _doneColor = Color(0xFF2E9E6B);
  static const Color _pendingColor = Color(0xFFE0742F);

  @override
  Widget build(BuildContext context) {
    final color = item.replied ? _doneColor : _pendingColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        item.stateLabel,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// FAQ 卡片：标题 + 解答预览。
class _FaqCard extends StatelessWidget {
  const _FaqCard({required this.faq, required this.onTap});

  final ZxzxFaqItem faq;
  final VoidCallback onTap;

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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (faq.zoneName.isNotEmpty) ...[
                      _ZoneBadge(name: faq.zoneName),
                      const SizedBox(width: 6),
                    ],
                    const Spacer(),
                    Text(
                      '常见问题',
                      style: TextStyle(fontSize: 10.5, color: secondary),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: secondary,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  faq.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                    height: 1.35,
                  ),
                ),
                if (faq.content.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    faq.content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: secondary,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 卡片右下角的小操作（追问 / 删除），比 TextButton.icon 紧凑一半。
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

// ---------------------------------------------------------------------------
// 详情页
// ---------------------------------------------------------------------------

class ZxzxConsultDetailPage extends StatefulWidget {
  const ZxzxConsultDetailPage({
    super.key,
    required this.wid,
    required this.fallbackTitle,
  });

  final String wid;
  final String fallbackTitle;

  @override
  State<ZxzxConsultDetailPage> createState() => _ZxzxConsultDetailPageState();
}

class _ZxzxConsultDetailPageState extends State<ZxzxConsultDetailPage> {
  late final ZxzxConsultViewModel _viewModel = AppScope.of(
    context,
  ).zxzxConsult;
  ZxzxConsultDetail? _detail;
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
      final detail = await _viewModel.fetchDetail(widget.wid);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        if (detail == null) _error = '这条咨询已经不在了';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _viewModel.messageOf(error);
      });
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
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _Placeholder(
              icon: Icons.error_outline_rounded,
              title: '打不开这条咨询',
              message: _error!,
              action: TextButton(onPressed: _load, child: const Text('重试')),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Row(
                  children: [
                    if (_detail!.item.zoneName.isNotEmpty) ...[
                      _ZoneBadge(name: _detail!.item.zoneName),
                      const SizedBox(width: 6),
                    ],
                    _StateBadge(item: _detail!.item),
                    const Spacer(),
                    Text(
                      _detail!.item.displayTime,
                      style: TextStyle(fontSize: 11.5, color: secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _detail!.item.displayTitle,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 12),
                _QuestionCard(
                  detail: _detail!,
                  imageFuture: _viewModel.originalImagesOf(
                    _detail!.item.imageToken,
                  ),
                ),
                for (var index = 0; index < _detail!.replies.length; index += 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _ReplyCard(reply: _detail!.replies[index]),
                  ),
                if (_detail!.replies.isEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      '部门还没有回复，答复后可以回到「我的咨询」里查看。',
                      style: TextStyle(fontSize: 12.5, color: secondary),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// 提问卡：问题描述与配图。
class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.detail, required this.imageFuture});

  final ZxzxConsultDetail detail;
  final Future<List<Uint8List?>> imageFuture;

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.person_outline_rounded, size: 15, color: secondary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  detail.item.asker.isEmpty ? '提问' : detail.item.asker,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
              ),
              if (detail.item.typeName.isNotEmpty)
                Text(
                  detail.item.typeName,
                  style: TextStyle(fontSize: 11, color: secondary),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            detail.item.content.isEmpty ? '（没有正文）' : detail.item.content,
            style: TextStyle(fontSize: 14, height: 1.65, color: titleColor),
          ),
          FutureBuilder<List<Uint8List?>>(
            future: imageFuture,
            builder: (context, snapshot) {
              final images = snapshot.data
                  ?.whereType<Uint8List>()
                  .toList(growable: false);
              if (images == null || images.isEmpty) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final image in images)
                      GestureDetector(
                        onTap: () => _showImage(context, image),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            image,
                            width: 108,
                            height: 108,
                            fit: BoxFit.cover,
                            cacheWidth: 512,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showImage(BuildContext context, Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        child: GestureDetector(
          onTap: () => Navigator.of(dialogContext).pop(),
          child: InteractiveViewer(
            child: Image.memory(bytes, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

/// 回复卡：用主色浅底与提问卡区分，一眼分出「问」和「答」。
class _ReplyCard extends StatelessWidget {
  const _ReplyCard({required this.reply});

  final ZxzxReply reply;

  @override
  Widget build(BuildContext context) {
    final titleColor = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primaryDeep.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primaryDeep.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_outlined,
                size: 15,
                color: AppColors.primaryDeep,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  reply.replier.isEmpty ? '部门回复' : reply.replier,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryDeep,
                  ),
                ),
              ),
              Text(
                reply.displayTime,
                style: TextStyle(fontSize: 11, color: secondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            reply.content,
            style: TextStyle(fontSize: 14, height: 1.65, color: titleColor),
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
