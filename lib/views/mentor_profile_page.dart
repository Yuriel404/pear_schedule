import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../models/mentor_roster.dart';
import '../services/mentor_mirror_service.dart';
import '../widgets/app_section_card.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/mentor_loading.dart';
import '../widgets/mentor_time_note.dart';

/// 单个导师的档案。
///
/// 数据来自导师信息镜像的 `/data/profile/{key}.json`。档案正文按小节原样展示，
/// 不做字段映射：键值表形式的小节（基本情况、指导学科）按「标签 + 取值」列，
/// 自由内容形式的小节（工作经历、发表论文）按段落或表格列。字段集合随学校配置
/// 变化，写死字段名一定会过期。
///
/// 照片另发一次请求（`/data/photo/{key}.webp`），没有照片时用姓名首字占位。
class MentorProfilePage extends StatefulWidget {
  const MentorProfilePage({
    super.key,
    required this.mentorKey,
    required this.mentorName,
    this.isDoctoral = false,
    this.collegeName = '',
  });

  /// 档案键，档案地址的 SHA-1。取数与缓存都用它。
  final String mentorKey;

  /// 名单里带过来的姓名，档案取到之前先用它当标题。
  final String mentorName;

  /// 名单里归在「博导」段落下的标记，仅用于取到档案前的抬头。
  final bool isDoctoral;

  /// 名单里带过来的学院名称，档案取到之前先用它。
  final String collegeName;

  @override
  State<MentorProfilePage> createState() => _MentorProfilePageState();
}

class _MentorProfilePageState extends State<MentorProfilePage> {
  late final AppDependencies _dependencies = AppScope.of(context);
  late final _repository = _dependencies.mentorRoster;

  MentorProfile? _profile;

  /// 镜像生成这片数据的时间，取自总索引。档案 JSON 里只有内容变化时间。
  DateTime? _generatedAt;

  /// 照片字节。不进存档，命中缓存后仍要单独取一次。
  Uint8List? _photo;

  /// 第一次取数是否已经有结果（命中缓存、成功、失败都算）。首帧用它决定显示
  /// 骨架屏还是空状态，避免闪一下「还没有取到」。
  bool _booted = false;
  bool _loading = false;
  bool _photoLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    await _loadGeneratedAt();
    final cached = _repository.cachedProfile(widget.mentorKey);
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _profile = cached;
        _booted = true;
      });
      unawaited(_loadPhoto());
      if (_repository.isFresh(cached.cachedAt)) return;
    }
    await _refresh();
  }

  /// 索引的生产时间。读的是目录页写下的同一份存档，不额外发请求。
  Future<void> _loadGeneratedAt() async {
    final repository = _dependencies.mentorDirectory;
    final directory = repository.cached ?? await repository.restore();
    if (!mounted || directory == null) return;
    setState(() => _generatedAt = directory.generatedAt);
  }

  /// 只取照片。照片是附加内容，取不到就显示占位，不打扰用户。
  Future<void> _loadPhoto() async {
    if (_photo != null || _photoLoading) return;
    if (widget.mentorKey.isEmpty) return;
    _photoLoading = true;
    try {
      final bytes = await _repository.photo(widget.mentorKey);
      if (!mounted || bytes == null) return;
      setState(() => _photo = bytes);
    } on MentorMirrorException {
      // 照片取不到不影响档案正文。
    } finally {
      _photoLoading = false;
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final diagnostics = _dependencies.diagnostics;
    try {
      final profile = await _repository.refreshProfile(widget.mentorKey);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _booted = true;
        _loading = false;
      });
      unawaited(_loadPhoto());
    } on MentorMirrorException catch (error) {
      diagnostics.addAction('导师档案  加载失败', detail: error.message, isError: true);
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _booted = true;
        _loading = false;
      });
    } catch (error) {
      diagnostics.addAction('导师档案  加载失败', detail: '$error', isError: true);
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请稍后重试';
        _booted = true;
        _loading = false;
      });
    }
  }

  Future<void> _openSource() async {
    final url = _profile?.sourceUrl ?? '';
    if (url.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _dependencies.links.open(url);
    if (ok) return;
    AppToast.showOn(messenger, '链接打开失败', error: true);
  }

  /// 取值：按标签精确匹配，去掉空格比较（镜像里的标签是「姓 名」）。
  String? _valueOf(MentorProfile profile, String label) {
    for (final field in profile.fields) {
      if (field.label.replaceAll(' ', '') == label) {
        final value = field.value.trim();
        if (value.isNotEmpty) return value;
      }
    }
    return null;
  }

  /// 抬头已经展示过的字段，下面的小节里不再重复。
  ///
  /// 「所在学院」「研究方向」不在其中：它们出现在每个「指导学科」小节里，一位
  /// 导师可能带三个学科、三个研究方向，收进抬头只会剩下第一个。
  static const Set<String> _shownInHero = {'姓名', '技术职称', '导师类别'};

  bool _shownInHeroLabel(String label) =>
      _shownInHero.contains(label.replaceAll(' ', ''));

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final title = (profile?.name.isNotEmpty ?? false)
        ? profile!.name
        : widget.mentorName;
    final canOpenSource = profile?.sourceUrl.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : () => unawaited(_refresh()),
              icon: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          if (canOpenSource)
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (value) {
                if (value == 'source') unawaited(_openSource());
              },
              itemBuilder: (context) => const [
                PopupMenuItem<String>(value: 'source', child: Text('在浏览器中打开')),
              ],
            ),
        ],
      ),
      body: AppRefreshView(
        onRefresh: _refresh,
        child: SelectionArea(
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              24 + bottomSafePadding(context),
            ),
            children: [
              if (_loading && profile != null) ...[
                const MentorLoading(),
                const SizedBox(height: 12),
              ],
              if (profile != null) _buildHero(profile),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _buildErrorCard(hasCache: profile != null),
              ],
              const SizedBox(height: 14),
              if (profile == null && !_booted)
                const MentorLoading(itemCount: 5)
              else if (profile == null)
                _buildEmptyHint()
              else
                for (final section in profile.sections)
                  if (_hasVisibleContent(section))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _SectionCard(
                        caption: section.caption,
                        fields: _rowsOf(section),
                        items: section.items,
                      ),
                    ),
              if (profile != null &&
                  (canOpenSource || profile.updatedAt.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _buildSourceNote(profile),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHero(MentorProfile profile) {
    final foreground = AppColors.heroOnSurface(context);
    final title = _valueOf(profile, '技术职称');
    final category =
        _valueOf(profile, '导师类别') ??
        (profile.doctoral || widget.isDoctoral ? '博导' : null);
    final college = profile.college.isNotEmpty
        ? profile.college
        : widget.collegeName;
    final discipline = profile.discipline;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.heroSurface(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPhoto(foreground, profile),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.name.isEmpty ? widget.mentorName : profile.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                if (title != null || category != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    [title, category].whereType<String>().join('　'),
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.9),
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ],
                if (college.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    college,
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.72),
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
                if (discipline.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    discipline,
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.72),
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 档案照片，尺寸与镜像站一致（91×113，圆角 8）。没有照片时用姓名首字占位。
  Widget _buildPhoto(Color foreground, MentorProfile profile) {
    final photo = _photo;
    final name = profile.name.isEmpty ? widget.mentorName : profile.name;
    final initial = name.isEmpty ? '导' : name.characters.first;

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 91,
        height: 113,
        child: photo != null
            ? Image.memory(
                photo,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) =>
                    _initialBox(foreground, initial),
              )
            : _initialBox(foreground, initial),
      ),
    );
  }

  Widget _initialBox(Color foreground, String initial) {
    return ColoredBox(
      color: foreground.withValues(alpha: 0.12),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w600,
            color: foreground.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }

  bool _hasVisibleContent(MentorProfileSection section) =>
      _rowsOf(section).isNotEmpty || section.items.isNotEmpty;

  /// 一组里要展示的行：抬头已经出现过的字段不重复。
  List<MentorProfileField> _rowsOf(MentorProfileSection section) => [
    for (final field in section.fields)
      if (field.value.trim().isNotEmpty && !_shownInHeroLabel(field.label))
        field,
  ];

  Widget _buildSourceNote(MentorProfile profile) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MentorTimeNote(
                generatedAt: _generatedAt ?? profile.fetchedAt,
                fetchedAt: profile.fetchedAt,
                color: secondary,
              ),
              if (profile.updatedAt.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  '源页面标注 ${profile.updatedAt}',
                  style: TextStyle(fontSize: 11, height: 1.4, color: secondary),
                ),
              ],
            ],
          ),
        ),
        if (profile.sourceUrl.isNotEmpty)
          TextButton(
            onPressed: () => unawaited(_openSource()),
            child: const Text('查看原文'),
          ),
      ],
    );
  }

  Widget _buildErrorCard({required bool hasCache}) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hasCache ? '${_error ?? '更新失败'}，下面显示的是上次缓存' : _error ?? '更新失败',
              style: TextStyle(fontSize: 12, height: 1.4, color: secondary),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: _loading ? null : () => unawaited(_refresh()),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyHint() {
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(Icons.badge_outlined, size: 40, color: secondary),
          const SizedBox(height: 12),
          Text('还没有取到导师档案', style: TextStyle(fontSize: 13, color: secondary)),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _loading ? null : () => unawaited(_refresh()),
            child: const Text('重新获取'),
          ),
        ],
      ),
    );
  }
}

/// 一个小节：标题、键值行、自由内容块。
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.caption,
    required this.fields,
    required this.items,
  });

  final String caption;
  final List<MentorProfileField> fields;
  final List<MentorProfileItem> items;

  /// 有多列的内容块按表格排，全是单列的按段落排，与镜像站的档案页一致。
  bool get _isTable => items.any((item) => item.cells.length > 1);

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              caption,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: AppColors.accentDeep(context),
              ),
            ),
          ),
        AppSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          elevated: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < fields.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 0.6,
                    color: AppColors.divider(context).withValues(alpha: 0.5),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 86,
                        child: Text(
                          fields[i].label,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          fields[i].value,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (items.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(
                    top: fields.isEmpty ? 10 : 2,
                    bottom: 10,
                  ),
                  child: _isTable
                      ? _buildTable(context, secondary)
                      : _buildParagraphs(context),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildParagraphs(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: Text(
              items[i].text,
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTable(BuildContext context, Color secondary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              thickness: 0.6,
              color: AppColors.divider(context).withValues(alpha: 0.5),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < items[i].cells.length; c++) ...[
                  if (c > 0) const SizedBox(width: 10),
                  Expanded(
                    // 首列是题目或名称，给一倍权重；其余列更窄，按列数均分。
                    flex: c == 0 ? 3 : 2,
                    child: Text(
                      items[i].cells[c],
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: c == 0
                            ? AppColors.textPrimary(context)
                            : secondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
