import '../widgets/app_text.dart';
import '../app/app_typography.dart';
import '../widgets/app_preference.dart';
import '../widgets/app_messages.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;
import '../app/app_scope.dart';

import '../services/favicon_url.dart';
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
    final pageChildren = <Widget>[
      for (final group in _linkGroups) ...[
        MiuixSmallTitle(group.title),
        MiuixCard(
          child: Column(
            children: [
              for (var index = 0; index < group.links.length; index++) ...[
                if (index > 0)
                  const Padding(
                    padding: EdgeInsetsDirectional.only(start: 48, end: 16),
                    child: MiuixHorizontalDivider(),
                  ),
                AppPreference(
                  content: [
                    AppText(
                      group.links[index].title,
                      style: AppTypography.body,
                    ),
                    const SizedBox(height: 2),
                    AppText(
                      Uri.parse(group.links[index].url).host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.subheadline.copyWith(
                        color: MiuixTheme.of(
                          context,
                        ).colors.onSurfaceVariantSummary,
                      ),
                    ),
                  ],
                  startAction: SizedBox(
                    width: 20,
                    height: 20,
                    child: CachedNetworkImage(
                      url: faviconUrlFor(group.links[index].url),
                      fit: BoxFit.contain,
                      placeholder: const Icon(Icons.public_rounded),
                      errorBuilder: (context, error) =>
                          const Icon(Icons.public_rounded),
                    ),
                  ),
                  endActions: [
                    Icon(
                      Icons.open_in_new_rounded,
                      size: 16,
                      color: MiuixTheme.of(
                        context,
                      ).colors.onSurfaceVariantActions,
                    ),
                  ],
                  onClick: () => _openLink(context, group.links[index]),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    ];

    return AppPage(
      title: '常用链接',
      scrollable: true,
      content: (contentPadding) => ListView(
        padding: contentPadding + EdgeInsets.fromLTRB(0, 12, 0, 24),
        children: pageChildren,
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
      _LinkItem('四六级准考证', 'http://cet-bm.neea.edu.cn/Home/QueryTestTicke'),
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

Future<void> _openLink(BuildContext context, _LinkItem link) async {
  final dependencies = AppScope.of(context);
  final diagnostics = dependencies.diagnostics;
  diagnostics.addAction('打开链接', detail: '${link.title} · ${link.url}');
  final ok = await dependencies.links.open(link.url);
  if (!context.mounted || ok) return;
  diagnostics.addAction('打开链接 · 失败', detail: link.url, isError: true);
  AppMessages.of(context).show('链接打开失败');
}
