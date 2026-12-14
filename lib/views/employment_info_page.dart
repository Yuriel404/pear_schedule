import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/employment_info.dart';
import '../repositories/employment_repository.dart';
import '../services/employment_service.dart';
import '../services/external_link_service.dart';
import '../services/njust_session.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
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

  void _switchColumn(EmploymentColumn column) {
    if (column == _column) return;
    setState(() => _column = column);
    _load(reset: true);
  }

  void _submitSearch(String value) {
    final keyword = value.trim();
    if (keyword == _keyword) return;
    _keyword = keyword;
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('就业信息'),
        backgroundColor: Colors.transparent,
      ),
      body: Column(
        children: [
          _buildColumnBar(context),
          _buildSearchField(context),
          Expanded(child: _buildBody(context)),
        ],
      ),
    );
  }

  Widget _buildColumnBar(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          for (final column in EmploymentColumn.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(column.label),
                selected: column == _column,
                onSelected: (_) => _switchColumn(column),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextField(
        controller: _searchController,
        onSubmitted: _submitSearch,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: '搜索${_column.label}',
          prefixIcon: const Icon(Icons.search_rounded),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          suffixIcon: IconButton(
            icon: const Icon(Icons.search_rounded),
            tooltip: '搜索',
            onPressed: () => _submitSearch(_searchController.text),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return _buildError(context);
    }
    if (_items.isEmpty) {
      return const Center(child: Text('暂无信息'));
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + bottomSafePadding(context)),
      itemCount: _items.length + 1,
      itemBuilder: (context, index) {
        if (index < _items.length) return _buildItem(context, _items[index]);
        return _buildFooter(context);
      },
    );
  }

  Widget _buildError(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '加载失败：$_error',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary(context)),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _load(reset: true),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, EmploymentItem item) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDetail(context, item),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (item.imageUrl != null) _buildThumb(context, item.imageUrl!),
              if (item.imageUrl != null) const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.subtitle!,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        if (item.dateLabel != null &&
                            item.dateLabel!.isNotEmpty)
                          _buildMeta(context, item.dateLabel!),
                        if (item.location != null && item.location!.isNotEmpty)
                          _buildMeta(context, item.location!),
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

  Widget _buildThumb(BuildContext context, String url) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 56,
        height: 56,
        child: CachedNetworkImage(
          url: url,
          fit: BoxFit.cover,
          errorBuilder: (context, _) => Icon(
            Icons.image_not_supported_outlined,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }

  Widget _buildMeta(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context)),
    );
  }

  Widget _buildFooter(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_page?.hasMore != true) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            '已显示全部 ${_page?.total ?? _items.length} 条',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: TextButton(
            onPressed: () => _load(),
            child: Text('加载失败，点此重试：$_error'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: OutlinedButton(
          onPressed: () => _load(),
          child: const Text('加载更多'),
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
        backgroundColor: Colors.transparent,
      ),
      body: _buildContent(context, detail),
      floatingActionButton: detail == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openSource(context, detail),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('查看原文'),
            ),
    );
  }

  Widget _buildContent(BuildContext context, EmploymentDetail? detail) {
    if (_error != null && detail == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '加载失败：$_error',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary(context)),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (detail == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 96 + bottomSafePadding(context)),
      children: [
        Text(
          detail.title,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary(context),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            if (detail.dateLabel != null)
              _buildMeta(context, detail.dateLabel!),
            if (detail.organization != null)
              _buildMeta(context, detail.organization!),
            if (detail.venue != null) _buildMeta(context, detail.venue!),
            if (detail.contact != null) _buildMeta(context, detail.contact!),
          ],
        ),
        const SizedBox(height: 16),
        for (var index = 0; index < detail.sections.length; index++) ...[
          if (detail.sections[index].title case final title?)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 18, bottom: 6),
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
          if (detail.sections[index].body.isNotEmpty)
            LinkedBodyText(
              detail.sections[index].body,
              style: TextStyle(
                fontSize: 14,
                height: 1.7,
                color: AppColors.textPrimary(context),
              ),
              onLinkTap: (uri) => _openLink(context, uri),
            ),
        ],
        for (final url in detail.imageUrls) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: GestureDetector(
              onTap: () => showImagePreview(context, url: url),
              child: CachedNetworkImage(
                url: url,
                fit: BoxFit.contain,
                errorBuilder: (context, _) => Container(
                  padding: const EdgeInsets.all(12),
                  color: AppColors.cardSoft(context),
                  child: Text(
                    '图片加载失败，请查看原文',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (detail.attachments.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            '附件',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          for (final attachment in detail.attachments)
            _buildAttachment(context, attachment),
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
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _openLink(context, Uri.parse(attachment.url)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.accentTint(context),
            borderRadius: BorderRadius.circular(10),
          ),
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
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppColors.accentDeep(context),
                  ),
                ),
              ),
            ],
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: AppColors.accentDeep(context)),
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
