import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_field.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../models/mentor_directory.dart';
import '../repositories/mentor_directory_repository.dart';
import '../services/mentor_mirror_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/mentor_loading.dart';
import '../widgets/mentor_time_note.dart';
import 'mentor_profile_page.dart';
import 'mentor_roster_page.dart';

/// 导师信息：学院目录加全站搜索。
///
/// 数据来自导师信息镜像的 `/data/index.json`，一份索引同时给出学院清单与全站
/// 导师的扁平索引（两千多条，gzip 后 155 KB）。索引整份存在本地，所以搜索是本地
/// 过滤，不联网也不按学院逐个请求。
///
/// 代码里不维护任何学院或学科清单：学院合并、更名、新增都会随镜像每周更新。
class MentorInfoPage extends StatefulWidget {
  const MentorInfoPage({super.key});

  @override
  State<MentorInfoPage> createState() => _MentorInfoPageState();
}

class _MentorInfoPageState extends State<MentorInfoPage> {
  late final MentorDirectoryRepository _repository = AppScope.of(
    context,
  ).mentorDirectory;

  final TextEditingController _search = TextEditingController();

  MentorDirectory? _directory;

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

  /// 先给缓存，再判断要不要联网：六小时内不再下一次索引。
  Future<void> _start() async {
    final cached = await _repository.restore();
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _directory = cached;
        _booted = true;
      });
      if (_repository.isFresh(cached)) return;
    }
    await _fetch();
  }

  Future<void> _fetch() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final diagnostics = AppScope.maybeOf(context)?.diagnostics;
    try {
      final directory = await _repository.refresh();
      if (!mounted) return;
      setState(() {
        _directory = directory;
        _booted = true;
        _loading = false;
      });
    } on MentorMirrorException catch (error) {
      diagnostics?.addAction(
        '导师信息  更新失败',
        detail: error.message,
        isError: true,
      );
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _booted = true;
        _loading = false;
      });
    } catch (error) {
      diagnostics?.addAction('导师信息  更新失败', detail: '$error', isError: true);
      if (!mounted) return;
      setState(() {
        _error = '更新失败，请稍后重试';
        _booted = true;
        _loading = false;
      });
    }
  }

  void _openCollege(MentorCollege college) {
    AppScope.of(
      context,
    ).diagnostics.addAction('打开学院导师目录', detail: college.name);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/mentor-info/roster'),
        builder: (_) => MentorRosterPage(
          collegeCode: college.yxsh,
          collegeName: college.name,
        ),
      ),
    );
  }

  void _openPerson(MentorPerson person) {
    final college = _directory?.collegeNameOf(person.yxsh) ?? '';
    AppScope.maybeOf(context)?.diagnostics.addAction(
      '打开导师档案',
      detail: '$college ${person.name}'.trim(),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/mentor-info/profile'),
        builder: (_) => MentorProfilePage(
          mentorKey: person.key,
          mentorName: person.name,
          isDoctoral: person.doctoral,
          collegeName: college,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final directory = _directory;
    final colleges = directory?.colleges ?? const <MentorCollege>[];
    final people = _query.isEmpty
        ? const <MentorPerson>[]
        : directory?.search(_query) ?? const <MentorPerson>[];

    final visibleColleges = <(int, MentorCollege)>[];
    for (var i = 0; i < colleges.length; i++) {
      final college = colleges[i];
      if (_query.isEmpty || college.name.contains(_query)) {
        visibleColleges.add((i, college));
      }
    }
    final searching = _query.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('导师信息'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : () => unawaited(_fetch()),
              icon: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: AppRefreshView(
        onRefresh: _fetch,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            24 + bottomSafePadding(context),
          ),
          children: [
            if (_loading && directory != null) ...[
              const MentorLoading(),
              const SizedBox(height: 12),
            ],
            if (directory != null) _buildHeader(directory),
            if (directory != null) ...[
              const SizedBox(height: 12),
              _buildSearchField(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              _buildErrorCard(hasCache: directory != null),
            ],
            const SizedBox(height: 12),
            if (directory == null && !_booted)
              const MentorLoading(itemCount: 6)
            else if (searching)
              if (people.isEmpty && visibleColleges.isEmpty)
                _buildEmptyHint('没有匹配的导师')
              else ...[
                // 学院名称命中时先给学院入口，再给导师，方便直接进名单。
                for (final (index, college) in visibleColleges)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CollegeTile(
                      index: index + 1,
                      college: college,
                      onTap: () => _openCollege(college),
                    ),
                  ),
                if (people.isNotEmpty)
                  for (final person in people)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PersonTile(
                        person: person,
                        collegeName:
                            directory?.collegeNameOf(person.yxsh) ?? '',
                        onTap: () => _openPerson(person),
                      ),
                    ),
              ]
            else if (colleges.isEmpty)
              _buildEmptyHint('还没有取到学院目录', canRetry: true)
            else
              for (final (index, college) in visibleColleges)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _CollegeTile(
                    index: index + 1,
                    college: college,
                    onTap: () => _openCollege(college),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(MentorDirectory directory) {
    final foreground = AppColors.heroOnSurface(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
      decoration: BoxDecoration(
        color: AppColors.heroSurface(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '研究生导师目录',
                  style: TextStyle(
                    color: foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${directory.colleges.length} 个学院'
                  '　${directory.people.length} 位导师',
                  style: TextStyle(
                    color: foreground.withValues(alpha: 0.82),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                // 索引文件只有一个时间字段：生成的时刻就是内容变化的时刻，所以
                // 这两个日期在目录页必然相同；名单与档案页才会拉开差距。
                MentorTimeNote(
                  generatedAt: directory.generatedAt,
                  fetchedAt: directory.generatedAt,
                  color: foreground.withValues(alpha: 0.68),
                ),
              ],
            ),
          ),
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : () => unawaited(_fetch()),
              icon: _loading
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      ),
                    )
                  : Icon(Icons.autorenew_rounded, color: foreground),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return AppTextField(
      controller: _search,
      hintText: '搜索导师、学院或学科',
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
            onPressed: _loading ? null : () => unawaited(_fetch()),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyHint(String message, {bool canRetry = false}) {
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(Icons.school_outlined, size: 40, color: secondary),
          const SizedBox(height: 12),
          Text(message, style: TextStyle(fontSize: 13, color: secondary)),
          if (canRetry) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _loading ? null : () => unawaited(_fetch()),
              child: const Text('重新获取'),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单个学院：序号沿用官方表格，右侧标出导师人数。
class _CollegeTile extends StatelessWidget {
  const _CollegeTile({
    required this.index,
    required this.college,
    required this.onTap,
  });

  final int index;
  final MentorCollege college;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$index',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  college.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (college.supervisorCount > 0)
                Text(
                  '${college.supervisorCount} 位',
                  style: TextStyle(fontSize: 11, color: secondary),
                ),
              Icon(Icons.chevron_right_rounded, size: 20, color: secondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// 搜索结果里的一位导师：姓名、博导标记、学院与学科。
class _PersonTile extends StatelessWidget {
  const _PersonTile({
    required this.person,
    required this.collegeName,
    required this.onTap,
  });

  final MentorPerson person;
  final String collegeName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final where = [
      collegeName,
      person.discipline,
    ].where((text) => text.isNotEmpty).join('  ');
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    if (where.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        where,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: secondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: secondary),
            ],
          ),
        ),
      ),
    );
  }
}
