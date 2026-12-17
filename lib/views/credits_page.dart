import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../models/app_credits.dart';
import '../repositories/credits_repository.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/cached_network_image.dart';
import 'feedback_group_page.dart';

/// 感谢名单里各小节的展示顺序。
///
/// 名单仍按分工分开列，不合并：开发者、测试人员、测试数据提供、图标设计、推广
/// 宣传、开发赞助各自独立。这里只调整先后——开发 → 测试 → 测试数据 → 图标 →
/// 推广 → 赞助，把赞助放在最后。
const List<String> creditSectionDisplayOrder = <String>[
  '技术支持',
  '软件测试',
  '测试数据提供',
  '软件图标',
  '宣传推广',
  '开发赞助',
];

/// 按 [creditSectionDisplayOrder] 重排小节。
///
/// 云端之后新增的小节不在表里，保持原有顺序排在已知小节之后，不会丢弃。
List<CreditSection> orderCreditSectionsForDisplay(
  Iterable<CreditSection> sections,
) {
  final source = sections.toList();
  final ordered = <CreditSection>[];
  for (final title in creditSectionDisplayOrder) {
    for (final section in source) {
      if (section.title == title) ordered.add(section);
    }
  }
  for (final section in source) {
    if (!creditSectionDisplayOrder.contains(section.title)) {
      ordered.add(section);
    }
  }
  return ordered;
}

/// 「关于 → 感谢名单」：按分工分组的完整致谢名单。
///
/// 原来名单头像墙平铺在「关于」首页底部，人数一多就把版本信息与免责声明挤得很远；
/// 现在独立成页，首页只保留一行入口。名单来自云端，先用内置（或上次缓存）名单
/// 秒开，远端回来后再刷新，拉不到也照常完整显示。
class CreditsPage extends StatefulWidget {
  const CreditsPage({super.key});

  @override
  State<CreditsPage> createState() => _CreditsPageState();
}

class _CreditsPageState extends State<CreditsPage> {
  AppCreditsCatalog _catalog = AppCreditsCatalog.builtIn;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final repository = AppScope.maybeOf(context)?.credits;
    if (repository == null) return;
    // 上次拉到的名单先顶上，避免「内置名单 → 云端名单」的跳变。
    _catalog = repository.cached ?? _catalog;
    unawaited(_load(repository));
  }

  Future<void> _load(CreditsRepository repository, {bool force = false}) async {
    final catalog = await repository.load(force: force);
    if (!mounted || identical(catalog, _catalog)) return;
    setState(() => _catalog = catalog);
  }

  Future<void> _refresh() async {
    final repository = AppScope.maybeOf(context)?.credits;
    if (repository == null) return;
    await _load(repository, force: true);
  }

  void _openFeedbackGroup() {
    final dependencies = AppScope.maybeOf(context);
    dependencies?.diagnostics.addAction('打开反馈群', detail: '感谢名单');
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const FeedbackGroupPage(),
          settings: const RouteSettings(name: '/feedback-group'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sections = orderCreditSectionsForDisplay(_catalog.sections);
    final total = sections.fold<int>(
      0,
      (sum, section) => sum + section.members.length,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('感谢名单'),
        backgroundColor: Colors.transparent,
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: AppRefreshView(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.xxl + bottomSafePadding(context),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '梨课程由一群同学共同完成，感谢每一位提供技术、测试、数据、设计与推广支持，以及赞助开发的朋友。',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    '共 $total 条致谢 · 排名不分先后',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            for (var index = 0; index < sections.length; index++) ...[
              if (index > 0) const SizedBox(height: AppSpacing.md),
              _CreditSectionCard(section: sections[index]),
            ],
            const SizedBox(height: AppSpacing.xxl),
            Column(
              children: [
                Text(
                  '名单有遗漏或希望更名？',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                TextButton(
                  onPressed: _openFeedbackGroup,
                  child: const Text('欢迎在反馈群告诉我们'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 一组人：分工标题 + 头像墙。头像可缺省，名字最多两行。
class _CreditSectionCard extends StatelessWidget {
  const _CreditSectionCard({required this.section});

  final CreditSection section;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        // 与关于页一致：平面卡片，只用底色与圆角区分，不加投影。
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section.title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 15,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.md,
            children: [
              for (final member in section.members)
                _CreditMemberTile(member: member),
            ],
          ),
        ],
      ),
    );
  }
}

/// 单个成员：圆形头像 + 名字。没给头像时用名字首字占位。
class _CreditMemberTile extends StatelessWidget {
  const _CreditMemberTile({required this.member});

  static const double _avatarSize = 44;
  static const double _width = 68;

  final CreditMember member;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipOval(
            child: SizedBox(
              width: _avatarSize,
              height: _avatarSize,
              child: _buildAvatar(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            member.name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 11,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatar(BuildContext context) {
    final url = member.avatarUrl;
    if (url == null) return _buildPlaceholderAvatar(context);
    return CachedNetworkImage(
      url: url,
      fit: BoxFit.cover,
      // 加载中与失败都退回占位圈：头像是装饰，破图比没有更难看。
      placeholder: _buildPlaceholderAvatar(context),
      errorBuilder: (context, error) => _buildPlaceholderAvatar(context),
    );
  }

  Widget _buildPlaceholderAvatar(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      color: AppColors.accentTint(context),
      child: Text(
        _initialOf(member.name),
        style: TextStyle(
          color: AppColors.accentDeep(context),
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// 名字首字；走 runes 取，避免把 emoji / 代理对切成半个字符。
  static String _initialOf(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return String.fromCharCode(trimmed.runes.first);
  }
}
