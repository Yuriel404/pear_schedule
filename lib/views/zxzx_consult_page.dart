import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/zxzx_consult.dart';
import '../viewmodels/zxzx_consult_view_model.dart';
import '../widgets/list_skeleton.dart';
import 'zxzx_consult_ask_page.dart';

/// 师生服务平台（ehall 微应用 zxzxapp，在线咨询）。
///
/// 两个分区：咨询浏览（全校公开，PC 端数据源，行内带部门最终回复）、
/// 我的咨询（本人发布，可删除）。提问走移动端接口，与学校网页功能对齐。
class ZxzxConsultPage extends StatefulWidget {
  const ZxzxConsultPage({super.key});

  @override
  State<ZxzxConsultPage> createState() => _ZxzxConsultPageState();
}

class _ZxzxConsultPageState extends State<ZxzxConsultPage> {
  late final ZxzxConsultViewModel viewModel = AppScope.of(context).zxzxConsult;
  final ScrollController _browseScroll = ScrollController();
  final ScrollController _mineScroll = ScrollController();
  final TextEditingController _search = TextEditingController();

  /// 部门选框默认只展开前 [_zoneLimit] 个。
  ///
  /// 全校有 60 多个部门，全铺开会把弹层撑成一条长列表，用户得滚很久才能
  /// 看到「完成」按钮；先给常用的几个，需要再展开。
  static const int _zoneLimit = 8;
  bool _showAllZones = false;

  @override
  void initState() {
    super.initState();
    _browseScroll.addListener(() {
      if (_nearBottom(_browseScroll)) viewModel.loadMore();
    });
    _mineScroll.addListener(() {
      if (_nearBottom(_mineScroll)) viewModel.loadMineMore();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_startAfterDisclaimer());
    });
  }

  Future<void> _startAfterDisclaimer() async {
    if (!viewModel.isLoggedIn) return;
    // 免责声明是使用本功能的前提；未同意时不发起任何业务请求，也不复用
    // 上一次可能已经拉到的数据。
    final accepted = await _ensureDisclaimer();
    if (!accepted || !mounted) return;
    // viewModel 挂在 AppScope 上是单例，数据跨页面保留。这里只在没有
    // 数据时才请求——否则每次从应用中心进来都会白等一次网络往返。
    // 想强制刷新用列表下拉（RefreshIndicator）。
    if (viewModel.items.isEmpty && viewModel.error == null) {
      await viewModel.load();
    }
  }

  /// 进入本功能先展示免责声明：必须完整阅读后才能继续，可勾选「不再提醒」。
  ///
  /// 不接受的用户直接退出功能页面——免责声明是使用「师生服务平台」的
  /// 前提，不是可以忽略的提示。
  Future<bool> _ensureDisclaimer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_disclaimerAcceptedKey) == true) return true;
    } catch (_) {
      // 本地存储异常时照常展示：声明不能因为读不到设置被跳过。
    }
    if (!mounted) return false;
    final result = await showDialog<({bool agreed, bool dontRemind})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _DisclaimerDialog(),
    );
    if (!mounted) return false;
    if (result == null || !result.agreed) {
      Navigator.of(context).maybePop();
      return false;
    }
    if (result.dontRemind) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_disclaimerAcceptedKey, true);
      } catch (_) {
        // 写入失败只影响下次是否再次提醒，不阻塞使用。
      }
    }
    return true;
  }

  static const String _disclaimerAcceptedKey = 'zxzx_disclaimer_accepted_v1';

  static bool _nearBottom(ScrollController controller) {
    if (!controller.hasClients) return false;
    return controller.position.pixels >=
        controller.position.maxScrollExtent - 200;
  }

  @override
  void dispose() {
    _browseScroll.dispose();
    _mineScroll.dispose();
    _search.dispose();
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
    // 每次提问前都必须先确认《管理办法》，且要滑动阅读到底才能同意。
    final agreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ConsultPolicyDialog(),
    );
    if (agreed != true || !mounted) return;
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ZxzxConsultAskPage()),
    );
    if (published != true || !mounted) return;
    // 新提问在「我的咨询」里立即可见；公开列表同步刷新一次。
    unawaited(viewModel.refreshMine());
    unawaited(viewModel.load());
  }

  /// 清掉关键词筛选：输入框、状态与列表一起复位，不等「重置」。
  void _clearKeyword() {
    _search.clear();
    viewModel.setSearchText('');
    unawaited(viewModel.applySearch());
  }

  /// 删除走两层确认：先说清后果，再要求一次不可撤销的最终确认。
  Future<void> _confirmRemove(ZxzxConsultItem item) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除这条咨询'),
        content: Text(
          '「${item.displayTitle}」\n\n'
          '删除后无法恢复，部门的答复也会一并消失。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('继续'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('再次确认删除'),
          content: const Text('此操作不可撤销，删除后这条咨询与部门答复将永久消失。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('再想想'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('确认删除'),
            ),
          ],
        );
      },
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
                // 搜索与部门筛选都收进这个按钮：常驻一排 chip + 输入框会
                // 吃掉两行高度，而多数时候用户只是直接看列表。
                IconButton(
                  tooltip: '搜索与筛选',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: () => unawaited(_showSearchSheet()),
                ),
                // 提问入口统一放在「我的咨询」页里，顶栏不再放加号。
                // 刷新改由下拉触发（RefreshIndicator），不再占顶栏。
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
    }
  }

  // ---------------------------------------------------------------------------
  // 咨询浏览
  // ---------------------------------------------------------------------------

  Widget _buildBrowse(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final zone = viewModel.zone;
    final keyword = viewModel.searchText.trim();
    final hasFilter = zone != null || keyword.isNotEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(
            children: [
              Expanded(
                // 生效中的筛选做成可删除的胶囊：点 × 立即解除该条件，
                // 不必再打开弹层点「重置」。
                child: hasFilter
                    ? Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        children: [
                          if (zone != null)
                            _FilterChip(
                              label: zone.name,
                              onDeleted: () => viewModel.setZone(null),
                            ),
                          if (keyword.isNotEmpty)
                            _FilterChip(
                              label:
                                  '“${keyword.length > 12 ? '${keyword.substring(0, 12)}…' : keyword}”',
                              onDeleted: _clearKeyword,
                            ),
                        ],
                      )
                    : Text(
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
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => viewModel.load(),
            child: _buildBrowseBody(context),
          ),
        ),
      ],
    );
  }

  /// 搜索与部门筛选：从顶部按钮弹出。
  ///
  /// 原来这两块常驻在列表上方（一排部门 chip + 一个输入框），占掉将近
  /// 一屏高度的 1/4；而多数时候用户只是直接看列表，不需要它们。
  Future<void> _showSearchSheet() async {
    final secondary = AppColors.textSecondary(context);
    // 输入框与当前关键词对齐：从胶囊上清掉关键词后再打开弹层，输入框
    // 里不能还留着旧文字。
    final keyword = viewModel.searchText;
    if (_search.text != keyword) {
      _search.value = TextEditingValue(
        text: keyword,
        selection: TextSelection.collapsed(offset: keyword.length),
      );
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      // 弹层是独立路由，页面 setState 不会重建它——「更多」按钮点了没反应
      // 就是这个原因。这里用 StatefulBuilder 拿到弹层自己的 setState。
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) => ConstrainedBox(
          // 部门有 60 多个，Wrap 在窄屏上能折出十几行——不给滚动会直接
          // Bottom overflowed。限制 75% 屏高并把内容放进滚动区。
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.75,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              Text(
                '搜索',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                // 不自动抢焦点：点开弹层时键盘会立刻顶上来，把下面的部门
                // 选项全推走，用户还得先收键盘。
                textInputAction: TextInputAction.search,
                // 清空关键词即停止该条件筛选，不必等「完成」或「重置」；
                // 其他输入等「完成 / 回车」再请求，避免逐字打网络。
                onChanged: (value) {
                  if (value.trim().isNotEmpty) return;
                  if (viewModel.searchText.isEmpty) return;
                  viewModel.setSearchText('');
                  unawaited(viewModel.applySearch());
                },
                onSubmitted: (value) {
                  viewModel.setSearchText(value);
                  unawaited(viewModel.applySearch());
                  Navigator.of(sheetContext).pop();
                },
                decoration: _searchDecoration(
                  context,
                  '搜索标题或问题内容',
                  onSearch: () {
                    viewModel.setSearchText(_search.text);
                    unawaited(viewModel.applySearch());
                    Navigator.of(sheetContext).pop();
                  },
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '部门',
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
                  ChoiceChip(
                    label: const Text('全部'),
                    selected: viewModel.zone == null,
                    onSelected: (_) => viewModel.setZone(null),
                  ),
                  for (final zone
                      in viewModel.zones.take(
                        _showAllZones ? viewModel.zones.length : _zoneLimit,
                      ))
                    ChoiceChip(
                      label: Text(zone.name),
                      selected: viewModel.zone?.wid == zone.wid,
                      // 再点一次已选中的部门即取消筛选（立即按「全部」重载）。
                      onSelected: (selected) =>
                          viewModel.setZone(selected ? zone : null),
                    ),
                  if (viewModel.zones.length > _zoneLimit)
                    ActionChip(
                      label: Text(
                        _showAllZones
                            ? '收起'
                            : '更多 ${viewModel.zones.length - _zoneLimit}',
                      ),
                      onPressed: () =>
                          setSheetState(() => _showAllZones = !_showAllZones),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        viewModel.setZone(null);
                        _search.clear();
                        viewModel.setSearchText('');
                        unawaited(viewModel.applySearch());
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: secondary,
                        side: BorderSide.none,
                        backgroundColor: AppColors.cardSoft(context),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('重置'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        viewModel.setSearchText(_search.text);
                        unawaited(viewModel.applySearch());
                        Navigator.of(sheetContext).pop();
                      },
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('完成'),
                    ),
                  ),
                ],
              ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildBrowseBody(BuildContext context) {
    // initialLoading：首次请求还没回来。少了这一条，进页面第一帧会先闪出
    // 「没有找到相关咨询」，等数据到了再变，看起来像闪了一下。
    // 2~3 秒的等待用卡片骨架铺满，比居中转圈更像「马上有内容」。
    if (viewModel.loading || viewModel.initialLoading) {
      return const ListSkeleton();
    }
    final error = viewModel.error;
    if (error != null && viewModel.items.isEmpty) {
      return _Placeholder(
        icon: Icons.error_outline_rounded,
        title: '暂时打不开师生服务平台',
        message: '$error\n也可以先用浏览器打开学校页面查看。',
        scrollable: true,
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
        scrollable: true,
      );
    }
    return ListView.builder(
      controller: _browseScroll,
      // 内容不满一屏时也要能下拉，否则刷新手势触发不了。
      physics: const AlwaysScrollableScrollPhysics(),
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
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '你发布过的咨询，可删除',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '共 ${viewModel.mineTotal} 条',
                style: TextStyle(fontSize: 11, color: secondary),
              ),
              // 提问入口：顶栏的加号已移除，统一放在这里。
              TextButton.icon(
                onPressed: _ask,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('去提问'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: viewModel.refreshMine,
            child: _buildMineBody(context),
          ),
        ),
      ],
    );
  }

  Widget _buildMineBody(BuildContext context) {
    if (viewModel.mineLoading) {
      return const ListSkeleton();
    }
    final error = viewModel.mineError;
    if (error != null && viewModel.mineItems.isEmpty) {
      return _Placeholder(
        icon: Icons.error_outline_rounded,
        title: '暂时打不开我的咨询',
        message: error,
        scrollable: true,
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
        scrollable: true,
        action: FilledButton.icon(
          onPressed: _ask,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('去提问'),
        ),
      );
    }
    return ListView.builder(
      controller: _mineScroll,
      physics: const AlwaysScrollableScrollPhysics(),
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

  /// 搜索框与其它页面同一套外观：填充底色、无边框、聚焦主色描边。
  InputDecoration _searchDecoration(
    BuildContext context,
    String hint, {
    VoidCallback? onSearch,
  }) {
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
        onPressed: onSearch ?? viewModel.applySearch,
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
                      // 列表预览只署部门；姓名与工号在详情回复卡里看。
                      '${item.zoneName.isEmpty ? '部门回复' : item.zoneName}：'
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

  // 「我的咨询」走移动端备用通道时详情没有回复正文，用 PC 定向检索补。
  ZxzxReply? _replyText;
  bool _loadingReplyText = false;
  bool _replyTextFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _replyText = null;
      _replyTextFailed = false;
      _loadingReplyText = false;
    });
    try {
      final detail = await _viewModel.fetchDetail(widget.wid);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        if (detail == null) _error = '这条咨询已经不在了';
      });
      // 已回复但没有正文（移动端通道的行）：用 PC 定向检索补一次。
      if (detail != null && detail.item.replied && detail.replies.isEmpty) {
        unawaited(_resolveReplyText());
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _viewModel.messageOf(error);
      });
    }
  }

  Future<void> _resolveReplyText() async {
    final item = _detail?.item;
    if (item == null || _loadingReplyText) return;
    setState(() => _loadingReplyText = true);
    try {
      final reply = await _viewModel.resolveReplyText(item);
      if (!mounted) return;
      setState(() {
        _replyText = reply;
        _loadingReplyText = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _replyTextFailed = true;
        _loadingReplyText = false;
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
                  _buildEmptyReplySection(context),
                ],
              ],
            ),
    );
  }

  /// 详情只有元数据没有回复正文时的呈现：
  /// PC 定向检索中 / 检索成功 / 检索失败可重试 / 确实取不到。
  Widget _buildEmptyReplySection(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    // 未回复：明细状态明确说还没有答复。
    if (!_detail!.item.replied) {
      return Container(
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
      );
    }
    if (_replyText != null) {
      return _ReplyCard(reply: _replyText!);
    }
    if (_loadingReplyText) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              '正在获取回复正文…',
              style: TextStyle(fontSize: 12.5, color: secondary),
            ),
          ],
        ),
      );
    }
    final message = _replyTextFailed
        ? '部门已回复，但回复正文没有加载出来。'
        : '部门已回复，但回复正文暂时无法在 App 内查看，可到学校师生服务平台网页查看全文。';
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
          Text(message, style: TextStyle(fontSize: 12.5, color: secondary)),
          if (_replyTextFailed)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _resolveReplyText,
                child: const Text('重试'),
              ),
            ),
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
                  // 姓名（学号）：公开咨询里同名很多，学号才能定位到人。
                  '${detail.item.asker.isEmpty ? '提问' : detail.item.asker}'
                  '${detail.item.askerId.isEmpty ? '' : '（${detail.item.askerId}）'}',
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
                          // 108 太局促，看不清是什么；放大到 140 并提高解码宽度，
                          // 3x 屏上不再发糊。
                          child: Image.memory(
                            image,
                            width: 140,
                            height: 140,
                            fit: BoxFit.cover,
                            cacheWidth: 640,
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
    // 全屏查看：原来是个无约束的 Dialog，图小于屏幕就缩在中间一小块。
    // 改成铺满全屏、黑底、可双指缩放。
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.of(dialogContext).pop(),
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Center(
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ],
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
                  reply.displayAuthor,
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
          // 部门回答「谁在管」，姓名 + 工号回答「具体是谁答的」——都是
          // 电脑版网页公开显示的信息。与部门重复时不再重复一行。
          if (reply.displayReplier.isNotEmpty &&
              reply.displayReplier != reply.displayAuthor) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Icon(
                  Icons.badge_outlined,
                  size: 12.5,
                  color: secondary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    reply.displayReplier,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: secondary),
                  ),
                ),
              ],
            ),
          ],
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

/// 生效中的筛选条件：小胶囊 + 删除按钮，点 × 立即解除该条件。
class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onDeleted});

  final String label;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    return InputChip(
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11.5),
      ),
      onDeleted: onDeleted,
      deleteIcon: const Icon(Icons.close_rounded, size: 14),
      deleteButtonTooltipMessage: '清除筛选',
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
      side: BorderSide.none,
      backgroundColor: AppColors.cardSoft(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
    );
  }
}

/// 进入「师生服务平台」后的全屏免责声明。
///
/// 必须滑动阅读到底部才能同意；勾选「不再提醒」后由页面把标记写入本地，
/// 下次进入直接跳过。不接受则退出本功能。
class _DisclaimerDialog extends StatefulWidget {
  const _DisclaimerDialog();

  @override
  State<_DisclaimerDialog> createState() => _DisclaimerDialogState();
}

class _DisclaimerDialogState extends State<_DisclaimerDialog> {
  final ScrollController _scroll = ScrollController();
  bool _readToEnd = false;
  bool _dontRemind = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_checkReadToEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkReadToEnd());
  }

  void _checkReadToEnd() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final atEnd =
        position.maxScrollExtent <= 0 ||
        position.pixels >= position.maxScrollExtent - 12;
    if (atEnd != _readToEnd) setState(() => _readToEnd = atEnd);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _agree() {
    Navigator.of(
      context,
    ).pop((agreed: true, dontRemind: _dontRemind));
  }

  void _decline() {
    Navigator.of(context).pop((agreed: false, dontRemind: false));
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return PopScope(
      // 强制阅读：不允许返回键直接跳过声明。
      canPop: false,
      child: Dialog.fullscreen(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Text(
                  '梨课程「师生服务平台」功能免责声明',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                    child: Text(
                      _disclaimerText,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.7,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                ),
              ),
              if (!_readToEnd)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '请向下滑动阅读完整声明后继续',
                      style: TextStyle(fontSize: 11.5, color: secondary),
                    ),
                  ),
                ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: AppColors.cardSoft(context),
                      width: 1,
                    ),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CheckboxListTile(
                      value: _dontRemind,
                      onChanged: (value) =>
                          setState(() => _dontRemind = value ?? false),
                      title: const Text(
                        '不再提醒',
                        style: TextStyle(fontSize: 13),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      visualDensity: VisualDensity.compact,
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _decline,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: const Text('不同意并退出'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _readToEnd ? _agree : null,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: const Text('同意并继续'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 免责声明全文（仅适用于「师生服务平台」功能）。
const String _disclaimerText = '''
版本：v1.0
生效日期：2026年11月4日

本声明仅适用于梨课程（以下简称“本应用”）中的「师生服务平台」功能（含咨询浏览、发布、答复查看等，以下简称“本功能”）。本应用的其他功能不适用本声明。

一、非官方性质
本应用为第三方开发者独立提供的辅助工具，非南京理工大学官方应用，与南京理工大学及其任何部门、院系、附属单位不存在隶属、代理、合作或授权关系，不代表学校立场，亦不构成学校任何部门的意思表示或承诺。本功能中出现的学校名称、部门名称、服务名称等，仅用于指称对应的官方系统或服务，相关名称、标识及权利归南京理工大学或相应权利人所有。

二、数据来源与权利归属
1. 本应用不生产、不拥有、不编辑本功能中的任何数据，亦不向任何第三方提供该等数据。您在本功能中看到的咨询、答复及相关信息，均来自南京理工大学官方「师生服务平台」系统（包括但不限于 ehall.njust.edu.cn、ehall2.njust.edu.cn 及其移动端接口）。
2. 上述数据的著作权、所有权及其他权利归南京理工大学、相关业务部门或原始权利人所有。本应用仅在您授权的前提下，为便于您在移动端查看而进行必要的传输、解析与展示，不改变数据内容，不将数据用于本声明未载明的其他目的。
3. 在手机应用端，为实现登录与数据展示所必需的请求均直接发往学校官方服务器；网页版受浏览器跨域策略限制，部分请求可能经由本应用提供的转发服务中转。该转发服务仅用于完成请求转发，不改变数据内容，亦不用于本声明未载明的其他目的。

三、服务性质：代为登录与展示
1. 本应用使用您提供的统一身份认证凭据（或您已完成的登录会话），代您向学校官方系统发起请求，并将返回结果展示给您。本应用不绕过学校的身份认证与权限控制，仅能访问您本人账号依其权限可以访问的内容。
2. 登录所必需的会话信息（如 Cookie）仅保存在您的设备或浏览器本地，用于维持登录状态与完成上述请求。您退出登录或清除应用/浏览器数据后，相应会话信息即被删除。
3. 本功能以学校官方系统开放且可正常访问为前提。学校调整、限制、变更或停止相关接口时，本应用可能无法继续提供对应功能。

四、信息以官方为准
1. 本功能展示的一切信息仅供参考，不构成任何官方通知、证明或承诺。受网络传输、接口变更、数据同步延迟、解析误差等因素影响，显示内容可能存在延迟、遗漏、错位或与官方系统不一致的情形。
2. 涉及处分、申诉、个人权益等重大事项，请务必以学校官方系统的记录、正式通知及书面文件为准。因依赖本功能显示内容而作出的任何决定，风险由您自行承担。
3. 您可以随时通过官方渠道核对原始数据：
电脑端：访问 ehall2.njust.edu.cn，点击“师生服务”；
手机端：进入微信企业号 - 师生服务平台。

五、责任限制
1. 在法律允许的最大范围内，本功能按“现状”提供，不对其连续性、及时性、准确性、完整性作出任何明示或默示的保证。
2. 因下列原因导致的损失或不便，本应用不承担责任：（1）学校官方系统故障、维护、升级、接口调整或停止服务；（2）网络故障、设备故障、系统兼容性问题；（3）您自身操作不当、账号或设备保管不善；（4）不可抗力或其他非本应用原因。
3. 您通过本功能提交至学校平台的任何内容（包括咨询、投诉、建议等），由发布者依法自行负责，本应用不对该等内容承担责任。
4. 本条不排除或限制依照法律规定不得排除或限制的责任。

六、用户义务
1. 您应遵守《中华人民共和国网络安全法》等法律法规及学校相关管理规定，不得利用本功能从事任何违法、违规或侵害他人合法权益的活动。
2. 您不得利用本功能对学校系统进行批量抓取、恶意请求、干扰正常运行或其他超出正常使用范围的操作。
3. 您应妥善保管账号、密码及登录设备。因您自身原因导致账号被他人使用或信息泄露的，由您自行承担相应后果。

七、声明的变更
本应用可能根据法律法规、学校要求或功能变化适时修订本声明，修订后的内容将在本功能内公布。若您不同意修订内容，应停止使用本功能；继续使用即视为接受修订后的声明。

八、适用法律与争议解决
本声明的订立、效力、解释、履行及争议解决均适用中华人民共和国法律。因本声明或使用本功能产生的争议，双方应友好协商解决；协商不成的，任何一方可依法向有管辖权的人民法院提起诉讼。''';

/// 提问前的《南京理工大学师生服务平台管理办法（暂行）》确认弹窗。
///
/// 必须滑动阅读到底部，「同意并继续」才可用——这是学校对发布内容的
/// 前置要求，不是可跳过的一次性提示。
class _ConsultPolicyDialog extends StatefulWidget {
  const _ConsultPolicyDialog();

  @override
  State<_ConsultPolicyDialog> createState() => _ConsultPolicyDialogState();
}

class _ConsultPolicyDialogState extends State<_ConsultPolicyDialog> {
  final ScrollController _scroll = ScrollController();
  bool _readToEnd = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_checkReadToEnd);
    // 内容不足一屏时不会触发滚动，延后一帧直接放行。
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkReadToEnd());
  }

  void _checkReadToEnd() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final atEnd =
        position.maxScrollExtent <= 0 ||
        position.pixels >= position.maxScrollExtent - 12;
    if (atEnd != _readToEnd) setState(() => _readToEnd = atEnd);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      title: const Text(
        '南京理工大学师生服务平台管理办法（暂行）',
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.45),
      ),
      content: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.45,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.only(right: 10),
                  child: Text(
                    _consultPolicyText,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.65,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
              ),
            ),
            if (!_readToEnd)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '请滑动阅读至底部后再继续',
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _readToEnd ? () => Navigator.of(context).pop(true) : null,
          child: const Text('同意并继续'),
        ),
      ],
    );
  }
}

/// 《南京理工大学师生服务平台管理办法（暂行）》全文（学校页面原文）。
const String _consultPolicyText = '''
第一条 为了保障南京理工大学师生服务平台系统使用与管理规范有序，根据《网络安全法》《南京理工大学网络信息安全管理办法》等相关法律法规，结合我校实际，特制定本管理办法。

第二条 任何单位及个人不得利用师生服务平台泄露国家或学校秘密、危害国家或学校安全，不得侵犯国家、集体和个人的合法权益，不得从事违法犯罪活动。

第三条 任何单位和个人必须遵守《中华人民共和国计算机信息网络国际联网管理暂行规定》等国家相关法律法规和学校相关管理规定，严格执行信息安全保密制度，并对所提供和发布的信息负责。

第四条 任何单位和个人不得利用师生服务平台发表、复制、传播下列信息：
1.煽动抗拒、破坏宪法和法律、法规实施的；
2.煽动颠覆国家政权，推翻社会主义制度的；
3.煽动分裂国家、破坏国家统一的；
4.煽动民族仇恨、民族歧视，破坏民族团结的；
5.煽动非法集会、结社、游行、示威、聚众扰乱社会秩序的；
6.捏造或者歪曲事实，散布谣言，扰乱社会秩序的；
7.宣扬封建迷信、淫秽、色情、赌博、暴力、凶杀、恐怖，教唆犯罪的；
8.公然侮辱他人或者捏造事实诽谤他人的；
9.损害国家荣誉和利益的；
10.以非法民间组织名义组织活动的；
11.其他违反宪法和法律、行政法规的。

第六条 未经批准，任何单位或个人不得擅自提供师生服务平台产生的个人信息数据。对于非法泄露或擅自提供数据的单位或个人，依照相关法律法规予以处理。

第七条 违反本办法情节较轻者由管理员予以警告，并处以禁言一周至三个月；情节严重者由管理员予以警告，并处以禁言半年至一年或永久禁言；违反国家法律法规或相关规定者，上报有关部门，依照相关法律法规予以处罚。

第八条 本办法自2022年1月11日起施行。''';

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.scrollable = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final content = Center(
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
    if (!scrollable) return content;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: content,
        ),
      ),
    );
  }
}
