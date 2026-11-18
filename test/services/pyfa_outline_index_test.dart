import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';

/// 夹具取自实测页面（2026-11-18，`pyfa/pyfa_query` POST 第一页）。
const _html = '''
<html><body><table>
<tr> <td>5</td> <td>2022-2023-1</td> <td align="left">11123301</td> <td align="left">高等数学（Ⅰ）</td>
  <td align="left">数学与统计学院</td> <td>5</td> <td>80</td> <td>考试</td> <td>必修</td> <td>是</td>
  <td> <a href="#" onclick="kcdgView('11123301')" >课程大纲查看</a> </td> </tr>
<tr> <td>12</td> <td>2022-2023-2</td> <td align="left">10063001</td> <td align="left">数据结构</td>
  <td align="left">自动化学院</td> <td>2</td> <td>32</td> <td>考试</td> <td>必修</td> <td>是</td>
  <td> <a href="#" onclick="kcdgView('4F0EB6F118634BB194E9356D27D31901')" >课程大纲查看</a> </td> </tr>
<tr> <td>13</td> <td>11031201</td> <td>线性代数</td> <td>数学与统计学院</td> <td>2.5</td> <td>40</td>
  <td>考试</td> <td>必修</td> <td>是</td>
  <td> <a href="#" onclick="kcdgView('B563E7CDB39D4AF89F0DBC06962A538C')" >课程大纲查看</a> </td> </tr>
<tr> <td>14</td> <td>11223301</td> <td>高等数学（Ⅱ）</td> <td>数学与统计学院</td> <td>6</td> <td>96</td>
  <td>考试</td> <td>必修</td> <td>是</td>
  <td> <a href="#" onclick="kcdgView('11223301')" >课程大纲查看</a> </td> </tr>
</table>
<div>转到 共5页&nbsp;95条</div>
</body></html>
''';

void main() {
  group('培养方案页解析', () {
    test('取出课程号 → 大纲 ID：课程号本身也可以当 ID', () {
      final index = NjustJwcService.parseCourseOutlineIdIndex(_html);

      expect(index['10063001'], '4F0EB6F118634BB194E9356D27D31901');
      expect(index['11031201'], 'B563E7CDB39D4AF89F0DBC06962A538C');
      // 这两门的链接参数就是课程号：教务拿课程号当 jx02id，照样能用。
      expect(index['11123301'], '11123301');
      expect(index['11223301'], '11223301');
      expect(index.length, 4);
    });

    test('参数为空表示没有大纲，不收录', () {
      const html = '''
<tr><td>1</td><td>2022-2023-1</td><td>10063001</td><td>数据结构</td><td>是</td>
<td><a href="#" onclick="kcdgView('')">课程大纲查看</a></td></tr>
''';
      expect(NjustJwcService.parseCourseOutlineIdIndex(html), isEmpty);
    });

    test('学号式课程号带字母后缀也能识别', () {
      const html = '''
<tr><td>16</td><td>2022-2023-2</td><td align="left">1312060D</td><td>大学物理（Ⅰ）</td>
<td>物理学院</td><td>3.5</td><td>56</td><td>考试</td><td>必修</td><td>是</td>
<td><a href="#" onclick="kcdgView('5A1FC66005D2432EAFF9E674E4F06B76')">课程大纲查看</a></td></tr>
''';
      final index = NjustJwcService.parseCourseOutlineIdIndex(html);
      expect(index['1312060D'], '5A1FC66005D2432EAFF9E674E4F06B76');
    });

    test('同一门课跨学期重复出现时保留第一条', () {
      const html = '''
<tr><td>1</td><td>2021-2022-1</td><td>10063001</td><td>数据结构</td><td>是</td>
<td><a href="#" onclick="kcdgView('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA')">课程大纲查看</a></td></tr>
<tr><td>2</td><td>2022-2023-2</td><td>10063001</td><td>数据结构</td><td>是</td>
<td><a href="#" onclick="kcdgView('BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB')">课程大纲查看</a></td></tr>
''';
      final index = NjustJwcService.parseCourseOutlineIdIndex(html);
      expect(index.length, 1);
      expect(index['10063001'], 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');
    });

    test('解析总页数', () {
      expect(NjustJwcService.parsePyfaPageCount(_html), 5);
      expect(NjustJwcService.parsePyfaPageCount('<div>共 12 页</div>'), 12);
      // 拿不到分页文本时按 1 页处理，不能让遍历提前退出成 0 页。
      expect(NjustJwcService.parsePyfaPageCount('<html></html>'), 1);
    });

    test('登录页/错误页解析出空表', () {
      const login = '<html><body>用户没有登录，请重新登录！</body></html>';
      expect(NjustJwcService.parseCourseOutlineIdIndex(login), isEmpty);
    });
  });
}
