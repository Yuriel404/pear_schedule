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
