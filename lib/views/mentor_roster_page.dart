import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_field.dart';
import '../widgets/app_toast.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../models/mentor_roster.dart';
import '../services/mentor_mirror_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/mentor_loading.dart';
import '../widgets/mentor_time_note.dart';
import 'mentor_profile_page.dart';

/// 一个学院的导师名单。
///
/// 数据来自导师信息镜像的 `/data/roster/{yxsh}.json`，按一级学科分组，组内再分
/// 博导与硕导。镜像每周更新一次，本地缓存七天。
class MentorRosterPage extends StatefulWidget {
  const MentorRosterPage({
    super.key,
    required this.collegeCode,
    required this.collegeName,
  });

  /// 学院编号，三位数字。取数与缓存键都用它。
  final String collegeCode;

  /// 学院名称，标题先用它，名单取到后以镜像里的为准。
  final String collegeName;

  @override
  State<MentorRosterPage> createState() => _MentorRosterPageState();
}

class _MentorRosterPageState extends State<MentorRosterPage> {
  late final AppDependencies _dependencies = AppScope.of(context);
  late final _repository = _dependencies.mentorRoster;

  final TextEditingController _search = TextEditingController();

  MentorRoster? _roster;

  /// 镜像生成这片数据的时间。名单 JSON 里没有这个字段，只能从总索引拿：两者是
  /// 同一趟生成出来的，索引的 `generatedAt` 就是全站统一的抓取日期。
  DateTime? _generatedAt;

  /// 第一次取数是否已经有结果（命中缓存、成功、失败都算）。首帧用它决定显示
  /// 骨架屏还是空状态，避免闪一下「还没有取到」。
  bool _booted = false;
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

  /// 先给缓存，再判断要不要联网；七天内不再请求。
  Future<void> _start() async {
    await _loadGeneratedAt();
    final cached = _repository.cachedRoster(widget.collegeCode);
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _roster = cached;
        _booted = true;
      });
      if (_repository.isFresh(cached.cachedAt)) return;
    }
    await _refresh();
  }

  /// 取索引里的生产时间。索引由目录页写入内存或磁盘，这里读的是同一份存档，
  /// 不额外发请求；读不到就只显示更新日期。
  Future<void> _loadGeneratedAt() async {
    final repository = _dependencies.mentorDirectory;
    final directory = repository.cached ?? await repository.restore();
    if (!mounted || directory == null) return;
    setState(() => _generatedAt = directory.generatedAt);
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final diagnostics = _dependencies.diagnostics;
    try {
      final roster = await _repository.refreshRoster(widget.collegeCode);
      if (!mounted) return;
      setState(() {
        _roster = roster;
        _booted = true;
        _loading = false;
      });
    } on MentorMirrorException catch (error) {
      diagnostics.addAction('导师名单  加载失败', detail: error.message, isError: true);
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _booted = true;
        _loading = false;
      });
    } catch (error) {
      diagnostics.addAction('导师名单  加载失败', detail: '$error', isError: true);
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请稍后重试';
        _booted = true;
        _loading = false;
      });
    }
  }

  Future<void> _openInBrowser() async {
    final url = _roster?.sourceUrl ?? '';
    if (url.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _dependencies.links.open(url);
    if (ok) return;
    AppToast.showOn(messenger, '链接打开失败', error: true);
  }

  Future<void> _openMentor(MentorRef mentor) async {
    // 镜像没取到这位导师的档案时没有 key，只能去源站看。
    if (!mentor.hasProfile) {
      final messenger = ScaffoldMessenger.of(context);
      if (mentor.sourceUrl.isEmpty) return;
      final ok = await _dependencies.links.open(mentor.sourceUrl);
      if (!ok) {
        messenger.showSnackBar(const SnackBar(content: Text('链接打开失败')));
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/mentor-info/profile'),
        builder: (_) => MentorProfilePage(
          mentorKey: mentor.key,
          mentorName: mentor.name,
          isDoctoral: mentor.isDoctoral,
          collegeName: (_roster?.name.isNotEmpty ?? false)
              ? _roster!.name
              : widget.collegeName,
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
    final canOpenSource = roster?.sourceUrl.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          (roster?.name.isNotEmpty ?? false)
              ? roster!.name
              : widget.collegeName,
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
                if (value == 'browser') unawaited(_openInBrowser());
              },
              itemBuilder: (context) => const [
                PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开')),
              ],
            ),
        ],
      ),
      body: AppRefreshView(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            24 + bottomSafePadding(context),
          ),
          children: [
            if (_loading && roster != null) ...[
              const MentorLoading(),
              const SizedBox(height: 12),
            ],
            if (roster != null) _buildHeader(roster),
            if (roster != null && roster.supervisorCount >= 20) ...[
              const SizedBox(height: 12),
              _buildSearchField(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              _buildErrorCard(hasCache: roster != null),
            ],
            const SizedBox(height: 12),
            if (roster == null && !_booted)
              const MentorLoading(itemCount: 4)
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
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.heroSurface(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            roster.name.isEmpty ? widget.collegeName : roster.name,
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
            '　${roster.doctoralCount} 位博导'
            '　${roster.masterCount} 位硕导',
            style: TextStyle(
              color: foreground.withValues(alpha: 0.86),
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 4),
          MentorTimeNote(
            generatedAt: _generatedAt ?? roster.fetchedAt,
            fetchedAt: roster.fetchedAt,
            color: foreground.withValues(alpha: 0.68),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return AppTextField(
      controller: _search,
      hintText: '搜索导师或学科',
      prefixIcon: Icons.search_rounded,
      textInputAction: TextInputAction.search,
      onChanged: (value) => setState(() => _query = value.trim()),
      suffixIcon: _query.isEmpty
          ? null
          : IconButton(
              tooltip: '清空',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () {
                _search.clear();
                setState(() => _query = '');
              },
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
            _SupervisorGroup(label: '博导', supervisors: doctoral, onTap: onTap),
          ],
          if (doctoral.isNotEmpty && master.isNotEmpty)
            Divider(
              height: 25,
              thickness: 0.6,
              color: AppColors.divider(context).withValues(alpha: 0.6),
            ),
          if (master.isNotEmpty) ...[
            if (doctoral.isEmpty) const SizedBox(height: 12),
            _SupervisorGroup(label: '硕导', supervisors: master, onTap: onTap),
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
    required this.onTap,
  });

  final String label;
  final List<MentorRef> supervisors;
  final ValueChanged<MentorRef> onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label：${supervisors.length} 位',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: secondary,
          ),
        ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final supervisor in supervisors)
              _SupervisorChip(ref: supervisor, onTap: () => onTap(supervisor)),
          ],
        ),
      ],
    );
  }
}

class _SupervisorChip extends StatelessWidget {
  const _SupervisorChip({required this.ref, required this.onTap});

  final MentorRef ref;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final profileMissing = !ref.hasProfile;
    return Material(
      color: AppColors.cardSoft(context),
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
              fontWeight: FontWeight.w500,
              color: profileMissing
                  ? AppColors.textSecondary(context)
                  : AppColors.textPrimary(context),
            ),
          ),
        ),
      ),
    );
  }
}
