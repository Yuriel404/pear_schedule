import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../models/employment_info.dart';
import '../repositories/employment_repository.dart';
import '../services/employment_service.dart';
import '../services/external_link_service.dart';
import '../services/njust_session.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_field.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/list_skeleton.dart';
import '../widgets/image_preview_dialog.dart';
import '../widgets/linked_body_text.dart';

/// 就业信息列表页。
///
/// 七个栏目共用一套公开接口，切换栏目只改请求体里的参数。图片地址直接交给
/// [CachedNetworkImage]，不经过 JSON 代理。
class EmploymentInfoPage extends StatefulWidget {
  const EmploymentInfoPage({super.key, this.repository});

  /// 供测试注入；正式运行时按当前诊断日志创建。
  final EmploymentRepository? repository;

  @override
  State<EmploymentInfoPage> createState() => _EmploymentInfoPageState();
}

class _EmploymentInfoPageState extends State<EmploymentInfoPage> {
  late final EmploymentRepository _repository =
      widget.repository ??
      EmploymentRepository(
        service: EmploymentService(
          sessionFactory: () =>
              NjustSession(diagnostics: AppScope.maybeOf(context)?.diagnostics),
        ),
      );

  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searchOpen = false;
  EmploymentColumn _column = EmploymentColumn.jobs;
  String _keyword = '';
  List<EmploymentItem> _items = const [];
  EmploymentPage? _page;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _items = const [];
      _page = null;
    }
    final requestedPage = reset ? 1 : (_page?.page ?? 1) + 1;
    setState(() => _loading = true);
    try {
      final result = await _repository.loadPage(
        _column,
        page: requestedPage,
        keyword: _keyword,
      );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...result.records];
        _page = result;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final result = await _repository.loadPage(
        _column,
        page: 1,
        keyword: _keyword,
      );
      if (!mounted) return;
      setState(() {
        _items = result.records;
        _page = result;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
      AppToast.show(context, '刷新失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _switchColumn(EmploymentColumn column) {
    if (column == _column) return;
    setState(() => _column = column);
    _load(reset: true);
  }

  void _submitSearch(String value) {
    FocusScope.of(context).unfocus();
    final keyword = value.trim();
    if (mounted) setState(() => _searchOpen = false);
    if (keyword == _keyword) return;
    _keyword = keyword;
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('就业信息'),
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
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
        child: SizedBox.expand(
          child: Column(
            children: [
              if (_searchOpen) _buildSearchField(context),
              _buildColumnBar(context),
              Expanded(
                child: AppRefreshView(
                  onRefresh: _refresh,
                  child: _buildBody(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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

  Widget _buildColumnBar(BuildContext context) {
    final selected = AppColors.accentDeep(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        children: [
          for (final column in EmploymentColumn.values) ...[
            ChoiceChip(
              label: Text(column.label),
              selected: column == _column,
              onSelected: (_) => _switchColumn(column),
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              labelStyle: AppType.caption.copyWith(
                fontWeight: column == _column
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: column == _column
                    ? selected
                    : AppColors.textPrimary(context),
              ),
              backgroundColor: AppColors.cardSoft(context),
              selectedColor: selected.withValues(alpha: 0.12),
              side: BorderSide(
                color: column == _column
                    ? selected.withValues(alpha: 0.35)
                    : AppColors.divider(context),
              ),
              shape: const StadiumBorder(),
            ),
            if (column != EmploymentColumn.values.last)
              const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: AppTextField(
              controller: _searchController,
              focusNode: _searchFocus,
              hintText: '搜索${_column.label}',
              prefixIcon: Icons.search_rounded,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              onSubmitted: _submitSearch,
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: _clearSearch,
                    ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: _loading
                  ? null
                  : () => _submitSearch(_searchController.text),
              child: const Text('搜索'),
            ),
          ),
        ],
      ),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    if (_keyword.isEmpty) {
      setState(() {});
      return;
    }
    _keyword = '';
    _load(reset: true);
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
                '共 ${_page?.total ?? _items.length} 条',
                style: AppType.caption.copyWith(
                  color: AppColors.textSecondary(context),
                ),
              ),
              const Spacer(),
              if (_keyword.isNotEmpty)
                Flexible(
                  child: Text(
                    '“$_keyword”',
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
                return _EmploymentCard(
                  key: ValueKey('employment-${item.column.id}-${item.id}'),
                  item: item,
                  onTap: () => _openDetail(context, item),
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
    final hasKeyword = _keyword.isNotEmpty;
    return AppEmptyState(
      icon: Icons.work_outline_rounded,
      title: hasKeyword ? '没有找到相关${_column.label}' : '暂无${_column.label}',
      message: hasKeyword ? '换个关键词试试' : '稍后再来看看',
      scrollable: true,
      actions: [
        if (hasKeyword)
          TextButton(onPressed: _clearSearch, child: const Text('清空搜索')),
        if (!_loading)
          FilledButton.tonalIcon(
            onPressed: () => _load(reset: true),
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
          onPressed: () => _load(reset: true),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('重试'),
        ),
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    if (_loading) {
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
            onPressed: () => _load(),
            child: const Text('加载失败，点此重试'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: () => _load(),
          icon: const Icon(Icons.expand_more_rounded, size: 18),
          label: const Text('加载更多'),
        ),
      ),
    );
  }

  Future<void> _openDetail(BuildContext context, EmploymentItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EmploymentDetailPage(
          repository: _repository,
          column: item.column,
          id: item.id,
          item: item,
        ),
        settings: RouteSettings(name: '/employment-detail/${item.column.id}'),
      ),
    );
  }
}

/// 就业信息详情页。
class EmploymentDetailPage extends StatefulWidget {
  const EmploymentDetailPage({
    super.key,
    required this.repository,
    required this.column,
    required this.id,
    this.item,
  });

  final EmploymentRepository repository;
  final EmploymentColumn column;
  final String id;
  final EmploymentItem? item;

  @override
  State<EmploymentDetailPage> createState() => _EmploymentDetailPageState();
}

class _EmploymentDetailPageState extends State<EmploymentDetailPage> {
  EmploymentDetail? _detail;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final detail = await widget.repository.loadDetail(
        widget.column,
        widget.id,
      );
      if (!mounted) return;
      setState(() => _detail = detail);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.column.label),
        actions: [
          IconButton(
            tooltip: '查看原文',
            onPressed: detail == null
                ? null
                : () => _openSource(context, detail),
            icon: const Icon(Icons.open_in_new_rounded),
          ),
        ],
      ),
      body: AppPageBody(
        maxWidth: 840,
        child: AppRefreshView(
          onRefresh: _load,
          child: _buildContent(context, detail),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, EmploymentDetail? detail) {
    if (_error != null && detail == null) {
      return AppEmptyState(
        icon: Icons.cloud_off_rounded,
        title: '加载失败',
        message: _error,
        scrollable: true,
        actions: [
          FilledButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('重试'),
          ),
        ],
      );
    }
    if (detail == null) return const ListSkeleton(itemCount: 3);
    final meta = [
      detail.dateLabel,
      detail.organization,
      detail.venue,
      detail.contact,
    ].whereType<String>().where((value) => value.trim().isNotEmpty).toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 96 + bottomSafePadding(context)),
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
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [for (final value in meta) _buildMeta(context, value)],
          ),
        ],
        if (detail.sections.isNotEmpty || detail.imageUrls.isNotEmpty) ...[
          const SizedBox(height: 14),
          AppSectionCard(
            padding: const EdgeInsets.all(16),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (
                  var index = 0;
                  index < detail.sections.length;
                  index++
                ) ...[
                  if (detail.sections[index].title case final title?)
                    Padding(
                      padding: EdgeInsets.only(
                        top: index == 0 ? 0 : 18,
                        bottom: 6,
                      ),
                      child: Text(
                        title,
                        style: AppType.section.copyWith(
                          color: AppColors.textPrimary(context),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (detail.sections[index].body.isNotEmpty)
                    LinkedBodyText(
                      detail.sections[index].body,
                      style: AppType.body.copyWith(
                        height: 1.7,
                        color: AppColors.textPrimary(context),
                      ),
                      onLinkTap: (uri) => _openLink(context, uri),
                    ),
                ],
                for (final url in detail.imageUrls) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.medium),
                    child: GestureDetector(
                      onTap: () => showImagePreview(
                        context,
                        url: url,
                        title: detail.title,
                      ),
                      child: CachedNetworkImage(
                        url: url,
                        fit: BoxFit.contain,
                        errorBuilder: (context, _) => Container(
                          padding: const EdgeInsets.all(12),
                          color: AppColors.cardSoft(context),
                          child: Text(
                            '图片加载失败，请查看原文',
                            style: AppType.caption.copyWith(
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (detail.attachments.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppSectionCard(
            title: '附件',
            density: AppSectionDensity.compact,
            child: Column(
              children: [
                for (final attachment in detail.attachments)
                  _buildAttachment(context, attachment),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAttachment(
    BuildContext context,
    EmploymentAttachment attachment,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.medium),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openLink(context, Uri.parse(attachment.url)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  _attachmentIcon(attachment.url),
                  size: 18,
                  color: AppColors.accentDeep(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    attachment.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption.copyWith(
                      height: 1.4,
                      color: AppColors.accentDeep(context),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 附件按扩展名换图标，PDF 这类正文即文件的条目一眼能看出来。
  IconData _attachmentIcon(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
    if (path.endsWith('.xls') ||
        path.endsWith('.xlsx') ||
        path.endsWith('.csv')) {
      return Icons.table_chart_rounded;
    }
    if (path.endsWith('.doc') || path.endsWith('.docx')) {
      return Icons.description_rounded;
    }
    if (path.endsWith('.zip') ||
        path.endsWith('.rar') ||
        path.endsWith('.7z')) {
      return Icons.folder_zip_rounded;
    }
    return Icons.attach_file_rounded;
  }

  Widget _buildMeta(BuildContext context, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: Text(
        text,
        style: AppType.caption.copyWith(
          color: AppColors.textSecondary(context),
        ),
      ),
    );
  }

  Future<void> _openSource(
    BuildContext context,
    EmploymentDetail detail,
  ) async {
    final url = employmentSourceUrl(
      widget.column,
      widget.id,
      externalLink: detail.link,
    );
    await _openLink(context, Uri.parse(url));
  }

  Future<void> _openLink(BuildContext context, Uri uri) async {
    final opened = await ExternalLinkService().open(uri);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('没有打开浏览器，请允许打开外部链接')));
    }
  }
}

/// 就业信息列表卡片。
///
/// 七个栏目的数据字段不同，但列表观感统一：左侧固定 64 的媒体位（招聘岗位
/// 没有图片时用栏目图标占位），中间标题/副标题/时间地点，右侧一个进入箭头。
/// 不再直接用 `Card`，避免默认阴影、圆角和内边距与其它列表页不一致。
class _EmploymentCard extends StatelessWidget {
  const _EmploymentCard({super.key, required this.item, required this.onTap});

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
        child: InkWell(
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
          // 图片坏了也不补图标：没有可用图片时就该保持空白，不拿占位图充当内容。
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
