import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/classroom_course_entry.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';

/// 教室课表 `#kbtable` 的离线解析测试。
///
/// 样本手工构造（结构照抄教务：表头两行 + 每行一间教室 + 42 个数据列），
/// 内容全部脱敏，不包含真实姓名与学号。
void main() {
  const header =
      '<table id="kbtable">'
      '<tr><th></th><th colspan="6">星期一</th><th colspan="6">星期二</th></tr>'
      '<tr><td>教室\\节次</td>'
      '<td>010203</td><td>0405</td><td>0607</td><td>080910</td><td>111213</td><td>14</td>'
      '<td>010203</td><td>0405</td><td>0607</td><td>080910</td><td>111213</td><td>14</td>'
      '</tr>';

  String row(String room, Map<int, String> cells) {
    final tds = List.generate(42, (index) {
      final content = cells[index];
      if (content == null) {
        return '<td valign="top"><nobr>&nbsp;</nobr></td>';
      }
      return '<td valign="top"><nobr>'
          '<div id=\'\' class="kbcontent1">$content</div>'
          '</nobr></td>';
    }).join();
    return '<tr><td><nobr>$room</nobr></td>$tds</tr>';
  }

  group('教室课表解析', () {
    test('表头两行被跳过，只解析教室行', () {
      final html =
          '$header'
          '${row('I-201', {0: '通信原理<br>李鹏<br>(2-6,8-10,13周)<br>9241042201,9241042202'})}'
          '</table>';
      final entries = NjustJwcService.parseClassroomScheduleHtml(html);
      expect(entries, hasLength(1));
      expect(entries.single.roomName, 'I-201');
    });

    test('四段内容解析成课程名 / 教师 / 周次 / 班级', () {
      final html =
          '$header'
          '${row('I-201', {0: '通信原理<br>李鹏<br>(2-6,8-10,13周)<br>9241042201,9241042202'})}'
          '</table>';
      final entry = NjustJwcService.parseClassroomScheduleHtml(html).single;
      expect(entry.courseName, '通信原理');
      expect(entry.teacher, '李鹏');
      expect(entry.weeksText, '2-6,8-10,13周');
      expect(entry.classNames, ['9241042201', '9241042202']);
      expect(entry.dayIndex, 0);
      expect(entry.sectionGroupIndex, 0);
      expect(entry.activeWeeks, [2, 3, 4, 5, 6, 8, 9, 10, 13]);
    });

    test('列序换算成星期与节次组：第 7 列 = 周二第 4-5 节', () {
      final html =
          '$header'
          '${row('II-305', {7: '大学物理<br>李红霞<br>(4-6周)<br>9251016301'})}'
          '</table>';
      final entry = NjustJwcService.parseClassroomScheduleHtml(html).single;
      expect(entry.dayIndex, 1);
      expect(entry.sectionGroupIndex, 1);
      expect(entry.startSection, 3);
      expect(entry.sectionCount, 2);
    });

    test('周次与教师写在同一段时也能拆开', () {
      final html =
          '$header'
          '${row('致真A101', {13: '机械制图<br>王强(3-5周)<br>9231018701'})}'
          '</table>';
      final entry = NjustJwcService.parseClassroomScheduleHtml(html).single;
      expect(entry.teacher, '王强');
      expect(entry.weeksText, '3-5周');
      expect(entry.classNames, ['9231018701']);
      expect(entry.sectionGroupIndex, 1);
    });

    test('空格子不产生条目；同一行多门课都保留', () {
      final html =
          '$header'
          '${row('I-201', {
            0: '课程甲<br>教师甲<br>(1-3周)<br>班级甲',
            2: '课程乙<br>教师乙<br>(2-4周)<br>班级乙',
          })}'
          '</table>';
      final entries = NjustJwcService.parseClassroomScheduleHtml(html);
      expect(entries.map((entry) => entry.courseName), ['课程甲', '课程乙']);
      expect(entries.map((entry) => entry.sectionGroupIndex), [0, 2]);
    });

    test('响应不是课表（登录页 / 改版）时返回空列表而不是抛异常', () {
      expect(
        NjustJwcService.parseClassroomScheduleHtml(
          '<html><body><form>请登录</form></body></html>',
        ),
        isEmpty,
      );
    });
  });

  group('列表展示文案', () {
    test('教师、周次与节次合成一行，周次用顿号分隔', () {
      final html =
          '$header'
          '${row('I-201', {0: '通信原理<br>李鹏<br>(2-6,8-10,13周)<br>9241042201'})}'
          '</table>';
      final entry = NjustJwcService.parseClassroomScheduleHtml(html).single;
      // 第 0 列 = 星期一第一大节（1-3 节）。
      expect(entry.sectionLabel, '第 1-3 节');
      expect(entry.listSubtitle, '李鹏 · 第 2-6、8-10、13 周 · 第 1-3 节');
    });

    test('没有教师时不留空的分隔符；周次缺失照旧说明', () {
      const noTeacher = ClassroomCourseEntry(
        roomName: 'I-201',
        courseName: '通信原理',
        teacher: '',
        weeksText: '2周',
        classNames: ['9241042201'],
        dayIndex: 1,
        sectionGroupIndex: 1,
      );
      expect(noTeacher.listSubtitle, '第 2 周 · 第 4-5 节');

      const noWeeks = ClassroomCourseEntry(
        roomName: 'I-201',
        courseName: '通信原理',
        teacher: '李鹏',
        weeksText: '',
        classNames: [],
        dayIndex: 1,
        sectionGroupIndex: 5,
      );
      expect(noWeeks.listSubtitle, '李鹏 · 周次未知 · 第 14 节');
    });
  });
}
