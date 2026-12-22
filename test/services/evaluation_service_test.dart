import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/evaluation.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/services/evaluation_service.dart';
import 'package:njust_schedule/services/form_encoding.dart';
import 'package:njust_schedule/services/notification_service.dart';

void main() {
  final findUri = Uri.parse(
    'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_find.do',
  );

  group('评教分类解析', () {
    test('解析四类链接并还原 HTML 实体、转成绝对地址', () {
      const html = '''
<html><body>
<a href="xspj_list.do?pj0502id=1&amp;xnxq01id=2026-2027-1&amp;pj01id=11">理论课评教</a>
<a href="/njlgdx/xspj/xspj_list.do?pj0502id=2&xnxq01id=2026-2027-1&pj01id=12">理论课评课</a>
<a href="/njlgdx/xspj/xspj_list.do?pj0502id=1&xnxq01id=2026-2027-1&pj01id=11">理论课评教</a>
<a href="/njlgdx/other.do">无关链接</a>
</body></html>
''';
      final categories = parseEvaluationCategories(html, findUri);
      expect(categories, hasLength(2));
      expect(categories.map((item) => item.label), ['理论课评教', '理论课评课']);
      expect(
        categories.first.listUri.toString(),
        'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj0502id=1&xnxq01id=2026-2027-1&pj01id=11',
      );
    });
  });

  group('评教列表解析', () {
    const html = '''
<html><body>
<form name="listForm" method="post" action="/njlgdx/xspj/xspj_list.do?pj0502id=1&amp;xnxq01id=2026-2027-1&amp;pj01id=11">
  <input type="hidden" name="pageIndex" value="1">
  <input type="hidden" name="pj01id" value="11">
</form>
<table id="dataList">
  <tr><th>序号</th><th>课程编号</th><th>课程名称</th><th>授课教师</th><th>总评分</th><th>已评</th><th>是否提交</th><th>操作</th></tr>
  <tr>
    <td>1</td><td>06039901</td><td>Python程序设计</td><td>张老师</td><td></td><td></td><td>否</td>
    <td>
      <a href="javascript:openWindow('/njlgdx/xspj/xspj_edit.do?xnxq01id=2026-2027-1&amp;pj01id=11&amp;jx02id=1001',1000,700)">评价</a>
      <a onclick="openWindow('/njlgdx/xspj/xspj_edit.do?xnxq01id=2026-2027-1&amp;pj01id=11&amp;jx02id=1001')">评价</a>
    </td>
  </tr>
  <tr>
    <td>2</td><td>36100002</td><td>形势与政策(1)</td><td>李老师</td><td>99</td><td>已评</td><td>已提交</td>
    <td><a href="/njlgdx/xspj/xspj_edit.do?xnxq01id=2026-2027-1&amp;pj01id=11&amp;jx02id=1002">查看</a></td>
  </tr>
</table>
<div>共1页 2条</div>
</body></html>
''';

    test('按表头取列、去重链接、识别未评与已评', () {
      final parsed = parseEvaluationListHtml(
        html,
        Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj0502id=1',
        ),
        categoryLabel: '理论课评教',
      );
      expect(parsed.page.totalCount, 2);
      expect(parsed.page.totalPages, 1);
      expect(parsed.page.currentPage, 1);
      expect(parsed.page.tasks, hasLength(2));
      expect(parsed.page.tasks[0].courseName, 'Python程序设计');
      expect(parsed.page.tasks[0].courseCode, '06039901');
      expect(parsed.page.tasks[0].teacherName, '张老师');
      expect(parsed.page.tasks[0].status, EvaluationStatus.pending);
      expect(parsed.page.tasks[0].totalScore, isNull);
      expect(
        parsed.page.tasks[0].editUri.toString(),
        'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?xnxq01id=2026-2027-1&pj01id=11&jx02id=1001',
      );
      expect(parsed.page.tasks[1].status, EvaluationStatus.submitted);
      expect(parsed.page.tasks[1].totalScore, 99);
    });

    test('保留分页表单 action 与隐藏字段', () {
      final parsed = parseEvaluationListHtml(
        html,
        Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj0502id=1',
        ),
        categoryLabel: '理论课评教',
      );
      expect(
        parsed.paginationActionUri.toString(),
        'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj0502id=1&xnxq01id=2026-2027-1&pj01id=11',
      );
      expect(parsed.paginationFields['pageIndex'], '1');
      expect(parsed.paginationFields['pj01id'], '11');
    });

    test('真实已提交行显示是 / 是 / 查看，入口带 type=view', () {
      const liveHtml = '''
<html><body><table>
  <tr><th>序号</th><th>课程编号</th><th>课程名称</th><th>授课教师</th><th>总评分</th><th>已评</th><th>是否提交</th><th>操作</th></tr>
  <tr>
    <td>1</td><td>06039901</td><td>Python程序设计</td><td>张老师</td><td>98.4</td><td>是</td><td>是</td>
    <td><a href="javascript:openWindow('/njlgdx/xspj/xspj_edit.do?xnxq01id=2026-2027-1&amp;pj01id=11&amp;pj0502id=22&amp;jx02id=1001&amp;jx0404id=2001&amp;xsflid=3&amp;jg0101id=4&amp;zpf=100&amp;type=view', 'main', 1000, 700)">[ 查看 ]</a></td>
  </tr>
</table><div>共1页 1条</div></body></html>
''';
      final parsed = parseEvaluationListHtml(
        liveHtml,
        Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj0502id=22',
        ),
        categoryLabel: '理论课评教',
      );
      final task = parsed.page.tasks.single;
      expect(task.status, EvaluationStatus.submitted);
      expect(task.totalScore, 98.4);
      expect(task.editUri?.queryParameters['type'], 'view');
      expect(task.editUri?.queryParameters['jx0404id'], '2001');
    });

    test('已评但未提交按已保存处理，不误判为已提交', () {
      const savedHtml = '''
<html><body><table>
  <tr><th>序号</th><th>课程编号</th><th>课程名称</th><th>授课教师</th><th>总评分</th><th>已评</th><th>是否提交</th><th>操作</th></tr>
  <tr>
    <td>1</td><td>06039901</td><td>Python程序设计</td><td>张老师</td><td>66</td><td>已评</td><td>否</td>
    <td><a href="/njlgdx/xspj/xspj_edit.do?jx02id=1001">继续评价</a></td>
  </tr>
</table><div>共1页 1条</div></body></html>
''';
      final parsed = parseEvaluationListHtml(
        savedHtml,
        Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj0502id=1',
        ),
        categoryLabel: '理论课评教',
      );
      expect(parsed.page.tasks.single.status, EvaluationStatus.saved);
      expect(parsed.page.tasks.single.totalScore, 66);
    });
  });

  group('评教表单解析', () {
    const html = '''
<html><body>
<form id="Form1" name="Form1" method="post" action="/njlgdx/xspj/xspj_save.do" target="ifrmHidden">
  <input type="hidden" name="issubmit" id="issubmit" value="0">
  <input type="hidden" name="pj09id" value="901">
  <input type="hidden" name="pj01id" value="11">
  <input type="hidden" name="pj06xh" value="4">
  <input type="hidden" name="pj06xh" value="8">
  <input type="hidden" name="pj0601fz_4_AAA" value="10">
  <input type="hidden" name="pj0601fz_4_BBB" value="8">
  <input type="hidden" name="pj0601fz_4_CCC" value="6">
  <input type="hidden" name="pj0601fz_4_DDD" value="4">
  <input type="hidden" name="pj0601fz_4_EEE" value="2">
  <input type="hidden" name="pj0601fz_8_FFF" value="0">
  <input type="hidden" name="pj0601fz_8_GGG" value="0">
  <input type="hidden" name="pj0601fz_8_HHH" value="0">
  <input type="hidden" name="pj0601fz_8_III" value="0">
  <input type="hidden" name="pj0601fz_8_JJJ" value="0">
  <table>
    <tr>
      <td>将社会主义核心价值观融入教学，把正确世界观、人生观和价值观培养贯穿于教学全过程</td>
      <td>
        <input type="radio" name="pj0601id_4" value="AAA" checked>很符合
        <input type="radio" name="pj0601id_4" value="BBB">较符合
        <input type="radio" name="pj0601id_4" value="CCC">一般
        <input type="radio" name="pj0601id_4" value="DDD">不符合
        <input type="radio" name="pj0601id_4" value="EEE">极不符合
      </td>
    </tr>
    <tr>
      <td>你估计这门课程分数</td>
      <td>
        <input type="radio" name="pj0601id_8" value="FFF" checked>85分以上
        <input type="radio" name="pj0601id_8" value="GGG">70-84分
        <input type="radio" name="pj0601id_8" value="HHH">60-69分
        <input type="radio" name="pj0601id_8" value="III">40-59分
        <input type="radio" name="pj0601id_8" value="JJJ">40分以下
      </td>
    </tr>
  </table>
  <input type="button" name="bc" value="保存" onclick="saveData(this,'0')">
  <input type="button" name="tj" value="提交" onclick="saveData(this,'1')">
  <input type="button" name="qx" value="关闭" onclick="window.close()">
</form>
</body></html>
''';

    test('题目按页面顺序，选项文字与分值正确，重复 pj06xh 不丢失', () {
      final form = parseEvaluationFormHtml(
        html,
        Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?jx02id=1001',
        ),
      );
      expect(form.questions, hasLength(2));
      expect(form.questions.map((question) => question.key), ['4', '8']);
      expect(form.questions[0].text, '将社会主义核心价值观融入教学，把正确世界观、人生观和价值观培养贯穿于教学全过程');
      expect(form.questions[0].options.map((option) => option.label), [
        '很符合',
        '较符合',
        '一般',
        '不符合',
        '极不符合',
      ]);
      expect(form.questions[0].options.map((option) => option.score), [
        10,
        8,
        6,
        4,
        2,
      ]);
      expect(form.questions[0].selectedValue, 'AAA');
      expect(form.questions[1].maxScore, 0);
      expect(form.questions[1].selectedValue, 'FFF');
      expect(
        form.hiddenFields
            .where((field) => field.name == 'pj06xh')
            .map((field) => field.value),
        ['4', '8'],
      );
      expect(form.maxScore, 10);
    });

    test('提交字段保留重复题号、设置 issubmit，并带上每题选择', () {
      final form = parseEvaluationFormHtml(
        html,
        Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?jx02id=1001',
        ),
      );
      final fields = buildEvaluationSubmitFields(form, const {
        '4': 'AAA',
        '8': 'FFF',
      }, finalSubmit: true);
      expect(fields.where((field) => field.key == 'issubmit'), hasLength(1));
      expect(fields.firstWhere((field) => field.key == 'issubmit').value, '1');
      expect(
        fields
            .where((field) => field.key == 'pj06xh')
            .map((field) => field.value),
        ['4', '8'],
      );
      expect(
        fields.firstWhere((field) => field.key == 'pj0601id_4').value,
        'AAA',
      );
      expect(
        fields.firstWhere((field) => field.key == 'pj0601id_8').value,
        'FFF',
      );
      expect(
        fields.firstWhere((field) => field.key == 'pj0601fz_4_AAA').value,
        '10',
      );
      expect(fields.any((field) => field.key == 'bc'), isFalse);
      expect(fields.any((field) => field.key == 'tj'), isFalse);

      final encoded = encodeFormEntries(fields);
      expect('pj06xh=4'.allMatches(encoded), hasLength(1));
      expect('pj06xh=8'.allMatches(encoded), hasLength(1));
      expect(encoded, contains('issubmit=1'));
    });

    test('缺题时组装请求体直接报错', () {
      final form = parseEvaluationFormHtml(
        html,
        Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?jx02id=1001',
        ),
      );
      expect(
        () => buildEvaluationSubmitFields(form, const {
          '4': 'AAA',
        }, finalSubmit: false),
        throwsA(isA<EvaluationException>()),
      );
    });
  });

  group('评教保存结果判断', () {
    test('成功提示返回成功', () {
      final result = parseEvaluationSubmitResult(
        statusCode: 200,
        body: "<script>alert('保存成功');</script>",
        finalSubmit: false,
      );
      expect(result.success, isTrue);
      expect(result.message, contains('保存成功'));
    });

    test('JavaScript Unicode 转义的失败提示返回失败', () {
      final result = parseEvaluationSubmitResult(
        statusCode: 200,
        body: r"<script>alert('\u4fdd\u5b58\u5931\u8d25:null');</script>",
        finalSubmit: false,
      );
      expect(result.success, isFalse);
      expect(result.message, contains('保存失败'));
    });

    test('空响应且 HTTP 成功按成功处理', () {
      final result = parseEvaluationSubmitResult(
        statusCode: 200,
        body: '',
        finalSubmit: true,
      );
      expect(result.success, isTrue);
      expect(result.message, '已提交');
    });

    test('HTTP 失败不按成功处理', () {
      final result = parseEvaluationSubmitResult(
        statusCode: 500,
        body: '',
        finalSubmit: false,
      );
      expect(result.success, isFalse);
      expect(result.message, contains('500'));
    });
  });

  group('成绩评教提示', () {
    ScoreEntry entry(String score) {
      return ScoreEntry(
        semester: '2026-2027-1',
        courseCode: '06039901',
        courseName: 'Python程序设计',
        score: score,
        scoreFlag: '',
        credit: '2',
        totalHours: '32',
        assessmentMethod: '',
        courseAttribute: '',
        courseNature: '',
      );
    }

    test('只有新增记录带评教字样时才把通知目标切到评教页', () {
      final prompt = ScoreChange(
        semester: '2026-2027-1',
        courseCode: '06039901',
        courseName: 'Python程序设计',
        added: [entry('成绩请评教')],
        removed: [entry('93')],
      );
      expect(hasEvaluationMarker('成绩请评教'), isTrue);
      expect(hasEvaluationMarker('已评教'), isTrue);
      expect(hasEvaluationMarker('93'), isFalse);
      expect(scoreChangeHasEvaluationPrompt(prompt), isTrue);
      expect(
        AppNotificationService.payloadForScoreChanges([prompt]),
        AppNotificationService.evaluationPayload,
      );
    });

    test('普通成绩变动仍跳成绩页，移除旧评教记录也不跳评教', () {
      final normal = ScoreChange(
        semester: '2026-2027-1',
        courseCode: '06039901',
        courseName: 'Python程序设计',
        added: [entry('93')],
      );
      final removal = ScoreChange(
        semester: '2026-2027-1',
        courseCode: '06039901',
        courseName: 'Python程序设计',
        removed: [entry('成绩请评教')],
      );
      expect(scoreChangeHasEvaluationPrompt(normal), isFalse);
      expect(scoreChangeHasEvaluationPrompt(removal), isFalse);
      expect(
        AppNotificationService.payloadForScoreChanges([normal, removal]),
        AppNotificationService.scorePayload,
      );
    });
  });
}
