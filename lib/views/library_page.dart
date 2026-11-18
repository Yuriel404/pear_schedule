import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/library_book.dart';
import '../services/library_opac_service.dart';
import '../widgets/app_dialog.dart';
import '../widgets/bottom_safe_area.dart';

/// 馆藏检索：查学校图书馆有什么书、在哪一层哪个阅览室、能不能借。
///
/// 数据来自图书馆 OPAC（无需登录），接口细节见 `docs/图书馆接口.md`。
/// 这个页面刻意只做三件事：检索、看馆藏、翻页 —— 借书/预约都要登录，
/// 属于「跳浏览器」的活，不在 App 内做。
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _service = LibraryOpacService();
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
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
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
        _error = '高级检索接口检索失败，返回内容：${failure.message}\n'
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
      iconColor: const Color(0xFFB26A00),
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
        _error = '高级检索接口检索失败，返回内容：'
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('馆藏获取失败：$error')));
    }
  }

  int get _totalPages =>
      _result.total <= 0 ? 1 : ((_result.total + _pageSize - 1) ~/ _pageSize);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('馆藏检索')),
      body: Padding(
        padding: EdgeInsets.only(bottom: bottomSafePadding(context)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSearchBar(context),
              const SizedBox(height: 8),
              _buildFilters(context),
              const SizedBox(height: 10),
              _buildFallbackNotice(context),
              Expanded(child: _buildBody(context)),
              _buildPager(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => unawaited(_search()),
            decoration: InputDecoration(
              hintText: '书名 / 作者 / ISBN…',
              isDense: true,
              filled: true,
              fillColor: AppColors.cardSoft(context),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _loading ? null : () => unawaited(_search()),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentDeep(context),
            minimumSize: const Size(64, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: const Text('检索'),
        ),
      ],
    );
  }

  Widget _buildFilters(BuildContext context) {
    final style = TextStyle(fontSize: 12, color: AppColors.textSecondary(context));
    final dropStyle = TextStyle(
      fontSize: 12.5,
      color: AppColors.textPrimary(context),
    );
    Widget drop<T>({
      required T value,
      required List<(T, String)> options,
      required ValueChanged<T> onChanged,
    }) {
      return DropdownButton<T>(
        value: value,
        isDense: true,
        underline: const SizedBox.shrink(),
        style: dropStyle,
        items: [
          for (final (code, label) in options)
            DropdownMenuItem(value: code, child: Text(label)),
        ],
        onChanged: (next) {
          if (next != null) onChanged(next);
        },
      );
    }

    // 三个下拉 + 计数，窄屏一行放不下，用 Wrap 自动折行。
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        drop<String>(
          value: _fieldCode,
          options: LibraryOpacService.searchFields,
          onChanged: (value) => setState(() => _fieldCode = value),
        ),
        drop<String>(
          value: _campus,
          options: LibraryOpacService.campusOptions,
          onChanged: (value) => setState(() => _campus = value),
        ),
        drop<String>(
          value: _sortField,
          options: LibraryOpacService.sortOptions,
          onChanged: (value) => setState(() => _sortField = value),
        ),
        if (_result.total > 0) Text('共 ${_result.total} 条', style: style),
      ],
    );
  }

  /// 降级后的常驻提示：说清现在走的是哪条链路、能力差在哪。
  ///
  /// 弹窗只问一次，横幅要一直挂着——降级结果没有相关度排序与分类筛选，
  /// 不能让人以为看到的是完整的高级检索结果。
  String? get _fallbackNotice {
    if (_failureMessage == null) return null;
    if (_degraded) {
      // 降级通道没有「相关度」这个排序，选了它也只会退化成入藏日期。
      final sortNote = _sortField == 'relevance'
          ? '结果按入藏日期排列'
          : '结果按所选字段排序';
      return '已切换到基础检索（openlink.php）：$sortNote，'
          '没有相关度排序与分类筛选。';
    }
    if (_loading) return '正在通过基础检索查询…';
    return null;
  }

  Widget _buildFallbackNotice(BuildContext context) {
    final text = _fallbackNotice;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = dark
        ? const Color(0xFFFFD8A8)
        : const Color(0xFF7A4A00);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF3A2A12) : const Color(0xFFFFF4E2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: dark ? const Color(0xFF6B4E24) : const Color(0xFFF0C88F),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.sync_problem_rounded, size: 16, color: foreground),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, height: 1.45, color: foreground),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_error != null) {
      return Center(
        child: Text(
          _error!,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary(context)),
        ),
      );
    }
    if (_result.books.isEmpty) {
      if (_appliedKeyword.isNotEmpty) {
        return Center(
          child: Text(
            '没有找到「$_appliedKeyword」',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary(context),
            ),
          ),
        );
      }
      return _buildHotLists(context);
    }
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: _result.books.length,
      separatorBuilder: (context, index) => Divider(
        height: 0.6,
        thickness: 0.6,
        color: AppColors.divider(context),
      ),
      itemBuilder: (context, index) {
        final book = _result.books[index];
        return _BookRow(
          book: book,
          expanded: _expandedIndex == index,
          loading: _holdingsLoading && _expandedIndex == index,
          holdings: _expandedIndex == index ? _holdings : const [],
          onTap: () => unawaited(_toggleHoldings(index, book)),
        );
      },
    );
  }

  /// 空态：首页榜单。点检索词或借阅书名直接发起检索。
  Widget _buildHotLists(BuildContext context) {
    final secondary = TextStyle(
      fontSize: 12,
      height: 1.5,
      color: AppColors.textSecondary(context),
    );
    if (_hot.isEmpty) {
      // 加载中要有明确反馈：这两个接口一个 0.26s、一个 1.6s，只显示静态提示
      // 会让人以为页面坏了。
      return Center(
        child: _hotLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            : Text('输入关键词开始检索', style: secondary),
      );
    }
    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary(context),
        ),
      ),
    );
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (_hot.keywords.isNotEmpty) ...[
          title('热门检索词'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final word in _hot.keywords.take(18))
                ActionChip(
                  label: Text(word, style: const TextStyle(fontSize: 12)),
                  onPressed: () => _searchWith(word),
                  backgroundColor: AppColors.cardSoft(context),
                  side: BorderSide(color: AppColors.divider(context)),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        if (_hot.lendBooks.isNotEmpty) ...[
          title('热门借阅'),
          for (final book in _hot.lendBooks.take(10))
            InkWell(
              onTap: () => unawaited(_openHotBook(book)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                    Icon(
                      Icons.search_rounded,
                      size: 15,
                      color: AppColors.textSecondary(context),
                    ),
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
    final small = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            onPressed: _page > 1 && !_loading
                ? () => unawaited(_search(page: _page - 1))
                : null,
            icon: Icon(Icons.chevron_left_rounded, color: small),
          ),
          Text(
            '$_page / $_totalPages',
            style: TextStyle(fontSize: 12, color: small),
          ),
          IconButton(
            onPressed: _page < _totalPages && !_loading
                ? () => unawaited(_search(page: _page + 1))
                : null,
            icon: Icon(Icons.chevron_right_rounded, color: small),
          ),
        ],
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
    final secondary = TextStyle(
      fontSize: 12.5,
      height: 1.5,
      color: AppColors.textSecondary(context),
    );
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
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 10),
            FutureBuilder<List<LibraryHolding>>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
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
                        Text('正在读取馆藏…', style: secondary),
                      ],
                    ),
                  );
                }
                final holdings = snapshot.data ?? const <LibraryHolding>[];
                if (holdings.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text('暂无馆藏信息', style: secondary),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final holding in holdings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              holding.isAvailable
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.remove_circle_outline_rounded,
                              size: 15,
                              color: holding.isAvailable
                                  ? const Color(0xFF2E7D32)
                                  : AppColors.textSecondary(context),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${holding.room}  ${holding.status}'
                                '${holding.callNo.isEmpty ? '' : '  ${holding.callNo}'}',
                                style: secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _BookRow extends StatelessWidget {
  const _BookRow({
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
    final secondary = TextStyle(
      fontSize: 12,
      height: 1.4,
      color: AppColors.textSecondary(context),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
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
                    style: TextStyle(
                      fontSize: 14,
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
                  size: 18,
                  color: AppColors.textSecondary(context),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(book.metaText, maxLines: 2, overflow: TextOverflow.ellipsis, style: secondary),
            const SizedBox(height: 2),
            Text(
              [
                if (book.callNo.isNotEmpty) '索书号 ${book.callNo}',
                '馆藏 ${book.copies} 册',
                if (book.docTypeName.isNotEmpty) book.docTypeName,
              ].join('  '),
              style: secondary,
            ),
            if (expanded) ...[
              const SizedBox(height: 8),
              if (loading)
                Text('正在读取馆藏…', style: secondary)
              else if (holdings.isEmpty)
                Text('暂无馆藏信息', style: secondary)
              else
                for (final holding in holdings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          holding.isAvailable
                              ? Icons.check_circle_outline_rounded
                              : Icons.remove_circle_outline_rounded,
                          size: 14,
                          color: holding.isAvailable
                              ? const Color(0xFF2E7D32)
                              : AppColors.textSecondary(context),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${holding.room}  ${holding.status}'
                            '${holding.callNo.isEmpty ? '' : '  ${holding.callNo}'}',
                            style: secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}
