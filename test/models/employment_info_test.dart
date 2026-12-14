import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/employment_info.dart';

void main() {
  test('七个栏目的标识与栏目接口参数保持稳定', () {
    expect(EmploymentColumn.values.map((column) => column.id), [
      'jobs',
      'fairs',
      'lectures',
      'notices',
      'news',
      'public-notices',
      'grassroots',
    ]);
    expect(EmploymentColumn.jobs.label, '招聘岗位');
    expect(EmploymentColumn.fairs.label, '招聘会');
    expect(EmploymentColumn.lectures.label, '宣讲会');
    expect(EmploymentColumn.notices.lmid, '6855');
    expect(EmploymentColumn.news.lmid, '6854');
    expect(EmploymentColumn.publicNotices.lmid, '6869');
    expect(
      EmploymentColumn.grassroots.lmid,
      'D10CCE04E497C190E0530100007FF849',
    );
    expect(EmploymentColumn.jobs.isArticle, isFalse);
    expect(EmploymentColumn.notices.isArticle, isTrue);
  });

  test('不同栏目的列表字段折算到同一组展示字段', () {
    final job = EmploymentItem.fromJson(EmploymentColumn.jobs, {
      'zpgwid': 1000000000776951,
      'zwmc': 'KA大客户销售',
      'dwmc': '南京数脉动力信息技术有限公司',
      'zzshsj': '2026-12-08 19:04:41',
      'gzdd': '江苏省南京市浦口区',
    });
    expect(job.id, '1000000000776951');
    expect(job.title, 'KA大客户销售');
    expect(job.subtitle, '南京数脉动力信息技术有限公司');
    expect(job.location, '江苏省南京市浦口区');

    final fair = EmploymentItem.fromJson(EmploymentColumn.fairs, {
      'zphid': '1000000000082063',
      'zphmc': '专场招聘会',
      'jbkssj': '2026-12-23 14:30:00',
      'jbcd': '学术交流中心',
    });
    expect(fair.id, '1000000000082063');
    expect(fair.dateLabel, '2026-12-23 14:30:00');

    final lecture = EmploymentItem.fromJson(EmploymentColumn.lectures, {
      'xjhid': '1000000000344070',
      'xjhmc': '江苏新能集中招聘',
      'kssjd': '2026-12-20 18:00-19:00',
      'xjlbdm': '0',
      'jbdd': '空中宣讲会',
    });
    expect(lecture.subtitle, '空中宣讲会');
    expect(lecture.location, '空中宣讲会');

    final article = EmploymentItem.fromJson(EmploymentColumn.news, {
      'xwid': '5C08A2D05D0F6844E0630100007F68FB',
      'xwbt': '校企对接交流',
      'fbsj': '2026-09-22',
      'tzljdz': null,
    });
    expect(article.id, '5C08A2D05D0F6844E0630100007F68FB');
    expect(article.dateLabel, '2026-09-22');
    expect(article.link, isNull);
  });

  test('详情正文去标签并提取绝对地址图片', () {
    final detail = EmploymentDetail.fromJson(EmploymentColumn.news, {
      'xwbt': '标题',
      'fbsj': '2026-09-22',
      'xwnr':
          '<style>a{}</style><p>第一行</p>'
          '<p><img src="https://www.91job.org.cn/pub/file/download/123"></p>'
          '<p>第二行</p>',
    });
    expect(detail.title, '标题');
    expect(detail.description, '第一行\n\n第二行');
    expect(detail.imageUrls, [
      'https://www.91job.org.cn/pub/file/download/123',
    ]);
  });

  test('正文保留段落与段内换行，列表项单独成行', () {
    expect(
      htmlToText(
        '<p>第一段第一行<br>第一段第二行</p>'
        '<p>&nbsp;&nbsp;第二段</p>'
        '<ul><li>条目一</li><li>条目二</li></ul>',
      ),
      '第一段第一行\n第一段第二行\n\n第二段\n\n- 条目一\n- 条目二',
    );
  });

  test('正文表格按行拆开，单元格用竖线分隔', () {
    expect(
      htmlToText(
        '<table><tr><td>岗位</td><td>人数</td></tr>'
        '<tr><td>销售</td><td>4</td></tr></table>',
      ),
      '岗位 | 人数\n\n销售 | 4',
    );
  });

  test('链接文字不是地址时保留地址', () {
    expect(
      htmlToText('<p>详见<a href="https://a.example.com/x">通知</a></p>'),
      '详见通知 https://a.example.com/x',
    );
    expect(
      htmlToText(
        '<p><a href="https://a.example.com/x">https://a.example.com/x</a></p>',
      ),
      'https://a.example.com/x',
    );
  });

  test('相对链接补成绝对地址', () {
    expect(
      htmlToText('<p><a href="/sub-station/detail?xwid=1">点此查看</a></p>'),
      '点此查看 https://njust.91job.org.cn/sub-station/detail?xwid=1',
    );
  });

  test('文件附件单独提取，正文里不再重复地址', () {
    const html =
        '<p>材料见附件。</p>'
        '<p><a href="https://www.91job.org.cn/pub/file/download/123" '
        'target="_blank">附件1：报名表.xls</a></p>'
        '<p><a href="/pub/file/download/456">附件2：职位表.pdf</a></p>'
        '<p><a href="https://a.example.com/x">相关通知</a></p>';
    final attachments = htmlAttachments(html);
    expect(attachments, hasLength(2));
    expect(attachments.first.title, '附件1：报名表.xls');
    expect(
      attachments.first.url,
      'https://www.91job.org.cn/pub/file/download/123',
    );
    expect(
      attachments.last.url,
      'https://njust.91job.org.cn/pub/file/download/456',
    );
    final text = htmlToText(html);
    expect(text, isNot(contains('/pub/file/download/')));
    expect(text, contains('附件1：报名表.xls'));
    expect(text, contains('相关通知 https://a.example.com/x'));
  });

  test('附件按地址去重，同一地址只出现一次', () {
    const html =
        '<p><a href="https://a.example.com/1.pdf">表一.pdf</a></p>'
        '<p><a href="https://a.example.com/1.pdf">表一.pdf</a></p>';
    expect(htmlAttachments(html), hasLength(1));
  });

  test('带 download 属性或文档扩展名的链接算附件，邮件与网页链接不算', () {
    const html =
        '<p><a href="https://a.example.com/get?id=1" download="附件.zip">'
        '下载</a></p>'
        '<p><a href="https://a.example.com/a.docx">正文</a></p>'
        '<p><a href="mailto:a@b.com">a@b.com</a></p>'
        '<p><a href="https://a.example.com/news/1">新闻</a></p>';
    expect(htmlAttachments(html).map((attachment) => attachment.title), [
      '附件.zip',
      '正文',
    ]);
  });

  test('详情把正文附件带出来', () {
    final detail = EmploymentDetail.fromJson(EmploymentColumn.news, {
      'xwbt': '标题',
      'xwnr':
          '<p>正文</p><p>'
          '<a href="https://www.91job.org.cn/pub/file/download/1">名单.xlsx</a>'
          '</p>',
    });
    expect(detail.attachments.single.title, '名单.xlsx');
    expect(detail.attachments.single.url, contains('/pub/file/download/1'));
  });

  test('正文为空时把 wjlj 当成整篇内容，标题取地址里的文件名', () {
    final detail = EmploymentDetail.fromJson(EmploymentColumn.notices, {
      'xwbt': '南京理工大学2027届毕业生智慧就业系统使用手册',
      'xwnr': null,
      'wjlj':
          'https://91job.oos-jssz.ctyunapi.cn/xwgl/2026/10/15/'
          '8b36c9f47f90de3a9a516707067c8f85_1792031798_'
          '2027%E5%B1%8A%E6%AF%95%E4%B8%9A%E7%94%9F%E6%89%8B%E5%86%8C.pdf'
          '?Signature=abc&Expires=1796758793',
    });
    expect(detail.sections, isEmpty);
    expect(detail.attachments.single.title, '2027届毕业生手册.pdf');
    expect(detail.attachments.single.url, contains('Signature=abc'));
  });

  test('wjlj 与正文附件重复时只保留一条', () {
    const url = 'https://njust.91job.org.cn/pub/file/download/9';
    final detail = EmploymentDetail.fromJson(EmploymentColumn.news, {
      'xwbt': '标题',
      'xwnr': '<p><a href="$url">名单.pdf</a></p>',
      'wjlj': url,
    });
    expect(detail.attachments.length, 1);
    expect(detail.attachments.single.title, '名单.pdf');
  });

  test('wjlj 为空或不是绝对地址时不产生附件', () {
    for (final value in [null, '', 'javascript:void(0)']) {
      final detail = EmploymentDetail.fromJson(EmploymentColumn.news, {
        'xwbt': '标题',
        'xwnr': '<p>正文</p>',
        'wjlj': value,
      });
      expect(detail.attachments, isEmpty);
    }
  });

  test('岗位详情的 zwms 拆成带标题的分段', () {
    final detail = EmploymentDetail.fromJson(EmploymentColumn.jobs, {
      'zwmc': 'KA大客户销售',
      'dwmc': '南京数脉动力信息技术有限公司',
      'zwms':
          '{"gwzz":"1、跑客户\\n2、签合同","rzzg":"本科以上",'
          '"xzfl":"150元/天"}',
      'xqzy': '金融类,统计类',
      'dwjj': '<p>公司简介正文</p>',
    });
    expect(detail.sections.map((section) => section.title), [
      '岗位职责',
      '任职资格',
      '薪资福利',
      '专业要求',
      '公司简介',
    ]);
    expect(detail.sections.first.body, '1、跑客户\n2、签合同');
    expect(detail.sections.last.body, '公司简介正文');
  });

  test('zwms 不是 JSON 时整段显示，不丢内容', () {
    final detail = EmploymentDetail.fromJson(EmploymentColumn.jobs, {
      'zwmc': '岗位',
      'zwms': '旧格式的岗位描述',
    });
    expect(detail.sections.single.title, isNull);
    expect(detail.sections.single.body, '旧格式的岗位描述');
  });

  test('原文链接优先用站点给定地址，否则回落到栏目路由', () {
    expect(
      employmentSourceUrl(
        EmploymentColumn.news,
        'abc',
        externalLink: 'https://mp.weixin.qq.com/s/example',
      ),
      'https://mp.weixin.qq.com/s/example',
    );
    expect(
      employmentSourceUrl(EmploymentColumn.fairs, '1000000000082063'),
      'https://njust.91job.org.cn/sub-station/recruitmentDetail'
      '?zphid=1000000000082063&xxdm=10288',
    );
    expect(
      employmentSourceUrl(EmploymentColumn.jobs, '123'),
      contains('/sub-station/jobDetails?zpgwid=123&xxdm=10288'),
    );
  });
}
