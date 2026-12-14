import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/mentor_roster.dart';
import '../services/mentor_roster_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/list_skeleton.dart';
import '../widgets/mentor_web_bridge.dart';
import 'mentor_profile_page.dart';

/// 一个学院的导师名单。
///
/// 数据来自 `gsmis.njust.edu.cn/open/DsDir_View.aspx`，页面在瑞数动态防护
/// 后面，由隐藏网页视图取 DOM 后本地解析（见 `widgets/mentor_web_bridge.dart`），
/// 取到即缓存七天。按一级学科分组，组内再分博导与硕导。
class MentorRosterPage extends StatefulWidget {
  const MentorRosterPage({
    super.key,
    required this.collegeName,
    required this.url,
  });

  final String collegeName;

  /// 官方名单页地址。缓存键、抓取地址、浏览器兜底都用它。
  final String url;

  @override
  State<MentorRosterPage> createState() => _MentorRosterPageState();
}

class _MentorRosterPageState extends State<MentorRosterPage> {
  late final AppDependencies _dependencies = AppScope.of(context);
  late final _repository = _dependencies.mentorRoster;

  final TextEditingController _search = TextEditingController();

  MentorRoster? _roster;
  bool _loading = false;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// 先给缓存，再判断要不要联网；七天内不再打扰校方服务器。
  Future<void> _start() async {
    final cached = _repository.cachedRoster(widget.url);
    if (!mounted) return;
    if (cached != null) {
      setState(() => _roster = cached);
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
      final roster = await _repository.refreshRoster(widget.url);
      if (!mounted) return;
      setState(() {
        _roster = roster;
        _loading = false;
      });
    } on MentorFetchException catch (error) {
      diagnostics.addAction('导师名单  加载失败', detail: error.message, isError: true);
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } on MentorParseException catch (error) {
      diagnostics.addAction('导师名单  解析失败', detail: error.message, isError: true);
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      diagnostics.addAction('导师名单  加载失败', detail: '$error', isError: true);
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
    AppToast.showOn(messenger, '链接打开失败', error: true);
  }

  void _openMentor(MentorRef mentor) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/mentor-info/profile'),
        builder: (_) => MentorProfilePage(
          mentorName: mentor.name,
          url: mentor.url,
          isDoctoral: mentor.isDoctoral,
        ),
      ),
    );
  }

  /// 搜索时把每个学科里的导师过滤一遍；学科名本身命中就保留整组。
  List<MentorDiscipline> get _visible {
    final roster = _roster;
    if (roster == null) return const <MentorDiscipline>[];
    if (_query.isEmpty) return roster.disciplines;

    final result = <MentorDiscipline>[];
    for (final discipline in roster.disciplines) {
      if (discipline.discipline.contains(_query)) {
        result.add(discipline);
        continue;
      }
      final hits = [
        for (final ref in discipline.supervisors)
          if (ref.name.contains(_query)) ref,
      ];
      if (hits.isEmpty) continue;
      result.add(
        MentorDiscipline(
          department: discipline.department,
          discipline: discipline.discipline,
          supervisors: hits,
        ),
      );
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final roster = _roster;
    final visible = _visible;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.collegeName,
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
            if (roster != null) _buildHeader(roster),
            if (roster != null && roster.supervisorCount >= 20) ...[
              const SizedBox(height: 12),
              _buildSearchField(),
            ],
            if (!MentorWebBridge.isSupported) ...[
              const SizedBox(height: 12),
              _buildUnsupportedCard(),
            ] else if (_error != null) ...[
              const SizedBox(height: 12),
              _buildErrorCard(hasCache: roster != null),
            ],
            const SizedBox(height: 12),
            if (roster == null && _loading)
              const ListSkeleton(itemCount: 4)
            else if (visible.isEmpty)
              _buildEmptyHint(roster == null)
            else
              for (final discipline in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _DisciplineCard(
                    discipline: discipline,
                    onTap: _openMentor,
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(MentorRoster roster) {
    final foreground = AppColors.heroOnSurface(context);
    final doctoral = roster.disciplines.expand((d) => d.doctoral).length;
    final master = roster.disciplines.expand((d) => d.master).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: AppColors.heroSurface(context),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                roster.department.isEmpty
                    ? widget.collegeName
                    : roster.department,
                style: TextStyle(
                  color: foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${roster.disciplines.length} 个学科'
                '　$doctoral 位博导'
                '　$master 位硕导',
                style: TextStyle(
                  color: foreground.withValues(alpha: 0.86),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '更新于 ${_formatTime(roster.fetchedAt)}',
                style: TextStyle(
                  color: foreground.withValues(alpha: 0.68),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSearchField() {
    final secondary = AppColors.textSecondary(context);
    return TextField(
      controller: _search,
      onChanged: (value) => setState(() => _query = value.trim()),
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: AppColors.card(context),
        hintText: '搜索导师或学科',
        hintStyle: TextStyle(fontSize: 14, color: secondary),
        prefixIcon: Icon(Icons.search_rounded, size: 20, color: secondary),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: '清空',
                icon: Icon(Icons.close_rounded, size: 18, color: secondary),
                onPressed: () {
                  _search.clear();
                  setState(() => _query = '');
                },
              ),
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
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

  Widget _buildEmptyHint(bool noCache) {
    // 不支持应用内加载时，上面已经有说明卡片，这里不再重复一遍空状态。
    if (!MentorWebBridge.isSupported) return const SizedBox.shrink();
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(Icons.groups_outlined, size: 40, color: secondary),
          const SizedBox(height: 12),
          Text(
            noCache ? '还没有取到导师名单' : '没有匹配的导师',
            style: TextStyle(fontSize: 13, color: secondary),
          ),
          if (noCache) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _loading ? null : () => unawaited(_refresh()),
              child: const Text('重新获取'),
            ),
          ],
        ],
      ),
    );
  }

  static String _formatTime(DateTime time) {
    final local = time.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.month}月${local.day}日 $hour:$minute';
  }
}

/// 一个一级学科：标题、人数，下面按博导 / 硕导分组列出姓名。
class _DisciplineCard extends StatelessWidget {
  const _DisciplineCard({required this.discipline, required this.onTap});

  final MentorDiscipline discipline;
  final ValueChanged<MentorRef> onTap;

  @override
  Widget build(BuildContext context) {
    final doctoral = discipline.doctoral;
    final master = discipline.master;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  discipline.discipline,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${discipline.supervisors.length} 人',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
          if (doctoral.isNotEmpty) ...[
            const SizedBox(height: 12),
            _SupervisorGroup(
              label: '博导',
              supervisors: doctoral,
              emphasized: true,
              onTap: onTap,
            ),
          ],
          if (master.isNotEmpty) ...[
            const SizedBox(height: 12),
            _SupervisorGroup(
              label: '硕导',
              supervisors: master,
              emphasized: false,
              onTap: onTap,
            ),
          ],
        ],
      ),
    );
  }
}

class _SupervisorGroup extends StatelessWidget {
  const _SupervisorGroup({
    required this.label,
    required this.supervisors,
    required this.emphasized,
    required this.onTap,
  });

  final String label;
  final List<MentorRef> supervisors;
  final bool emphasized;
  final ValueChanged<MentorRef> onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label ${supervisors.length}',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
            color: emphasized ? AppColors.accentDeep(context) : secondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final supervisor in supervisors)
              _SupervisorChip(
                ref: supervisor,
                emphasized: emphasized,
                onTap: () => onTap(supervisor),
              ),
          ],
        ),
      ],
    );
  }
}

class _SupervisorChip extends StatelessWidget {
  const _SupervisorChip({
    required this.ref,
    required this.emphasized,
    required this.onTap,
  });

  final MentorRef ref;
  final bool emphasized;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final background = emphasized
        ? AppColors.accentTint(context)
        : AppColors.cardSoft(context);
    final foreground = emphasized
        ? AppColors.accentDeep(context)
        : AppColors.textPrimary(context);

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            ref.name,
            style: TextStyle(
              fontSize: 13,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
              color: foreground,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }
}
