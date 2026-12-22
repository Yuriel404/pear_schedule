import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../models/employment_info.dart';
import '../repositories/employment_repository.dart';
import '../services/external_link_service.dart';
import '../widgets/app_column_pager.dart';
import '../widgets/app_content_skeleton.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_field.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/app_section_card.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/image_preview_dialog.dart';
import '../widgets/linked_body_text.dart';
import 'employment_info_pane.dart';

/// 就业信息列表页。
///
/// 七个栏目共用一套公开接口，切换栏目只改请求体里的参数。页面使用统一的
/// 栏目标签 + 左右滑动分页，每个栏目独立维护列表状态；打开时先回显本地缓存
/// 的第一页，并在后台预取相邻栏目的第一页。
class EmploymentInfoPage extends StatefulWidget {
  const EmploymentInfoPage({super.key, this.repository});

  /// 供测试注入；正式运行时复用 AppScope 中的共享仓储。
  final EmploymentRepository? repository;

  @override
  State<EmploymentInfoPage> createState() => _EmploymentInfoPageState();
}

class _EmploymentInfoPageState extends State<EmploymentInfoPage> {
  late final EmploymentRepository _repository =
      widget.repository ?? AppScope.of(context).employment;

  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final Map<EmploymentColumn, GlobalKey<EmploymentColumnPaneState>> _paneKeys =
      {
        for (final column in EmploymentColumn.values)
          column: GlobalKey<EmploymentColumnPaneState>(),
      };
  bool _searchOpen = false;
  EmploymentColumn _column = EmploymentColumn.jobs;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _preloadAround(_column);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _preloadAround(EmploymentColumn column) {
    final index = EmploymentColumn.values.indexOf(column);
    unawaited(
      _repository.preloadColumns([
        if (index > 0) EmploymentColumn.values[index - 1],
        if (index + 1 < EmploymentColumn.values.length)
          EmploymentColumn.values[index + 1],
      ]),
    );
  }

  Future<void> _refresh() async {
    final pane = _paneKeys[_column]?.currentState;
    await pane?.refreshFromUser();
  }

  void _switchColumn(EmploymentColumn column) {
    if (column == _column) return;
    setState(() => _column = column);
    _preloadAround(column);
  }

  void _submitSearch(String value) {
    FocusScope.of(context).unfocus();
    final keyword = value.trim();
    setState(() {
      _searchOpen = false;
      _keyword = keyword;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    if (_keyword.isEmpty) {
      setState(() {});
      return;
    }
    setState(() => _keyword = '');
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
              onPressed: _refresh,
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
        child: Column(
          children: [
            if (_searchOpen) _buildSearchField(context),
            Expanded(
              child: AppColumnPager(
                tabs: [
                  for (final column in EmploymentColumn.values)
                    AppColumnTab(key: column.id, label: column.label),
                ],
                selectedKey: _column.id,
                onSelected: (key) {
                  final column = EmploymentColumn.values.firstWhere(
                    (item) => item.id == key,
                    orElse: () => _column,
                  );
                  _switchColumn(column);
                },
                itemBuilder: (context, tab, index) {
                  final column = EmploymentColumn.values[index];
                  return EmploymentColumnPane(
                    key: _paneKeys[column],
                    repository: _repository,
                    column: column,
                    keyword: _keyword,
                    onClearSearch: _clearSearch,
                  );
                },
              ),
            ),
          ],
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
              onPressed: () => _submitSearch(_searchController.text),
              child: const Text('搜索'),
            ),
          ),
        ],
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
          child: AppAnimatedContent(child: _buildContent(context, detail)),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, EmploymentDetail? detail) {
    if (_error != null && detail == null) {
      return KeyedSubtree(
        key: const ValueKey('employment-detail-error'),
        child: AppEmptyState(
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
        ),
      );
    }
    if (detail == null) {
      return const AppArticleSkeleton(
        key: ValueKey('employment-article-skeleton'),
      );
    }
    final meta = [
      detail.dateLabel,
      detail.organization,
      detail.venue,
      detail.contact,
    ].whereType<String>().where((value) => value.trim().isNotEmpty).toList();
    return KeyedSubtree(
      key: ValueKey('employment-detail-content-${widget.id}'),
      child: SelectionArea(
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            96 + bottomSafePadding(context),
          ),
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
                children: [
                  for (final value in meta) _buildMeta(context, value),
                ],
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
        ),
      ),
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
