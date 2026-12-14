import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/mentor_directory.dart';
import '../repositories/mentor_directory_repository.dart';
import '../services/mentor_directory_service.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/list_skeleton.dart';
import '../widgets/mentor_web_bridge.dart';
import 'mentor_roster_page.dart';

/// 导师信息：研究生院「导师介绍」页面的学院目录。
///
/// 数据在运行时从 `https://gs.njust.edu.cn/dsjs/list.htm` 解析，七天缓存，
/// 代码里不维护任何学院清单。表格结构变化、学校合并学院都能自动跟着变。
///
/// 点开学院进入 [MentorRosterPage]，名单与档案都在应用内原生展示：目标站点
/// 在瑞数动态防护后面，由隐藏网页视图通过挑战后取 DOM，再由本地解析成结构化
/// 数据（详见 `widgets/mentor_web_bridge.dart`）。桌面端与网页端没有网页视图，
/// 这时才退回到系统浏览器。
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

  /// 先给缓存，再判断要不要联网：缓存还在七天内就直接显示，不多打一次请求。
  Future<void> _start() async {
    final cached = await _repository.restore();
    if (!mounted) return;
    if (cached != null) {
      setState(() => _directory = cached);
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
        _loading = false;
      });
    } on MentorDirectoryException catch (error) {
      diagnostics?.addAction(
        '导师信息  更新失败',
        detail: error.message,
        isError: true,
      );
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      diagnostics?.addAction('导师信息  更新失败', detail: '$error', isError: true);
      if (!mounted) return;
      setState(() {
        _error = '更新失败，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _openCollege(MentorCollege college) async {
    final dependencies = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    dependencies.diagnostics.addAction('打开学院导师目录', detail: college.name);

    // 能渲染网页视图时在应用内看名单；否则只能交给系统浏览器。
    if (MentorWebBridge.isSupported) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/mentor-info/roster'),
          builder: (_) =>
              MentorRosterPage(collegeName: college.name, url: college.url),
        ),
      );
      return;
    }

    final ok = await dependencies.links.open(college.url);
    if (ok) return;
    dependencies.diagnostics.addAction(
      '打开学院导师目录  失败',
      detail: college.url,
      isError: true,
    );
    AppToast.showOn(messenger, '链接打开失败', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final directory = _directory;
    final colleges = directory?.colleges ?? const <MentorCollege>[];

    // 搜索时保留表格里的原始序号：过滤之后编号不跳，用户对得上官方页面。
    final visible = <(int, MentorCollege)>[];
    for (var i = 0; i < colleges.length; i++) {
      final college = colleges[i];
      if (_query.isEmpty || college.name.contains(_query)) {
        visible.add((i, college));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('导师信息'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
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
      body: RefreshIndicator(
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
            if (directory != null) _buildHeader(directory),
            if (directory != null && colleges.length > 6) ...[
              const SizedBox(height: 12),
              _buildSearchField(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              _buildErrorCard(hasCache: directory != null),
            ],
            const SizedBox(height: 12),
            if (directory == null && _loading)
              const ListSkeleton(itemCount: 6)
            else if (visible.isEmpty)
              _buildEmptyHint(colleges.isEmpty)
            else
              for (final (index, college) in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _CollegeTile(
                    index: index + 1,
                    college: college,
                    onTap: () => unawaited(_openCollege(college)),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(MentorDirectory directory) {
    final foreground = AppColors.heroOnSurface(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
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
                      '${directory.colleges.length} 个学院，更新于 '
                      '${_formatDate(directory.fetchedAt)}',
                      style: TextStyle(
                        color: foreground.withValues(alpha: 0.82),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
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
        hintText: '搜索学院',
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

  Widget _buildEmptyHint(bool noCache) {
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(Icons.school_outlined, size: 40, color: secondary),
          const SizedBox(height: 12),
          Text(
            noCache ? '还没有取到学院目录' : '没有匹配的学院',
            style: TextStyle(fontSize: 13, color: secondary),
          ),
          if (noCache) ...[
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

  static String _formatDate(DateTime time) {
    final local = time.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.month}月${local.day}日 $hour:$minute';
  }
}

/// 单个学院：序号沿用官方表格，右侧标出「官方查询」，避免用户以为点进去
/// 就能在本页展开名单。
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
              if (MentorWebBridge.isSupported)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textSecondary(context),
                )
              else ...[
                Text(
                  '官方查询',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 3),
                Icon(Icons.open_in_new_rounded, size: 14, color: accent),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
