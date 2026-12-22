import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/motion_spec.dart';
import '../data/release_notes.dart';
import '../models/release_entry.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/markdown_lite.dart';

/// 「关于 → 更新日志」：按版本折叠的发布说明全文。
///
/// 原来这份说明挤在「关于」弹窗底部，默认折叠、展开后限高 340 的内嵌滚动区——
/// 在一个已经滚动的弹窗里再套一层滚动，长按拖动时到底在滚谁全凭运气，而且正文
/// 夹在致谢名单中间，想看完最新一版得先滚过赞助码和感谢列表。
///
/// 现在它是独立的一页：顶部是版本清单，每条只露出版本号、日期与一句引言，
/// **默认全部折叠**，点哪条展开哪条。这样一屏能扫完所有版本，想看细节再展开，
/// 不必先滚过与更新无关的内容。
class ChangelogPage extends StatefulWidget {
  const ChangelogPage({super.key, this.currentVersion});

  /// 本机版本（形如 `v1.2.2-10126`），命中的那一条会标出「当前版本」。
  ///
  /// 由「关于」页传入而不是在这里自己读：版本号是异步取的，外面已经等过一次，
  /// 再取一次只会让徽标晚一拍出现。
  final String? currentVersion;

  @override
  State<ChangelogPage> createState() => _ChangelogPageState();
}

class _ChangelogPageState extends State<ChangelogPage> {
  /// 发布说明是随包常量，解析一次即可；页面重进不重复解析。
  static final List<ReleaseEntry> _entries = ReleaseEntry.parseAll(
    releaseNotesMarkdown,
  );

  /// 展开的条目下标。空集即"全部折叠"，也就是这页的默认态。
  final Set<int> _expanded = <int>{};

  bool get _allExpanded =>
      _entries.isNotEmpty && _expanded.length == _entries.length;

  void _toggle(int index) {
    setState(() {
      if (!_expanded.remove(index)) _expanded.add(index);
    });
  }

  void _toggleAll() {
    setState(() {
      if (_allExpanded) {
        _expanded.clear();
      } else {
        _expanded.addAll(List<int>.generate(_entries.length, (index) => index));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('更新日志'),
        backgroundColor: Colors.transparent,
        actions: [
          TextButton(
            onPressed: _entries.isEmpty ? null : _toggleAll,
            child: Text(_allExpanded ? '全部收起' : '全部展开'),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: _entries.isEmpty
          ? Center(
              child: Text(
                '这一版没有附带发布说明。',
                style: TextStyle(color: AppColors.textSecondary(context)),
              ),
            )
          : ListView.separated(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.xxl + bottomSafePadding(context),
              ),
              itemCount: _entries.length + 1,
              separatorBuilder: (context, index) =>
                  const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, index) {
                if (index == 0) return _buildIntro(context);
                final entryIndex = index - 1;
                return _ReleaseCard(
                  entry: _entries[entryIndex],
                  expanded: _expanded.contains(entryIndex),
                  isCurrent: _entries[entryIndex].matchesVersion(
                    widget.currentVersion,
                  ),
                  onToggle: () => _toggle(entryIndex),
                );
              },
            ),
    );
  }

  /// 列表顶部的说明：一共几版、怎么展开。
  Widget _buildIntro(BuildContext context) {
    final total = _entries.length;
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xs,
        right: AppSpacing.xs,
        bottom: AppSpacing.xs,
      ),
      child: Text(
        '共 $total 个版本 · 默认折叠，点按展开',
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 12.5,
          height: 1.5,
        ),
      ),
    );
  }
}

/// 单个版本：折叠态是版本号 + 日期 + 引言，展开后是这一版的完整正文。
class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({
    required this.entry,
    required this.expanded,
    required this.isCurrent,
    required this.onToggle,
  });

  final ReleaseEntry entry;
  final bool expanded;
  final bool isCurrent;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final radius = BorderRadius.circular(AppRadius.card);
    final meta = _metaText();

    return Material(
      color: AppColors.card(context),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                entry.version,
                                style: TextStyle(
                                  color: primary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  height: 1.3,
                                ),
                              ),
                            ),
                            if (isCurrent) ...[
                              const SizedBox(width: AppSpacing.sm),
                              const _CurrentBadge(),
                            ],
                          ],
                        ),
                        if (meta.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            meta,
                            style: TextStyle(
                              color: secondary,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _ExpandIndicator(expanded: expanded),
                ],
              ),
              if (entry.summary != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  entry.summary!,
                  maxLines: expanded ? null : 2,
                  overflow: expanded ? null : TextOverflow.ellipsis,
                  style: TextStyle(
                    color: secondary,
                    fontSize: 13,
                    height: 1.55,
                  ),
                ),
              ],
              // AnimatedSize 让展开/收起是"长出来"而不是瞬移；系统开了
              // 「减少动态效果」时时长归零，直接切换。
              AnimatedSize(
                duration: MotionSpec.durationOf(context, MotionSpec.state),
                curve: MotionSpec.standard,
                alignment: Alignment.topCenter,
                child: expanded
                    ? _buildBody(context)
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (entry.body.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Text(
          '这一版没有更多说明。',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 13,
            height: 1.5,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.md),
        Divider(height: 1, color: AppColors.divider(context)),
        const SizedBox(height: AppSpacing.md),
        SelectionArea(child: MarkdownLite(entry.body, baseSize: 13)),
      ],
    );
  }

  /// 日期与改动量。两者都缺（早期版本只写了一句话）时返回空串，整行不占高度。
  String _metaText() {
    final parts = <String>[
      if (entry.date != null) entry.date!,
      if (entry.bulletCount > 0) '${entry.bulletCount} 项更新',
    ];
    return parts.join(' · ');
  }
}

/// 「当前版本」徽标：标出列表里哪一条就是本机装着的这一版。
class _CurrentBadge extends StatelessWidget {
  const _CurrentBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        '当前版本',
        style: TextStyle(
          color: AppColors.accentDeep(context),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
    );
  }
}

/// 右侧的下箭头：展开时转身朝上，与「展开 / 收起」一致。
class _ExpandIndicator extends StatelessWidget {
  const _ExpandIndicator({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    // 图标本身 24，外面补一圈内边距，让点按区域与旁边的按钮一样好点。
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: AnimatedRotation(
        turns: expanded ? 0.5 : 0,
        duration: MotionSpec.durationOf(context, MotionSpec.state),
        curve: MotionSpec.standard,
        child: Icon(
          Icons.expand_more_rounded,
          color: AppColors.textSecondary(context),
        ),
      ),
    );
  }
}
