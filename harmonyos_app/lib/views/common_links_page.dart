import 'package:flutter/material.dart';
import '../app/app_scope.dart';

import '../app/app_colors.dart';
import '../services/favicon_url.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';

/// 常用链接页：按服务类型分组展示。
///
/// 分组口径：
/// - 校园服务：校内自有服务（`*.njust.edu.cn`，含统一身份认证、校园网认证等）；
/// - 考试与证书：四六级、计算机等级、普通话、CCF 等考试报名/成绩查询；
/// - 学习与资源：在线课程平台与校园知识库/经验站点。
/// 注：`neea.edu.cn`（四六级、计算机等级成绩）虽是 edu.cn 域名，
/// 但属全国性考试服务而非校内服务，因此归入「考试与证书」。
class CommonLinksPage extends StatelessWidget {
  const CommonLinksPage({super.key});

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
          for (final group in _linkGroups) ...[
            _GroupHeader(title: group.title),
            for (final link in group.links)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _LinkCard(title: link.title, url: link.url),
              ),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }
}

class _LinkGroup {
  const _LinkGroup({required this.title, required this.links});

  final String title;
  final List<_LinkItem> links;
}

class _LinkItem {
  const _LinkItem(this.title, this.url);

  final String title;
  final String url;
}

const _linkGroups = <_LinkGroup>[
  _LinkGroup(
    title: '校园服务',
    links: [
      _LinkItem('南京理工大学/官网', 'https://www.njust.edu.cn/'),
      _LinkItem('南京理工大学/统一身份认证平台', 'https://ehall2.njust.edu.cn/'),
      _LinkItem('南京理工大学/研究生院', 'https://gs.njust.edu.cn/'),
      _LinkItem('南京理工大学/教务处', 'https://jwc.njust.edu.cn/'),
      _LinkItem('南京理工大学/图书馆', 'https://lib.njust.edu.cn/'),
      _LinkItem('南京理工大学/WebVPN', 'https://webvpn.njust.edu.cn/'),
      _LinkItem('校园网认证服务', 'https://m.njust.edu.cn'),
      _LinkItem('南京理工大学/学校邮箱', 'https://mail.njust.edu.cn/'),
      _LinkItem(
        '南京理工大学/缴费平台',
        'https://cwcmh.njust.edu.cn/payment/pay/payment.jsp',
      ),
      _LinkItem('南京理工大学/智慧团委', 'https://zhtw.njust.edu.cn/'),
      _LinkItem('南京理工大学/X·Space', 'https://xspace.njust.edu.cn/main.htm'),
    ],
  ),
  _LinkGroup(
    title: '考试与证书',
    links: [
      _LinkItem('四六级报名', 'http://cet-bm.neea.edu.cn/'),
      _LinkItem(
        '四六级准考证',
        'http://cet-bm.neea.edu.cn/Home/QueryTestTicke',
      ),
      _LinkItem('四六级成绩', 'http://cet.neea.edu.cn/cet/'),
      _LinkItem(
        '计算机等级考试报名&准考证',
        'http://www.sdzk.cn/floadup/ncrebm/ncrebm.htm',
      ),
      _LinkItem(
        '计算机等级考试成绩',
        'https://cjcx.neea.edu.cn/html1/folder/22014/5476-1.htm',
      ),
      _LinkItem('普通话成绩', 'http://www.cltt.org/studentscore'),
      _LinkItem('CCF计算机专业资格认证', 'https://cspro.org/'),
    ],
  ),
  _LinkGroup(
    title: '学习与资源',
    links: [
      _LinkItem('超星学习通', 'http://i.mooc.chaoxing.com/space/index'),
      _LinkItem('中国大学MOOC', 'https://www.icourse163.org/'),
      _LinkItem('NJUST开放知识库', 'https://njust.wiki/'),
      _LinkItem('南京理工大学生存手册', 'https://manual.njust.wiki'),
      _LinkItem('梨课程官网', 'https://m.njust.store'),
    ],
  ),
];

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: AppColors.textSecondary(context),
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
        color: AppColors.primaryTint,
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
    return const Icon(Icons.public_rounded, color: AppColors.primaryDeep);
  }
}

class _LinkCard extends StatelessWidget {
  const _LinkCard({required this.title, required this.url});

  final String title;
  final String url;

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
                  color: AppColors.primaryDeep,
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
    diagnostics.addAction('打开链接', detail: '$title · $url');
    final ok = await dependencies.links.open(url);
    if (!context.mounted || ok) {
      return;
    }
    diagnostics.addAction('打开链接 · 失败', detail: url, isError: true);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('链接打开失败')));
  }
}
