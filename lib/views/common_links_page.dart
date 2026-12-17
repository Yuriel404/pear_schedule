import 'package:flutter/material.dart';

import '../widgets/app_refresh_view.dart';
import '../widgets/app_toast.dart';
import '../app/app_scope.dart';

import '../app/app_colors.dart';
import '../app/motion_spec.dart';
import '../models/common_links.dart';
import '../repositories/common_links_repository.dart';
import '../services/favicon_url.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/cet_ticket_guide_dialog.dart';

/// 常用链接页：按服务类型分组展示，数据来自云端 JSON，内置表兜底。
///
/// 分组口径由 CDN 上的 `common_links.json` 决定；内置表保留同一套默认分组，
/// 云端故障或字段缺失时用它渲染，效果等同于没有云端功能。
///
/// 顶层分组本身也是默认收起的卡片，展开后才看到组内链接。分组只有一层：
/// 「考试与证书」里的 CET 三项曾经再收一层子组，层级太重已经摊平，
/// 与其它链接同级排列。
class CommonLinksPage extends StatefulWidget {
  const CommonLinksPage({super.key, this.repository});

  /// 供测试注入；正式运行时从 [AppScope] 取全局仓储。
  final CommonLinksRepository? repository;

  @override
  State<CommonLinksPage> createState() => _CommonLinksPageState();
}

class _CommonLinksPageState extends State<CommonLinksPage> {
  final _expandedGroups = <String>{};

  /// 先渲染内置表，云端到达后再替换——首帧不空白，也不显示 loading 闪烁。
  CommonLinksCatalog _catalog = CommonLinksCatalog.builtIn;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final repository =
        widget.repository ?? AppScope.maybeOf(context)?.commonLinks;
    if (repository == null) return;
    final catalog = await repository.load(force: force);
    if (!mounted) return;
    setState(() => _catalog = catalog);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('常用链接'),
        backgroundColor: Colors.transparent,
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: () => _load(force: true),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: AppRefreshView(
        onRefresh: () => _load(force: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            24 + bottomSafePadding(context),
          ),
          children: [for (final group in _catalog.groups) _buildGroup(group)],
        ),
      ),
    );
  }

  Widget _buildGroup(CommonLinkGroup group) {
    final expanded = _expandedGroups.contains(group.title);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupHeader(
          title: group.title,
          icon: _iconForName(group.icon),
          count: group.links.length,
          expanded: expanded,
          onTap: () => setState(() {
            if (expanded) {
              _expandedGroups.remove(group.title);
            } else {
              _expandedGroups.add(group.title);
            }
          }),
        ),
        // 内容始终留在树上，靠 heightFactor 收放，收起动画才看得见卡片被压回去；
        // 动画结束后才真正卸载，长度可观的列表不为此常驻几十个卡片。
        _RevealBody(
          expanded: expanded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final link in group.links)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _LinkCard(
                    title: link.title,
                    url: link.url,
                    guide: link.guide,
                  ),
                ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ],
    );
  }
}

/// 把云端图标名映射成 Material 图标；未知名字回退到通用链接图标。
IconData _iconForName(String name) => switch (name) {
  'account_balance' => Icons.account_balance_rounded,
  'fact_check' => Icons.fact_check_rounded,
  'menu_book' => Icons.menu_book_rounded,
  'school' => Icons.school_outlined,
  'link' => Icons.link_rounded,
  _ => Icons.link_rounded,
};

/// 分组的展开 / 收起动画。
///
/// 高度因子从 0 长到 1（收起时反过来），配合淡入淡出；用 [Align.heightFactor]
/// 而不是 [AnimatedSize]，是为了收起动画期间内容还在树上——直接换掉子树的话
/// 卡片会先瞬间消失、只剩一片空白在缩，看着像卡了一下。
///
/// 动画结束才卸载内容：展开由外层 `didUpdateWidget` 重新挂回，收起由
/// [TweenAnimationBuilder.onEnd] 收尾。
class _RevealBody extends StatefulWidget {
  const _RevealBody({required this.expanded, required this.child});

  final bool expanded;
  final Widget child;

  @override
  State<_RevealBody> createState() => _RevealBodyState();
}

class _RevealBodyState extends State<_RevealBody> {
  late bool _keepChild = widget.expanded;

  @override
  void didUpdateWidget(covariant _RevealBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 不用 setState：didUpdateWidget 之后本来就会重建一次。
    if (widget.expanded) _keepChild = true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_keepChild) return const SizedBox(width: double.infinity);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: widget.expanded ? 1 : 0),
      duration: MotionSpec.durationOf(context, MotionSpec.state),
      curve: MotionSpec.emphasizedDecelerate,
      onEnd: () {
        if (!widget.expanded && mounted) {
          setState(() => _keepChild = false);
        }
      },
      builder: (context, t, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: t,
          child: Opacity(opacity: t, child: child),
        ),
      ),
      child: widget.child,
    );
  }
}

/// 顶层分组标题：可折叠的分组小节头。
///
/// 以前它是一张和链接卡同款的白卡——同底色、同 18 内边距、同 16/w700 标题，
/// 展开后两层卡片长得一模一样，用户分不清哪行是分类、哪行能点。现在按 iOS
/// 分组列表的惯例把标题降成卡片外的文字（小一号、次要色、无底色），
/// 白卡从此只代表「链接」这一种内容，层级靠字号与缩进表达。
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.icon,
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 18, color: AppColors.accentDeep(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                      color: secondary,
                    ),
                  ),
                ),
                Text(
                  '$count 项',
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
                const SizedBox(width: 2),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: MotionSpec.durationOf(context, MotionSpec.state),
                  curve: MotionSpec.balanced,
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: secondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 站点图标：直接取该站点自己的 favicon。
///
/// 图标经 [CachedNetworkImage] 加载，因此原生端会落盘缓存（站点图标很小，
/// 缓存后不再重复请求），Web 端交给浏览器 HTTP 缓存。
///
/// 取不到图标时回退到通用链接图标，与原实现的外观一致。以下情况会回退：
/// 站点没有 `/favicon.ico`、网络不可达、以及 Web 端 favicon 响应不带 CORS 头
/// （浏览器拒绝跨域读取字节，因此网页版的图标往往会退化成通用图标）。
class _LinkFavicon extends StatelessWidget {
  const _LinkFavicon({required this.pageUrl});

  final String pageUrl;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: CachedNetworkImage(
        url: faviconUrlFor(pageUrl),
        fit: BoxFit.contain,
        placeholder: const _FaviconFallback(),
        errorBuilder: (context, error) => const _FaviconFallback(),
      ),
    );
  }
}

class _FaviconFallback extends StatelessWidget {
  const _FaviconFallback();

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.public_rounded, color: AppColors.accentDeep(context));
  }
}

class _LinkCard extends StatelessWidget {
  const _LinkCard({
    required this.title,
    required this.url,
    this.guide = CommonLinkGuide.none,
  });

  final String title;
  final String url;
  final CommonLinkGuide guide;

  @override
  Widget build(BuildContext context) {
    // 阴影挂在外层 DecoratedBox 上，颜色交给 Material：以前底色画在里层
    // Container 上，而 Material 是透明的，InkWell 的涟漪刚画出来就被自己的
    // 背景盖住，点下去只有跳转没有按压反馈。
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openLink(context),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                _LinkFavicon(pageUrl: url),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '打开',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentDeep(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLink(BuildContext context) async {
    final dependencies = AppScope.of(context);
    final diagnostics = dependencies.diagnostics;
    if (guide == CommonLinkGuide.cetTicket) {
      // 官方「快速查询准考证」已停用，先给用户看完整打印路径，再决定是否开网站。
      final openSite = await showCetTicketGuideDialog(context);
      if (!context.mounted || !openSite) return;
    }
    diagnostics.addAction('打开链接', detail: '$title  $url');
    final ok = await dependencies.links.open(url);
    if (!context.mounted || ok) {
      return;
    }
    diagnostics.addAction('打开链接  失败', detail: url, isError: true);
    AppToast.show(context, '链接打开失败', error: true);
  }
}
