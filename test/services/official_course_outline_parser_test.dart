import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/official_course_outline_parser.dart';

void main() {
  test('解析教务官方大纲基础信息、章节、教材与实验', () {
    final data = parseOfficialCourseOutlineHtml(
      _officialHtml,
      expectedCode: '14060604',
      sourceUrl: 'https://bkjw.example/kcdg',
    );

    expect(data, isNotNull);
    expect(data!.isOfficial, isTrue);
    expect(data.code, '14060604');
    expect(data.displayName, '专用英语-英美文化');
    expect(data.nameEn, 'British and American Culture');
    expect(data.credit, '2');
    expect(data.outline!.teacher, '许明');
    expect(data.outline!.intro, contains('英美文化'));
    expect(data.outline!.objectives, contains('跨文化'));
    expect(data.outline!.ideology, '建立文化自信');
    expect(data.chapters, hasLength(1));
    expect(data.chapters.single.number, '1');
    expect(data.chapters.single.title, 'Unit 1 The Land and the People');
    expect(data.chapters.single.ideology, '理解移民背景');
    expect(data.chapters.single.hours.lecture, '5.00');
    expect(data.books.single.title, '《新编英美文化教程》');
    expect(data.books.single.editor, '王恩铭');
    expect(data.labs.single.title, '文化展示');
  });

  test('课程号不匹配或不是官方大纲页时拒绝解析', () {
    expect(
      parseOfficialCourseOutlineHtml(_officialHtml, expectedCode: '10063001'),
      isNull,
    );
    expect(parseOfficialCourseOutlineHtml('<html>登录页</html>'), isNull);
  });

  test('解析课程总库 2022 模板的章节、成绩占比与 ISBN', () {
    final data = parseOfficialCourseOutlineHtml(
      _courseCatalog2022Html,
      expectedCode: '161803E1',
    );

    expect(data, isNotNull);
    expect(data!.displayName, '软技能 I');
    expect(data.outline!.version, '2022');
    expect(data.outline!.goals, ['目标一', '目标二']);
    expect(data.outline!.examWeight, '课堂表现 10%；课程论文 90%');
    expect(data.chapters, hasLength(2));
    expect(data.chapters.first.title, '简介');
    expect(data.chapters.first.ideology, '鼓励学生坚持创新');
    expect(data.chapters.first.hours.lecture, '2');
    expect(data.books.single.isbn, '9787000000001');
  });
}

const _officialHtml = '''
<html><body>
<form>
  <input name="kcbh" value="14060604">
  <input name="kcmc" value="专用英语-英美文化">
  <input name="kcywmc" value="British and American Culture">
  <input name="skyz" value="中文">
  <input name="kkdw" value="外国语学院">
  <input name="kclb" value="理论课（不含实践）">
  <input name="fzr" value="许明">
  <input name="shr" value="孙海燕">
  <input name="xf" value="2">
  <input name="zxs" value="32">
  <select name="isskk"><option value="0" selected="selected">否</option></select>
  <input name="khfs" value="考试">
  <textarea name="kcjs">《英美文化》课程介绍</textarea>
  <textarea name="jxmb">提高跨文化交际能力</textarea>
  <textarea name="dymb">建立文化自信</textarea>
  <textarea name="cjjz">平时 40%；考试 60%</textarea>
  <table>
    <tr class="kcap">
      <td>1</td>
      <td><textarea name="jxnr">Unit 1 The Land and the People</textarea></td>
      <td><textarea name="szrrd">理解移民背景</textarea></td>
      <td><input name="jk" value="5.00"></td>
      <td><input name="sy" value="0"></td>
      <td><input name="sj" value="0"></td>
      <td><input name="practice" value="0"></td>
      <td><input name="kw" value="0"></td>
      <td>5</td>
    </tr>
  </table>
  <input name="sm" value="《新编英美文化教程》">
  <input name="zb" value="王恩铭">
  <input name="cbs" value="清华大学出版社">
  <input name="cbnd" value="2016">
  <input name="symc" value="文化展示">
  <textarea name="synr">完成主题展示</textarea>
  <input name="syxs" value="2">
  <select name="sylx"><option selected="selected">实践</option></select>
</form>
</body></html>
''';

const _courseCatalog2022Html = '''
<html><body><form>
  <table id="dataList">
    <tr><th colspan="9">南京理工大学2022版课程教学大纲</th></tr>
    <tr>
      <th>课程编号</th><td><input name="kcbh" value="161803E1"></td>
      <th>课程名称(中)</th><td><input name="kcmc" value="软技能 I"></td>
    </tr>
    <tr>
      <th>学分</th><td><input name="xf" value="1"></td>
      <th>学时</th><td><input name="zxs" value="16"></td>
      <th>考核类型</th><td><input name="khfs" value="考查"></td>
    </tr>
    <tr><td><textarea name="kcjs">课程介绍正文</textarea></td></tr>
    <tr><td><textarea name="jxmb">课程目标正文</textarea></td></tr>
    <tr><td><textarea name="mbsm">目标一</textarea></td></tr>
    <tr><td><textarea name="mbsm">目标二</textarea></td></tr>
    <tr>
      <td>1</td>
      <td><textarea name="jxnr">简介</textarea></td>
      <td><textarea name="szrrd">鼓励学生坚持创新</textarea></td>
      <td><input name="jk" value="2"></td>
      <td><input name="sy" value="0"></td>
      <td><input name="sj" value="0"></td>
      <td><input name="practice" value="0"></td>
      <td><input name="kw" value="0"></td>
      <td>2</td>
    </tr>
    <tr>
      <td>2</td>
      <td><textarea name="jxnr">演讲技巧</textarea></td>
      <td><textarea name="szrrd">理论自信</textarea></td>
      <td><input name="jk" value="14"></td>
      <td><input name="sy" value="0"></td>
      <td><input name="sj" value="0"></td>
      <td><input name="practice" value="0"></td>
      <td><input name="kw" value="0"></td>
      <td>14</td>
    </tr>
    <tr>
      <td><input name="khfs1" value="课堂表现"></td>
      <td><input name="cjzb1" value="10"></td>
      <td><input name="khfs2" value="课程论文"></td>
      <td><input name="cjzb2" value="90"></td>
    </tr>
    <tr>
      <td><input name="sm" value="Soft Skills"></td>
      <td><input name="zb" value="K. Alex"></td>
      <td><input name="isbn" value="9787000000001"></td>
      <td><input name="cbs" value="Example Press"></td>
      <td><input name="cbnd" value="2024"></td>
    </tr>
  </table>
</form></body></html>
''';
