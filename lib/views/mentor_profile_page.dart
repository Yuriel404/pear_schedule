import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/mentor_roster.dart';
import '../services/mentor_roster_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/list_skeleton.dart';
import '../widgets/mentor_web_bridge.dart';

/// 单个导师的档案。
///
/// 数据来自 `gsmis.njust.edu.cn/open/TutorInfo.aspx`，页面在瑞数动态防护后面，
/// 由隐藏网页视图取 DOM 后解析（标签格与取值格交错，字段集合随学校配置变化，
/// 因此按出现顺序原样展示，不做字段映射）。取到即缓存七天。
class MentorProfilePage extends StatefulWidget {
  const MentorProfilePage({
    super.key,
    required this.mentorName,
    required this.url,
    this.isDoctoral = false,
  });

  /// 名单里带过来的姓名，档案取到之前先用它当标题。
  final String mentorName;

  final String url;

  /// 名单里归在「博导」段落下的标记，仅用于取到档案前的副标题。
  final bool isDoctoral;

  @override
  State<MentorProfilePage> createState() => _MentorProfilePageState();
}

class _MentorProfilePageState extends State<MentorProfilePage> {
  late final AppDependencies _dependencies = AppScope.of(context);
  late final _repository = _dependencies.mentorRoster;

  MentorProfile? _profile;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final cached = _repository.cachedProfile(widget.url);
    if (!mounted) return;
    if (cached != null) {
      setState(() => _profile = cached);
      if (_repository.isFresh(cached.fetchedAt)) return;
    }
    if (!MentorWebBridge.isSupported) return;
    await _refresh();
  }

  /// 下拉刷新。没有网页视图时不做任何事，失败的必定是这条路。
  Future<void> _pullToRefresh() =>
      MentorWebBridge.isSupported ? _refresh() : Future<void>.value();

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final diagnostics = _dependencies.diagnostics;
    try {
      final profile = await _repository.refreshProfile(widget.url);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _loading = false;
      });
    } on MentorFetchException catch (error) {
      diagnostics.addAction('导师档案  加载失败', detail: error.message, isError: true);
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } on MentorParseException catch (error) {
      diagnostics.addAction('导师档案  解析失败', detail: error.message, isError: true);
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      diagnostics.addAction('导师档案  加载失败', detail: '$error', isError: true);
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _openInBrowser() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _dependencies.links.open(widget.url);
    if (ok) return;
    messenger.showSnackBar(const SnackBar(content: Text('链接打开失败')));
  }

  /// 取值：先按标签精确匹配（去掉空格比较，页面里写的是「姓　名」）。
  String? _valueOf(MentorProfile profile, String label) {
    for (final field in profile.fields) {
      if (field.label.replaceAll(' ', '') == label) {
        final value = field.value.trim();
        if (value.isNotEmpty) return value;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final title = (profile?.name.isNotEmpty ?? false)
        ? profile!.name
        : widget.mentorName;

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
          IconButton(
            tooltip: '刷新',
            onPressed: _loading || !MentorWebBridge.isSupported
                ? null
                : () => unawaited(_refresh()),
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (value) {
              if (value == 'browser') unawaited(_openInBrowser());
            },
            itemBuilder: (context) => const [
              PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _pullToRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            24 + bottomSafePadding(context),
          ),
          children: [
            if (profile != null) _buildHero(profile),
            if (!MentorWebBridge.isSupported) ...[
              const SizedBox(height: 12),
              _buildUnsupportedCard(),
            ] else if (_error != null) ...[
              const SizedBox(height: 12),
              _buildErrorCard(hasCache: profile != null),
            ],
            const SizedBox(height: 14),
            if (profile == null && _loading)
              const ListSkeleton(itemCount: 5)
            else if (profile == null)
              _buildEmptyHint()
            else
              for (final section in profile.sections)
                if (_rowsOf(section).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _SectionCard(
                      caption: section.caption,
                      rows: _rowsOf(section),
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  /// 一组里要展示的行：姓名与研究方向已经在顶部出现过，不重复。
  List<MentorProfileField> _rowsOf(MentorProfileSection section) => [
    for (final field in section.fields)
      if (field.value.trim().isNotEmpty &&
          field.label.replaceAll(' ', '') != '姓名' &&
          field.label.replaceAll(' ', '') != '研究方向')
        field,
  ];

  Widget _buildHero(MentorProfile profile) {
    final foreground = AppColors.heroOnSurface(context);
    final title = _valueOf(profile, '技术职称');
    final category = _valueOf(profile, '导师类别') ??
        (widget.isDoctoral ? '博导' : null);
    final college = _valueOf(profile, '所在学院');
    final areas = profile.researchAreas;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.heroSurface(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            profile.name.isEmpty ? widget.mentorName : profile.name,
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
          if (college != null) ...[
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
          if (areas != null) ...[
            const SizedBox(height: 12),
            Text(
              '研究方向',
              style: TextStyle(
                color: foreground.withValues(alpha: 0.7),
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              areas,
              style: TextStyle(
                color: foreground,
                fontSize: 12.5,
                height: 1.55,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUnsupportedCard() {
    final secondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '当前平台请在浏览器中查看',
              style: TextStyle(fontSize: 12, height: 1.4, color: secondary),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: () => unawaited(_openInBrowser()),
            child: const Text('打开'),
          ),
        ],
      ),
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
              hasCache
                  ? '${_error ?? '更新失败'}，下面显示的是上次缓存'
                  : _error ?? '更新失败',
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
    // 不支持应用内加载时，上面已经有说明卡片，这里不再重复一遍空状态。
    if (!MentorWebBridge.isSupported) return const SizedBox.shrink();
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(Icons.badge_outlined, size: 40, color: secondary),
          const SizedBox(height: 12),
          Text(
            '还没有取到导师档案',
            style: TextStyle(fontSize: 13, color: secondary),
          ),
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

/// 一组「标签 + 取值」。取值用可选中文本，方便复制邮箱与地址。
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.caption, required this.rows});

  final String caption;
  final List<MentorProfileField> rows;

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
                letterSpacing: 0.3,
                color: AppColors.accentDeep(context),
              ),
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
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
                          rows[i].label,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SelectableText(
                          rows[i].value,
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
            ],
          ),
        ),
      ],
    );
  }
}
