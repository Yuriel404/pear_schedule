import 'package:flutter/material.dart';
import '../app/app_scope.dart';

import '../app/app_colors.dart';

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
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          _LinkCard(
            title: '南京理工大学/官网',
            subtitle: 'https://www.njust.edu.cn/',
            url: 'https://www.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/统一身份认证平台',
            subtitle: 'https://ehall2.njust.edu.cn/',
            url: 'https://ehall2.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/研究生院',
            subtitle: 'https://gs.njust.edu.cn/',
            url: 'https://gs.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/教务处',
            subtitle: 'https://jwc.njust.edu.cn/',
            url: 'https://jwc.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/图书馆',
            subtitle: 'https://lib.njust.edu.cn/',
            url: 'https://lib.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/WebVPN',
            subtitle: 'https://webvpn.njust.edu.cn/',
            url: 'https://webvpn.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/学校邮箱',
            subtitle: 'https://mail.njust.edu.cn/',
            url: 'https://mail.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/缴费平台',
            subtitle: 'https://cwcmh.njust.edu.cn/payment/pay/payment.jsp',
            url: 'https://cwcmh.njust.edu.cn/payment/pay/payment.jsp',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/智慧团委',
            subtitle: 'https://zhtw.njust.edu.cn/',
            url: 'https://zhtw.njust.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '南京理工大学/X·Space',
            subtitle: 'https://xspace.njust.edu.cn/main.htm',
            url: 'https://xspace.njust.edu.cn/main.htm',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: 'NJUST开放知识库',
            subtitle: 'https://njust.wiki/',
            url: 'https://njust.wiki/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '四六级报名',
            subtitle: 'http://cet-bm.neea.edu.cn/',
            url: 'http://cet-bm.neea.edu.cn/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '四六级准考证',
            subtitle: 'http://cet-bm.neea.edu.cn/Home/QueryTestTicke',
            url: 'http://cet-bm.neea.edu.cn/Home/QueryTestTicke',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '四六级成绩',
            subtitle: 'http://cet.neea.edu.cn/cet/',
            url: 'http://cet.neea.edu.cn/cet/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '计算机等级考试报名&准考证',
            subtitle: 'http://www.sdzk.cn/floadup/ncrebm/ncrebm.htm',
            url: 'http://www.sdzk.cn/floadup/ncrebm/ncrebm.htm',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '计算机等级考试成绩',
            subtitle: 'https://cjcx.neea.edu.cn/html1/folder/22014/5476-1.htm',
            url: 'https://cjcx.neea.edu.cn/html1/folder/22014/5476-1.htm',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: 'CCF计算机专业资格认证',
            subtitle: 'https://cspro.org/',
            url: 'https://cspro.org/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '超星学习通',
            subtitle: 'http://i.mooc.chaoxing.com/space/index',
            url: 'http://i.mooc.chaoxing.com/space/index',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '中国大学MOOC',
            subtitle: 'https://www.icourse163.org/',
            url: 'https://www.icourse163.org/',
          ),
          const SizedBox(height: 16),
          _LinkCard(
            title: '普通话成绩',
            subtitle: 'http://www.cltt.org/studentscore',
            url: 'http://www.cltt.org/studentscore',
          ),
        ],
      ),
    );
  }
}

class _LinkCard extends StatelessWidget {
  const _LinkCard({
    required this.title,
    required this.subtitle,
    required this.url,
  });

  final String title;
  final String subtitle;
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
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.public_rounded,
                  color: AppColors.primaryDeep,
                ),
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
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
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
