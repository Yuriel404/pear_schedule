import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_typography.dart';
import '../models/library_book.dart';
import '../services/library_opac_service.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_field.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';

/// 馆藏检索：查学校图书馆有什么书、在哪一层哪个阅览室、能不能借。
///
/// 数据来自图书馆 OPAC（无需登录），接口细节见 `docs/图书馆接口.md`。
/// 这个页面刻意只做三件事：检索、看馆藏、翻页 —— 借书/预约都要登录，
/// 属于「跳浏览器」的活，不在 App 内做。
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, this.service});

  /// 测试注入点；生产环境走默认的 OPAC 服务。
  final LibraryOpacService? service;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late final LibraryOpacService _service =
      widget.service ?? LibraryOpacService();
  final _controller = TextEditingController();

  static const int _pageSize = 20;

  String _fieldCode = '';
  String _sortField = 'relevance';

  /// 校区范围：`all` / `nj` / `jy`。服务端只有馆藏地分面，这里按校区的馆藏地
  /// 清单一次性过滤（见 [LibraryOpacService.nanjingLocations]）。
  String _campus = 'all';
  int _page = 1;
  bool _loading = false;
  String? _error;
  LibrarySearchResult _result = LibrarySearchResult.empty;
  String _appliedKeyword = '';

  /// 高级检索接口报的错（服务端原文），降级后仍然要展示给用户。
  String? _failureMessage;

  /// 当前结果是否来自降级通道；是的话不再每翻一页都去撞一次坏接口。
  bool _degraded = false;

  /// 用户对「是否自动尝试基础检索」的选择；null 表示这次进页面还没问过。
  ///
  /// 只在本页生命周期内记住：问一次就够，之后同一个页面里再失败不再弹窗，
  /// 但横幅一直挂着，用户随时知道现在是哪条链路。
  bool? _fallbackConsent;

  /// 当前展开馆藏的书目下标；null 表示都收起。
  int? _expandedIndex;
  List<LibraryHolding> _holdings = const [];
  bool _holdingsLoading = false;

  /// 首页榜单：没搜索时展示，点任一项直接搜。
  LibraryHotLists _hot = LibraryHotLists.empty;
  bool _hotLoading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadHotLists());
  }

  /// 两个榜分开加载：热门词约 0.26s、热门借阅服务端要 1.6s，等一起渲染会让
  /// 用户干看一分钟的白屏（这就是之前「进去只看到提示语」的原因）。
  Future<void> _loadHotLists() async {
    setState(() => _hotLoading = true);
    try {
      final keywords = await _service.fetchHotKeywords();
      if (!mounted) return;
      setState(() {
        _hot = LibraryHotLists(keywords: keywords, lendBooks: _hot.lendBooks);
        _hotLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _hotLoading = false);
    }
    try {
      final books = await _service.fetchHotLendBooks();
      if (!mounted) return;
      setState(
        () => _hot = LibraryHotLists(keywords: _hot.keywords, lendBooks: books),
      );
    } catch (_) {
      // 借阅榜拿不到就只显示检索词，不影响主流程。
    }
  }

  void _searchWith(String keyword) {
    _controller.text = keyword;
    unawaited(_search());
  }

  /// 榜单里的书**不要拿去当关键词搜**。
  ///
  /// 热门借阅的标题来自书目记录（`高等工程数学.第2版` 这种，带书名点号与版本
  /// 号），而检索走的是词条索引：标点在索引里和标题并不是同一个词，整串丢进去
  /// 就是查不到。榜单条目本身带着 `marc_no`，直接按记录号取馆藏才是正解。
  Future<void> _openHotBook(LibraryHotBook book) {
    return showAppSheet<void>(
      context: context,
      builder: (_) => _HotBookSheet(
        title: book.title,
        future: _service.holdings(book.marcRecNo),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _service.close();
    super.dispose();
  }

  Future<void> _search({int page = 1}) async {
    final keyword = _controller.text.trim();
    if (keyword.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _page = page;
      _appliedKeyword = keyword;
      _expandedIndex = null;
      _holdings = const [];
    });
    // 翻页时不必每页都去撞一次坏接口；但换关键词（page 回到 1）要重新试高级
    // 检索——图书馆修好索引之后，用户下次搜索就自动回到正常链路。
    if (_degraded && page > 1) {
      await _searchLegacy(keyword, page: page);
      return;
    }
    try {
      final result = await _service.search(
        keyword: keyword,
        fieldCode: _fieldCode,
        page: page,
        pageSize: _pageSize,
        sortField: _sortField,
        campus: _campus,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
        _degraded = false;
        _failureMessage = null;
      });
    } on LibrarySearchFailure catch (failure) {
      // 服务端索引挂了。先把「哪个接口、返回了什么、可能是哪里的问题」讲清楚，
      // 再问用户要不要自动改走老通道——静默降级会让人以为搜到的就是全部结果。
      if (!mounted) return;
      _failureMessage = failure.message;
      var consent = _fallbackConsent;
      if (consent == null) {
        // 弹窗期间不该在后面转圈，先把 loading 收掉。
        setState(() => _loading = false);
        consent = await _askFallback(failure.message);
        if (!mounted) return;
        _fallbackConsent = consent;
      }
      if (consent) {
        setState(() => _loading = true);
        await _searchLegacy(keyword, page: page);
        return;
      }
      setState(() {
        _loading = false;
        _error =
            '高级检索接口检索失败，返回内容：${failure.message}\n'
            '这通常是图书馆检索服务（索引）的问题，与网络无关。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  /// 问用户要不要改走基础检索。
  ///
  /// 返回 true 表示用户同意降级。文案刻意把「接口名 + 服务端原文 + 常见原因」
  /// 都写全：这类故障用户没法自己修，但报修时要能一眼说清是哪一环出的问题。
  Future<bool> _askFallback(String message) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      icon: Icons.sync_problem_rounded,
      iconColor: AppColors.warning(context),
      title: '高级检索失败',
      content: Text(
        '高级检索接口检索失败，返回内容：\n$message\n\n'
        '这通常是图书馆检索服务（索引）的问题，与网络无关。\n'
        '是否自动尝试基础检索？',
        style: const TextStyle(fontSize: 13.5, height: 1.6),
      ),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '自动尝试',
          variant: AppDialogActionVariant.primary,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    return confirmed ?? false;
  }

  /// 降级检索：走老的 `openlink.php`（服务端渲染 HTML），参数映射见
  /// [LibraryOpacService.searchLegacy]。失败时把两条链路的错误一起显示，
  /// 免得用户只看到「基础检索失败」却不知道根因。
  Future<void> _searchLegacy(String keyword, {required int page}) async {
    try {
      final result = await _service.searchLegacy(
        keyword: keyword,
        fieldCode: _fieldCode,
        page: page,
        pageSize: _pageSize,
        sortField: _sortField,
        campus: _campus,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
        _degraded = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _degraded = false;
        _error =
            '高级检索接口检索失败，返回内容：'
            '${_failureMessage ?? '未知错误'}\n基础检索也失败：$error';
      });
    }
  }

  Future<void> _toggleHoldings(int index, LibraryBook book) async {
    if (_expandedIndex == index) {
      setState(() {
        _expandedIndex = null;
        _holdings = const [];
      });
      return;
    }
    setState(() {
      _expandedIndex = index;
      _holdings = const [];
      _holdingsLoading = true;
    });
    try {
      final holdings = await _service.holdings(book.marcRecNo);
      if (!mounted || _expandedIndex != index) return;
      setState(() {
        _holdings = holdings;
        _holdingsLoading = false;
      });
    } catch (error) {
      if (!mounted || _expandedIndex != index) return;
      setState(() {
        _holdings = const [];
        _holdingsLoading = false;
      });
      AppToast.show(context, '馆藏获取失败：$error', error: true);
    }
  }

  int get _totalPages =>
      _result.total <= 0 ? 1 : ((_result.total + _pageSize - 1) ~/ _pageSize);

  bool get _hasActiveFilters =>
      _fieldCode.isNotEmpty || _campus != 'all' || _sortField != 'relevance';

  void _setFilter(VoidCallback change) {
    setState(change);
    if (_appliedKeyword.isNotEmpty) unawaited(_search());
  }

  void _clearFilters() {
    setState(() {
      _fieldCode = '';
      _campus = 'all';
      _sortField = 'relevance';
    });
    if (_appliedKeyword.isNotEmpty) unawaited(_search());
  }

  void _clearSearch() {
    _controller.clear();
    setState(() {
      _result = LibrarySearchResult.empty;
      _appliedKeyword = '';
      _error = null;
      _expandedIndex = null;
      _holdings = const [];
    });
  }

  Future<void> _refresh() async {
    if (_appliedKeyword.isNotEmpty) {
      await _search(page: 1);
    } else {
      await _loadHotLists();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('馆藏检索'),
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : () => unawaited(_refresh()),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                bottomSafePadding(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSearchBar(context),
                  const SizedBox(height: 8),
                  _buildFilters(context),
                  const SizedBox(height: 8),
                  _buildFallbackNotice(context),
                  Expanded(
                    child: AppRefreshView(
                      onRefresh: _refresh,
                      child: _buildBody(context),
                    ),
                  ),
                  _buildPager(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: AppTextField(
            controller: _controller,
            hintText: '书名 / 作者 / ISBN…',
            prefixIcon: Icons.search_rounded,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => unawaited(_search()),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: _clearSearch,
                  ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _loading ? null : () => unawaited(_search()),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentButtonSurface(context),
            foregroundColor: Colors.white,
            minimumSize: const Size(68, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.field),
            ),
          ),
          child: const Text('检索'),
        ),
      ],
    );
  }

  Widget _buildFilters(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterMenu<String>(
            label: '检索字段',
            value: _fieldCode,
            active: _fieldCode.isNotEmpty,
            options: LibraryOpacService.searchFields,
            onChanged: (value) => _setFilter(() => _fieldCode = value),
          ),
          const SizedBox(width: 8),
          _FilterMenu<String>(
            label: '校区',
            value: _campus,
            active: _campus != 'all',
            options: LibraryOpacService.campusOptions,
            onChanged: (value) => _setFilter(() => _campus = value),
          ),
          const SizedBox(width: 8),
          _FilterMenu<String>(
            label: '排序',
            value: _sortField,
            active: _sortField != 'relevance',
            options: LibraryOpacService.sortOptions,
            onChanged: (value) => _setFilter(() => _sortField = value),
          ),
          if (_hasActiveFilters) ...[
            const SizedBox(width: 4),
            TextButton(
              onPressed: _clearFilters,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('重置'),
            ),
          ],
        ],
      ),
    );
  }

  /// 降级后的常驻提示：说清现在走的是哪条链路、能力差在哪。
  ///
  /// 弹窗只问一次，横幅要一直挂着——降级结果没有相关度排序与分类筛选，
  /// 不能让人以为看到的是完整的高级检索结果。
  String? get _fallbackNotice {
    if (_failureMessage == null) return null;
    if (_degraded) {
      final sortNote = _sortField == 'relevance' ? '结果按入藏日期排列' : '结果按所选字段排序';
      return '已切换到基础检索：$sortNote，暂不支持相关度排序与分类筛选。';
    }
    if (_loading) return '正在通过基础检索查询…';
    return null;
  }

  Widget _buildFallbackNotice(BuildContext context) {
    final text = _fallbackNotice;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    final warning = AppColors.warning(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadius.medium),
        border: Border.all(color: warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.sync_problem_rounded, size: 16, color: warning),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: AppType.caption.copyWith(color: warning)),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return const _LibrarySkeleton();
    if (_error != null) {
      return AppEmptyState(
        icon: Icons.cloud_off_rounded,
        title: '检索失败',
        message: _error,
        scrollable: true,
        actions: [
          FilledButton.icon(
            onPressed: () => unawaited(_search()),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('重试'),
          ),
        ],
      );
    }
    if (_result.books.isEmpty) {
      if (_appliedKeyword.isNotEmpty) return _buildNoResults(context);
      return _buildHotLists(context);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '共 ${_result.total} 条馆藏',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.secondary.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ),
              if (_totalPages > 1) ...[
                const SizedBox(width: 8),
                Text(
                  '第 $_page / $_totalPages 页',
                  style: AppType.caption.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 8),
            itemCount: _result.books.length,
            itemBuilder: (context, index) {
              final book = _result.books[index];
              return _BookResultCard(
                key: ValueKey('library-book-${book.marcRecNo}'),
                book: book,
                expanded: _expandedIndex == index,
                loading: _holdingsLoading && _expandedIndex == index,
                holdings: _expandedIndex == index ? _holdings : const [],
                onTap: () => unawaited(_toggleHoldings(index, book)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildNoResults(BuildContext context) {
    final suggestions = _hot.keywords.take(4).toList(growable: false);
    return AppEmptyState(
      icon: Icons.search_off_rounded,
      title: '没有找到馆藏',
      message: _hasActiveFilters
          ? '「$_appliedKeyword」在当前筛选条件下没有匹配书目，换个关键词或放宽筛选试试'
          : '「$_appliedKeyword」没有匹配书目，换个关键词试试',
      suggestions: suggestions,
      onSuggestionTap: suggestions.isEmpty ? null : _searchWith,
      scrollable: true,
      actions: [
        TextButton(onPressed: _clearSearch, child: const Text('清空关键词')),
      ],
    );
  }

  /// 空态：首页榜单。点检索词或借阅书名直接发起检索。
  Widget _buildHotLists(BuildContext context) {
    if (_hot.isEmpty && _hotLoading) return const _LibrarySkeleton();
    if (_hot.isEmpty) {
      return AppEmptyState(
        icon: Icons.local_library_outlined,
        title: '检索馆藏',
        message: '输入书名、作者或 ISBN，查看馆藏位置与借阅状态',
        suggestions: const ['高等数学', '数据结构', '大学物理'],
        onSuggestionTap: _searchWith,
        scrollable: true,
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        if (_hot.keywords.isNotEmpty)
          AppSectionCard(
            title: '热门检索',
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final word in _hot.keywords.take(18))
                    ActionChip(
                      label: Text(word),
                      onPressed: () => _searchWith(word),
                      backgroundColor: AppColors.cardSoft(context),
                      side: BorderSide(color: AppColors.divider(context)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          ),
        if (_hot.lendBooks.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppSectionCard(
            title: '热门借阅',
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                children: [
                  for (
                    var index = 0;
                    index < _hot.lendBooks.take(10).length;
                    index++
                  ) ...[
                    if (index > 0)
                      Divider(height: 1, color: AppColors.divider(context)),
                    InkWell(
                      onTap: () =>
                          unawaited(_openHotBook(_hot.lendBooks[index])),
                      borderRadius: BorderRadius.circular(AppRadius.medium),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.menu_book_rounded,
                              size: 18,
                              color: AppColors.accentDeep(context),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _hot.lendBooks[index].title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.bodyDense.copyWith(
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: AppColors.textSecondary(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPager(BuildContext context) {
    if (_result.total <= _pageSize) return const SizedBox.shrink();
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: '上一页',
            onPressed: _page > 1 && !_loading
                ? () => unawaited(_search(page: _page - 1))
                : null,
            icon: Icon(Icons.chevron_left_rounded, color: secondary),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '第 $_page / $_totalPages 页',
              style: AppType.caption.copyWith(color: secondary),
            ),
          ),
          IconButton(
            tooltip: '下一页',
            onPressed: _page < _totalPages && !_loading
                ? () => unawaited(_search(page: _page + 1))
                : null,
            icon: Icon(Icons.chevron_right_rounded, color: secondary),
          ),
        ],
      ),
    );
  }
}

/// 检索结果里的筛选项：外观统一成胶囊，点开是菜单，不再在页面上横排三个
/// 原生下拉框（它们的字号、圆角、箭头位置都各写一份）。
class _FilterMenu<T> extends StatelessWidget {
  const _FilterMenu({
    required this.label,
    required this.value,
    required this.active,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final bool active;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = options
        .firstWhere((item) => item.$1 == value, orElse: () => options.first)
        .$2;
    return PopupMenuButton<T>(
      tooltip: label,
      initialValue: value,
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      color: AppColors.dropdownSurface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      itemBuilder: (context) => [
        for (final (code, text) in options)
          PopupMenuItem<T>(
            value: code,
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: code == value
                      ? Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: AppColors.accentDeep(context),
                        )
                      : null,
                ),
                Text(text),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
        decoration: BoxDecoration(
          color: active
              ? AppColors.accentDeep(context).withValues(alpha: 0.12)
              : AppColors.cardSoft(context),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: active
                ? AppColors.accentDeep(context).withValues(alpha: 0.35)
                : AppColors.divider(context),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              current,
              style: AppType.caption.copyWith(
                color: active
                    ? AppColors.accentDeep(context)
                    : AppColors.textPrimary(context),
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: active
                  ? AppColors.accentDeep(context)
                  : AppColors.textSecondary(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一条馆藏检索结果。默认只给书目信息与可借状态，点开才请求并展示馆藏明细。
class _BookResultCard extends StatelessWidget {
  const _BookResultCard({
    super.key,
    required this.book,
    required this.expanded,
    required this.loading,
    required this.holdings,
    required this.onTap,
  });

  final LibraryBook book;
  final bool expanded;
  final bool loading;
  final List<LibraryHolding> holdings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final availability = _availability(context);
    final publishLine = [
      if (book.publisher.isNotEmpty) book.publisher,
      if (book.pubYear.isNotEmpty) book.pubYear,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(
            color: AppColors.divider(context).withValues(alpha: 0.65),
            width: 0.6,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 12, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.bodyDense.copyWith(
                              fontSize: 15,
                              height: 1.35,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: secondary,
                        ),
                      ],
                    ),
                    if (book.author.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        book.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.secondary.copyWith(color: secondary),
                      ),
                    ],
                    if (publishLine.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        publishLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption.copyWith(color: secondary),
                      ),
                    ],
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (book.callNo.isNotEmpty)
                          _InfoPill(icon: Icons.tag_rounded, text: book.callNo),
                        if (book.docTypeName.isNotEmpty)
                          _InfoPill(
                            icon: Icons.category_outlined,
                            text: book.docTypeName,
                          ),
                        _AvailabilityBadge(
                          label: availability.$1,
                          color: availability.$2,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        expanded ? '收起馆藏' : '查看馆藏',
                        style: AppType.caption.copyWith(
                          color: AppColors.accentDeep(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: expanded
                    ? Container(
                        color: AppColors.cardSoft(
                          context,
                        ).withValues(alpha: 0.55),
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        child: _HoldingsList(
                          holdings: holdings,
                          loading: loading,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  (String, Color) _availability(BuildContext context) {
    if (loading) return ('查询馆藏中', AppColors.textSecondary(context));
    if (holdings.isEmpty) {
      return ('馆藏 ${book.copies} 册', AppColors.textSecondary(context));
    }
    final available = holdings.where((holding) => holding.isAvailable).length;
    if (available > 0) {
      return ('可借 $available', AppColors.success(context));
    }
    if (holdings.any((holding) => holding.status.contains('阅览'))) {
      return ('仅阅览', AppColors.warning(context));
    }
    return ('已借完', AppColors.danger(context));
  }
}

/// 馆藏明细：按校区聚合，每个校区先给一行「可借 x / y」摘要，再列阅览室。
class _HoldingsList extends StatelessWidget {
  const _HoldingsList({required this.holdings, required this.loading});

  final List<LibraryHolding> holdings;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              '正在读取馆藏…',
              style: AppType.caption.copyWith(
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ),
      );
    }
    if (holdings.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          '暂无馆藏信息',
          style: AppType.caption.copyWith(
            color: AppColors.textSecondary(context),
          ),
        ),
      );
    }
    final grouped = <String, List<LibraryHolding>>{};
    for (final holding in holdings) {
      final campus = holding.campus.isEmpty ? '其他' : holding.campus;
      grouped.putIfAbsent(campus, () => []).add(holding);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: AppColors.divider(context)),
        for (final entry in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    entry.key,
                    style: AppType.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
                Text(
                  '可借 ${entry.value.where((holding) => holding.isAvailable).length}/${entry.value.length}',
                  style: AppType.micro.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(AppRadius.medium),
              border: Border.all(color: AppColors.divider(context)),
            ),
            child: Column(
              children: [
                for (var index = 0; index < entry.value.length; index++) ...[
                  if (index > 0)
                    Divider(height: 1, color: AppColors.divider(context)),
                  _HoldingRow(holding: entry.value[index]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _HoldingRow extends StatelessWidget {
  const _HoldingRow({required this.holding});

  final LibraryHolding holding;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final status = holding.status.isEmpty ? '状态未知' : holding.status;
    final color = holding.isAvailable
        ? AppColors.success(context)
        : status.contains('阅览')
        ? AppColors.warning(context)
        : secondary;
    final details = [
      if (holding.callNo.isNotEmpty) '索书号 ${holding.callNo}',
      if (holding.volume.isNotEmpty && holding.volume != '-')
        '年卷期 ${holding.volume}',
      if (holding.barcode.isNotEmpty) '条码 ${holding.barcode}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            holding.isAvailable
                ? Icons.check_circle_rounded
                : status.contains('阅览')
                ? Icons.visibility_outlined
                : Icons.remove_circle_outline_rounded,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  holding.room.isEmpty ? holding.location : holding.room,
                  style: AppType.caption.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    details,
                    style: AppType.micro.copyWith(color: secondary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _AvailabilityBadge(label: status, color: color),
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: secondary),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.micro.copyWith(color: secondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _AvailabilityBadge extends StatelessWidget {
  const _AvailabilityBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppType.micro.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 榜单里点一本书弹出的馆藏面板（直接按 marc_no 查，不经过关键词检索）。
class _HotBookSheet extends StatelessWidget {
  const _HotBookSheet({required this.title, required this.future});

  final String title;
  final Future<List<LibraryHolding>> future;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.bodyDense.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.65,
              ),
              child: SingleChildScrollView(
                child: FutureBuilder<List<LibraryHolding>>(
                  future: future,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const _HoldingsList(holdings: [], loading: true);
                    }
                    return _HoldingsList(
                      holdings: snapshot.data ?? const [],
                      loading: false,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibrarySkeleton extends StatelessWidget {
  const _LibrarySkeleton();

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.divider(context).withValues(alpha: 0.55);
    return Semantics(
      label: '正在加载馆藏',
      child: ExcludeSemantics(
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          itemCount: 4,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.card(context),
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: ink),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBar(width: 64, height: 12, color: ink),
                  const SizedBox(height: 10),
                  _SkeletonBar(
                    width: index.isOdd ? 220 : double.infinity,
                    height: 15,
                    color: ink,
                  ),
                  const SizedBox(height: 8),
                  _SkeletonBar(width: 160, height: 11, color: ink),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _SkeletonBar(width: 62, height: 18, color: ink),
                      const SizedBox(width: 6),
                      _SkeletonBar(width: 54, height: 18, color: ink),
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
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    required this.width,
    required this.height,
    required this.color,
  });

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
  }
}
