import 'package:flutter/material.dart';
import '../app/app_scope.dart';

import '../app/app_colors.dart';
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
/// 顶层分组本身也是默认收起的卡片，展开后才看到组内链接；「考试与证书」
/// 里的 CET 三项再单独收一层子组——报名站停用「快速打印准考证」后，准考证
/// 入口改成流程导览，平铺会占据整屏，收进子组更克制。
class CommonLinksPage extends StatefulWidget {
  const CommonLinksPage({super.key, this.repository});

  /// 供测试注入；正式运行时从 [AppScope] 取全局仓储。
  final CommonLinksRepository? repository;

  @override
  State<CommonLinksPage> createState() => _CommonLinksPageState();
}

class _CommonLinksPageState extends State<CommonLinksPage> {
  final _expandedGroups = <String>{};
  final _expandedSubgroups = <String>{};

  /// 先渲染内置表，云端到达后再替换——首帧不空白，也不显示 loading 闪烁。
  CommonLinksCatalog _catalog = CommonLinksCatalog.builtIn;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository =
        widget.repository ?? AppScope.maybeOf(context)?.commonLinks;
    if (repository == null) return;
    final catalog = await repository.load();
    if (!mounted) return;
    setState(() => _catalog = catalog);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('常用链接'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          24 + bottomSafePadding(context),
        ),
        children: [
          for (final group in _catalog.groups) ..._buildGroup(group),
        ],
      ),
    );
  }

  List<Widget> _buildGroup(CommonLinkGroup group) {
    final expanded = _expandedGroups.contains(group.title);
    final children = <Widget>[
      _CollapsibleGroupCard(
        title: group.title,
        icon: _iconForName(group.icon),
        count: group.links.length + (group.subgroup?.links.length ?? 0),
        expanded: expanded,
        onTap: () => setState(() {
          if (expanded) {
            _expandedGroups.remove(group.title);
          } else {
            _expandedGroups.add(group.title);
          }
        }),
      ),
    ];
    if (!expanded) return children;

    final sub = group.subgroup;
    if (sub != null) {
      final subExpanded = _expandedSubgroups.contains(sub.title);
      children.add(
        _CollapsibleSubgroupHeader(
          title: sub.title,
          count: sub.links.length,
          expanded: subExpanded,
          onTap: () => setState(() {
            if (subExpanded) {
              _expandedSubgroups.remove(sub.title);
            } else {
              _expandedSubgroups.add(sub.title);
            }
          }),
        ),
      );
      if (subExpanded) {
        for (final link in sub.links) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _LinkCard(
                title: link.title,
                url: link.url,
                guide: link.guide,
              ),
            ),
          );
        }
      }
    }
    for (final link in group.links) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _LinkCard(title: link.title, url: link.url, guide: link.guide),
        ),
      );
    }
    children.add(const SizedBox(height: 12));
    return children;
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

/// 可折叠子组标题：默认收起，点开才展示组内链接。
class _CollapsibleSubgroupHeader extends StatelessWidget {
  const _CollapsibleSubgroupHeader({
    required this.title,
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  final String title;
  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  Icons.school_outlined,
                  size: 18,
                  color: AppColors.accentDeep(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
                Text('$count 项', style: TextStyle(fontSize: 12, color: secondary)),
                const SizedBox(width: 8),
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 20,
                  color: secondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 顶层分组卡片：默认收起，点整张卡展开/收起。
///
/// 用带阴影的实体卡片而不是纯文字标题，是为了让「这一层可以展开」在视觉上
/// 一眼可辨—— subgroups 用浅色卡片，两层层级不会混淆。
class _CollapsibleGroupCard extends StatelessWidget {
  const _CollapsibleGroupCard({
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
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(22),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.divider(context)),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.accentTint(context),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, size: 22, color: AppColors.accentDeep(context)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$count 项链接',
                        style: TextStyle(fontSize: 12, color: secondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 24,
                  color: secondary,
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
      width: 48,
      height: 48,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(16),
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => _openLink(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow(context),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              _LinkFavicon(pageUrl: url),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      url,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '打开',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentDeep(context),
                ),
              ),
            ],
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('链接打开失败')));
  }
}
