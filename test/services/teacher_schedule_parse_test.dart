import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_location_entry.dart';
import 'package:njust_schedule/models/course_location_filter.dart';
import 'package:njust_schedule/models/teacher_course_entry.dart';
import 'package:njust_schedule/models/teacher_ref.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';

/// 教师课表三件套的 HTML 解析。
///
/// 页面格式没有承诺（教务改版是常态），这里覆盖已知排版与各种兜底：
/// 占位选项、缺列、空地点、合班逗号班级、以及与空格子。
/// 样本按强智教务的真实结构缩减，全部内联以保持离线可跑。
void main() {
  group('教师名单页', () {
    test('解析 <select name="jg0101id">，丢弃占位项并去重', () {
      const html =
          '<body><form name="Form1"><table><tr><td>'
          '<select name="jg0101id" id="jg0101id">'
          '<option value=""></option>'
          '<option value="30047">宗士增</option>'
          '<option value="30047">宗士增（重复项）</option>'
          '<option value="{8F2A4B61-2C31-4B0E-9B6D-0F5A2C9E1A77}">谌瑞宇</option>'
          '<option value="wj0001">章文杰</option>'
          '</select></td></tr></table></form></body>';

      final teachers = NjustJwcService.parseTeacherDirectoryHtml(html).teachers;

      expect(teachers.length, 3);
      expect(teachers[0], const TeacherRef(id: '30047', name: '宗士增'));
      expect(
        teachers[1],
        const TeacherRef(
          id: '{8F2A4B61-2C31-4B0E-9B6D-0F5A2C9E1A77}',
          name: '谌瑞宇',
        ),
      );
      expect(teachers[2], const TeacherRef(id: 'wj0001', name: '章文杰'));
    });

    test('姓名里夹空格实体也能正常取到；找不到下拉框返回空', () {
      const html =
          '<select name="jg0101id">'
          '<option value="30048">王&nbsp;小明</option>'
          '</select>';
      final teachers = NjustJwcService.parseTeacherDirectoryHtml(html).teachers;
      expect(teachers.single.name, '王 小明');

      expect(
        NjustJwcService.parseTeacherDirectoryHtml('<html></html>').teachers,
        isEmpty,
      );
      // 登录页被拦下来时没有下拉框：解析为空，仓库会按「拉不到」处理。
      expect(
        NjustJwcService.parseTeacherDirectoryHtml(
          '<html><body>authserver/login</body></html>',
        ).teachers,
        isEmpty,
      );
    });

    test('院系下拉：编号取自选项文本的 [xxx]，不拿 value 当编号', () {
      // 教务的院系 value 分两代：老院系 value 就是编号（001），后来新增的院系
      // value 换成了随机串（065 → 0VfOo4Byom）。教师课表「教师所在院系」列给的
      // 是**编号**，所以只能从文本里的 [xxx] 取，拿 value 会对不上。
      const html =
          '<select name="jg0101id"><option value="30047">宗士增</option></select>'
          '<select id="skyx" name="skyx">'
          '<option value="">-请选择-</option>'
          '<option value="001">[001]机械工程学院</option>'
          '<option value="0VfOo4Byom">[065]中法工程师学院</option>'
          '<option value="2YiUM8jmHl">[381]紫金战略研究院</option>'
          '</select>';
      final directory = NjustJwcService.parseTeacherDirectoryHtml(html);

      expect(directory.departments.map((item) => item.code), [
        '001',
        '065',
        '381',
      ]);
      expect(directory.departmentNameOf('001'), '机械工程学院');
      expect(directory.departmentNameOf('065'), '中法工程师学院');
      // 查不到就返回 null：让界面决定显示还是不显示，不要把编号当院系名。
      expect(directory.departmentNameOf('999'), isNull);
      expect(directory.departmentNameOf(''), isNull);
    });

    test('院系文本没有 [编号] 前缀时退回用 value 当编号', () {
      const html =
          '<select name="jg0101id"><option value="1">甲</option></select>'
          '<select name="skyx"><option value="003">化学与化工学院</option></select>';
      final directory = NjustJwcService.parseTeacherDirectoryHtml(html);

      expect(directory.departmentNameOf('003'), '化学与化工学院');
    });
  });

  group('课表页的课程号 → 教师（#dataList）', () {
    test('从列表表格取课程号与教师，而不是课表网格', () {
      // 列顺序与真实页面一致：
      // 序号 / 课程号 / 课序号 / 课程名称 / 教师 / 时间 / 学分 / 地点 / 课程属性 / 选课阶段
      const html =
          '<table id="dataList"><tr>'
          '<th>序号</th><th>课程号</th><th>课序号</th><th>课程名称</th><th>教师</th>'
          '<th>时间</th><th>学分</th><th>地点</th><th>课程属性</th><th>选课阶段</th>'
          '</tr>'
          '<tr><td>1</td><td align="center">36600002</td><td align="center">3</td>'
          '<td align="center">形势与政策（Ⅵ）</td><td align="center">张娜</td>'
          '<td align="center">星期二(14-14小节)</td><td align="center">0.2</td>'
          '<td align="center"></td><td align="center">必修</td>'
          '<td align="center">预置</td></tr>'
          '<tr><td>2</td><td>36600002</td><td>4</td><td>形势与政策（Ⅵ）</td>'
          '<td>李四</td><td>星期三</td><td>0.2</td><td></td><td>必修</td>'
          '<td>预置</td></tr>'
          '</table>';
      final map = NjustJwcService.parseCourseTeacherMapHtml(html);

      // 同一课程号保留第一个教师：成绩页按课程号查，结果才稳定。
      expect(map, {'36600002': '张娜'});
    });

    test('没有表格、缺列、教师为空都不炸', () {
      expect(
        NjustJwcService.parseCourseTeacherMapHtml('<html></html>'),
        isEmpty,
      );
      expect(
        NjustJwcService.parseCourseTeacherMapHtml(
          '<table id="dataList"><tr><td>1</td><td>36600002</td></tr></table>',
        ),
        isEmpty,
      );
      expect(
        NjustJwcService.parseCourseTeacherMapHtml(
          '<table id="dataList"><tr><td>1</td><td>36600002</td><td>3</td>'
          '<td>形势与政策</td><td></td></tr></table>',
        ),
        isEmpty,
      );
    });
  });

  group('教师课表表格（#dataList）', () {
    const row1 =
        '<tr><td>1</td><td>临班1</td><td>30</td>'
        '<td>YT000105-0</td><td>装备防护技术</td><td>宗士增</td>'
        '<td>000</td><td>5080910</td><td>江阴致源B107</td>'
        '<td>7-11</td><td>全周</td><td></td></tr>';

    test('真实样本行：12 列全部按位置落到字段上', () {
      final html = '<table id="dataList"><tr><th>序号</th></tr>$row1</table>';
      final entries = NjustJwcService.parseTeacherScheduleHtml(html);

      expect(entries.length, 1);
      final entry = entries.single;
      expect(entry.courseName, '装备防护技术');
      expect(entry.courseCode, 'YT000105-0');
      expect(entry.className, '临班1');
      expect(entry.capacity, '30');
      expect(entry.teacher, '宗士增');
      expect(entry.department, '000');
      expect(entry.location, '江阴致源B107');
      expect(entry.weeksText, '7-11');
      expect(entry.oddEvenText, '全周');
      expect(entry.groupName, isEmpty);
      expect(entry.displayName, '装备防护技术');
    });

    test('展示用的课程编号剥掉教学班序号，原文与去重指纹不受影响', () {
      const html =
          '<table id="dataList"><tr>'
          '<td>1</td><td>临班1</td><td>30</td>'
          '<td>YT000105-0</td><td>装备防护技术</td><td>宗士增</td>'
          '<td>000</td><td>5080910</td><td>江阴致源B107</td>'
          '<td>7-11</td><td>全周</td><td></td>'
          '</tr><tr>'
          '<td>2</td><td>临班2</td><td>30</td>'
          '<td>YT000105-1</td><td>装备防护技术</td><td>宗士增</td>'
          '<td>000</td><td>5080910</td><td>江阴致源B107</td>'
          '<td>7-11</td><td>全周</td><td></td>'
          '</tr></table>';
      final entries = NjustJwcService.parseTeacherScheduleHtml(html);

      // `-0` / `-1` 是教学班序号，不是课程号：展示与查大纲都用纯课程号。
      expect(entries.map((entry) => entry.courseCodeForDisplay), [
        'YT000105',
        'YT000105',
      ]);
      // 原文保留，跨页去重才不会把两个教学班当成同一行。
      expect(entries.map((entry) => entry.courseCode), [
        'YT000105-0',
        'YT000105-1',
      ]);
    });

    test('课程号本身没有后缀时原样返回；空值不抛异常', () {
      const html =
          '<table id="dataList"><tr>'
          '<td>1</td><td>临班1</td><td>30</td>'
          '<td>10063001</td><td>高等数学</td><td>某老师</td>'
          '<td>011</td><td>10102</td><td>Ⅳ-A101</td>'
          '<td>1-16</td><td>全周</td><td></td>'
          '</tr></table>';
      expect(
        NjustJwcService.parseTeacherScheduleHtml(html).single.courseCodeForDisplay,
        '10063001',
      );

      const emptyCodeEntry = TeacherCourseEntry(
        serialNo: '1',
        className: '',
        capacity: '',
        courseCode: '',
        courseName: '',
        teacher: '',
        department: '',
        timeCode: '',
        location: '',
        weeksText: '',
        oddEvenText: '',
        groupName: '',
      );
      expect(emptyCodeEntry.courseCodeForDisplay, isEmpty);
    });

    test('开课时间编码 5080910 → 周五 8-10 节', () {
      final html = '<table id="dataList"><tr><th>x</th></tr>$row1</table>';
      final slots = NjustJwcService.parseTeacherScheduleHtml(html).single.slots;

      expect(slots.length, 1);
      expect(slots.single.dayIndex, 4);
      expect(slots.single.startSection, 7);
      expect(slots.single.sectionCount, 3);
    });

    test('开课时间编码 2111213 → 周二 11-13 节', () {
      const html =
          '<table id="dataList"><tr>'
          '<td>1</td><td>9231082601,9231082602</td><td>120</td>'
          '<td>YT000106-0</td><td>自动控制原理</td><td>李教授</td>'
          '<td>001</td><td>2111213</td><td></td>'
          '<td>4-6,8-15</td><td>单周</td><td>甲组</td>'
          '</tr></table>';
      final entry = NjustJwcService.parseTeacherScheduleHtml(html).single;

      expect(entry.slots.single.dayIndex, 1);
      expect(entry.slots.single.startSection, 10);
      expect(entry.slots.single.sectionCount, 3);
      // 合班课：班级按逗号拆开。
      expect(entry.classNames, ['9231082601', '9231082602']);
      // 地点为空（网课/未排教室）→ 占位文案而不是空白。
      expect(entry.location, isEmpty);
      expect(entry.displayLocation, '地点未知');
      expect(entry.displayName, '自动控制原理-甲组');
      // 单周过滤：4-6,8-15 里只留奇数周。
      expect(entry.activeWeeks, [5, 9, 11, 13, 15]);
    });

    test('缺列 / 全空行不会崩也不会变成脏数据', () {
      const html =
          '<table id="dataList">'
          '<tr><td>1</td></tr>'
          '<tr><td>2</td><td>临班2</td><td>30</td></tr>'
          '<tr><td>3</td><td>临班3</td><td>30</td><td>C1</td><td>课程A</td></tr>'
          '</table>';
      final entries = NjustJwcService.parseTeacherScheduleHtml(html);

      // 只有序号的行是分页/装饰行，跳过；缺列的行照样保留。
      expect(entries.length, 2);
      expect(entries.first.className, '临班2');
      expect(entries.first.courseCode, isEmpty);
      expect(entries.last.courseName, '课程A');
      expect(entries.last.location, isEmpty);
    });

    test('没有 #dataList → 空结果，不抛异常', () {
      expect(
        NjustJwcService.parseTeacherScheduleHtml('<html></html>'),
        isEmpty,
      );
      expect(NjustJwcService.hasTeacherScheduleTable('<html></html>'), isFalse);
      expect(
        NjustJwcService.hasTeacherScheduleTable(
          '<table id="dataList"></table>',
        ),
        isTrue,
      );
    });

    test('分页文案「共N页 M条」', () {
      const html = '<body><div>共3页 128条&nbsp;当前第 1 页</div></body>';
      final pager = NjustJwcService.parseTeacherSchedulePager(html);
      expect(pager, isNotNull);
      expect(pager!.pages, 3);
      expect(pager.count, 128);
      // 找不到分页文案就当作没有分页信息，由调用方决定是否继续翻页。
      expect(
        NjustJwcService.parseTeacherSchedulePager('<body>没有分页</body>'),
        isNull,
      );
    });
  });

  group('按课程名的网格（#kbtable）', () {
    test('多门课多行 + 42 列定位 + 三种真实单元格形态', () {
      // 无筛选时表头是 43 列（课程 + 7 天 × 6 组），这条用例守回退路径。
      // 每行的 42 个数据列 = 7 天 × 6 个节次组；空格子为 &nbsp;。
      final html =
          '<table id="kbtable">'
          '<tr><th>课程</th><th>周一</th></tr>'
          '${_kbRow('装备防护技术', {
            0: _kbCell('临班212', '谌瑞宇(4-5,7-15周)', 'Ⅳ-C212'),
            7: _kbCell('临班1', '课程中心(6周)', ''),
          })}'
          '${_kbRow('建筑防火', {
            6: _kbCell('9231082601,9231082602', '章文杰(3-6,8-10周)', 'Ⅳ-A210'),
            41: _kbCell('临班3', '王小明(1-8周)', '江阴致真A101'),
          })}'
          '</table>';

      final entries = NjustJwcService.parseCourseLocationHtml(html);
      expect(entries.length, 4);

      final first = entries[0];
      expect(first.courseName, '装备防护技术');
      expect(first.classNames, ['临班212']);
      expect(first.teacher, '谌瑞宇');
      expect(first.weeksText, '4-5,7-15周');
      expect(first.location, 'Ⅳ-C212');
      // 第 0 列 → 周一（dayIndex 0）第一大节（1-3 节）。
      expect(first.dayIndex, 0);
      expect(first.sectionGroupIndex, 0);
      expect(first.startSection, 0);
      expect(first.sectionCount, 3);
      expect(first.activeWeeks, [4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15]);

      final online = entries[1];
      expect(online.courseName, '装备防护技术');
      expect(online.teacher, '课程中心');
      expect(online.hasLocation, isFalse);
      // 第 7 列 → 周二第二大节（4-5 节）。
      expect(online.dayIndex, 1);
      expect(online.sectionGroupIndex, 1);
      expect(online.startSection, 3);
      expect(online.sectionCount, 2);
      expect(online.activeWeeks, [6]);

      final combined = entries[2];
      expect(combined.courseName, '建筑防火');
      // 合班：班级为逗号分隔的多个班。
      expect(combined.classNames, ['9231082601', '9231082602']);
      expect(combined.teacher, '章文杰');
      expect(combined.location, 'Ⅳ-A210');
      // 第 6 列 → 周二第一大节。
      expect(combined.dayIndex, 1);
      expect(combined.sectionGroupIndex, 0);

      final last = entries[3];
      expect(last.courseName, '建筑防火');
      // 第 41 列 → 周日中午（第 14 节）。
      expect(last.dayIndex, 6);
      expect(last.sectionGroupIndex, 5);
      expect(last.startSection, 13);
      expect(last.sectionCount, 1);
      expect(last.timeText(const ['周一', '周二', '周三', '周四', '周五', '周六', '周日']),
          '周日 第 14 节');
    });

    test('只查一个大节：表头只有 7 列，不能按 42 列硬算', () {
      // 实测 `jc1=1&jc2=3` 的响应：课程 + 7 天 = 8 列，每列标签都是 010203。
      // 按 42 列硬算会把「星期四」读成「星期二」，时间全错位。
      final html =
          '<table id="kbtable">'
          '<tr><td>&nbsp;</td><td>星期一</td><td>星期二</td><td>星期三</td>'
          '<td>星期四</td><td>星期五</td><td>星期六</td><td>星期日</td></tr>'
          '<tr><td>课程\\节次</td>${'<td>010203</td>' * 7}</tr>'
          '${_kbRow('飞行器结构力学', {
            3: _kbCell('临班1', '李老师(1-8周)', 'Ⅳ-A101'),
          }, columnCount: 7)}'
          '</table>';

      final entries = NjustJwcService.parseCourseLocationHtml(html);
      expect(entries, hasLength(1));
      expect(entries.single.dayIndex, 3);
      expect(entries.single.sectionGroupIndex, 0);
      expect(
        entries.single.timeText(const ['周一', '周二', '周三', '周四', '周五', '周六', '周日']),
        '周四 第 1-3 节',
      );
    });

    test('查两个大节：14 个数据列按「天优先」定位', () {
      // 实测 `jc1=1&jc2=5`：周一 010203、周一 0405、周二 010203…共 14 列。
      final header = StringBuffer('<tr><td>课程\\节次</td>');
      for (var day = 0; day < 7; day++) {
        header.write('<td>010203</td><td>0405</td>');
      }
      header.write('</tr>');
      final html =
          '<table id="kbtable">'
          '<tr><td>&nbsp;</td>${'<td>星期</td>' * 7}</tr>'
          '$header'
          '${_kbRow('飞行控制器件原理', {
            7: _kbCell('9231083201', '李岩(5,7-12周)', 'Ⅳ-B409'),
          }, columnCount: 14)}'
          '</table>';

      final entries = NjustJwcService.parseCourseLocationHtml(html);
      expect(entries, hasLength(1));
      // 第 8 个数据列（索引 7）= 星期四 第二大节。
      expect(entries.single.dayIndex, 3);
      expect(entries.single.sectionGroupIndex, 1);
      expect(
        entries.single.timeText(const ['周一', '周二', '周三', '周四', '周五', '周六', '周日']),
        '周四 第 4-5 节',
      );
    });

    test('同一门课的多个格子都保留；空格子被跳过', () {
      final html =
          '<table id="kbtable"><tr><th>课程</th></tr>'
          '${_kbRow('课程设计', {
            0: _kbCell('临班1', '张老师(1-4周)', 'Ⅰ-101'),
            1: _kbCell('临班1', '张老师(1-4周)', 'Ⅰ-101'),
            2: '&nbsp;',
            3: _kbCell('临班1', '张老师(1-4周)', 'Ⅰ-101'),
          })}'
          '</table>';
      final entries = NjustJwcService.parseCourseLocationHtml(html);

      // 三个格子同名同期：按门数看是 1 门，但时段是 3 个。
      expect(entries.length, 3);
      expect(
        entries.map((entry) => entry.sectionGroupIndex).toList(),
        [0, 1, 3],
      );
    });

    test('表头行（没有 <nobr>）不计入；没有 #kbtable 返回空', () {
      const headlineRow =
          '<tr><td>010203</td><td>0405</td><td>0607</td></tr>';
      final html =
          '<table id="kbtable">$headlineRow'
          '${'</table>'}';
      expect(NjustJwcService.parseCourseLocationHtml(html), isEmpty);

      // 没有 #kbtable（页面改版 / 无匹配）同样是空结果,由上层按"没查到"展示。
      expect(NjustJwcService.parseCourseLocationHtml('<html></html>'), isEmpty);
    });

    test('教师与周次之间夹源码换行也不错位', () {
      const html =
          '<table id="kbtable">'
          '<tr><td><nobr>火灾科学导论</nobr></td>'
          '<td><div id=\'\' class="kbcontent1">临班212<br>谌瑞宇\n'
          '(4-5,7-15周)<br>\n'
          'Ⅳ-C212\n'
          '</div></td>'
          '</tr></table>';
      final entry = NjustJwcService.parseCourseLocationHtml(html).single;

      expect(entry.courseName, '火灾科学导论');
      expect(entry.classNames, ['临班212']);
      expect(entry.teacher, '谌瑞宇');
      expect(entry.weeksText, '4-5,7-15周');
      expect(entry.location, 'Ⅳ-C212');
    });
  });

  group('课程查询的筛选下拉（kbxx_kc）', () {
    test('解析 skyx / kkyx / zzdKcSX，丢弃占位项并按 value 去重', () {
      const html =
          '<body><form name="Form1"><table><tr><td>'
          '<select name="skyx">'
          '<option value=""></option>'
          '<option value="003">化学与化工学院</option>'
          '<option value="0VfOo4Byom">中法工程师学院 [065]</option>'
          '<option value="003">化学与化工学院（重复项）</option>'
          '</select>'
          '<select name="kkyx">'
          '<option value="020">学生工作处</option>'
          '<option value="DFRcaRP6iB">新生学院 [075]</option>'
          '</select>'
          '<select name="zzdKcSX">'
          '<option value=""></option>'
          '<option value="1">必修</option>'
          '<option value="4">公选</option>'
          '</select>'
          '</td></tr></table></form></body>';

      final options = NjustJwcService.parseCourseLocationFilterHtml(html);

      expect(options.teachingDepartments, const [
        CourseFilterOption(value: '003', label: '化学与化工学院'),
        CourseFilterOption(value: '0VfOo4Byom', label: '中法工程师学院 [065]'),
      ]);
      expect(
        options.offeringDepartments.map((item) => item.value),
        ['020', 'DFRcaRP6iB'],
      );
      expect(options.courseProperties.map((item) => item.value), ['1', '4']);
      // 院系 value 不全是数字：随机串必须原样保留，既不能转数字也不能排序，
      // 提交时写回去才有可能命中。
      expect(options.teachingDepartments.last.value, '0VfOo4Byom');
    });

    test('没有表单时是空快照；院系名里的空格实体不影响取值', () {
      expect(
        NjustJwcService.parseCourseLocationFilterHtml('<html></html>').isEmpty,
        isTrue,
      );
      // 被踢回登录页时同样没有下拉框：整体为空，由调用方决定怎么降级。
      expect(
        NjustJwcService.parseCourseLocationFilterHtml(
          '<html><body>authserver/login</body></html>',
        ).isEmpty,
        isTrue,
      );

      const html =
          '<select name="kkyx">'
          '<option value="011">理&nbsp;学&nbsp;院</option>'
          '</select>';
      expect(
        NjustJwcService.parseCourseLocationFilterHtml(
          html,
        ).offeringDepartments.single.label,
        '理 学 院',
      );
    });
  });

  group('开课时间编码与周次解析', () {
    test('各类编码形态', () {
      final slot = TeacherCourseEntry.parseTimeCode('5080910');
      expect(slot, isNotNull);
      expect(slot!.dayIndex, 4);
      expect(slot.startSection, 7);
      expect(slot.sectionCount, 3);

      expect(TeacherCourseEntry.parseTimeCode('2111213')!.dayIndex, 1);
      // 单节课程：601 → 周六第 1 节。
      expect(TeacherCourseEntry.parseTimeCode('601')!.dayIndex, 5);
      expect(TeacherCourseEntry.parseTimeCode('601')!.startSection, 0);
      expect(TeacherCourseEntry.parseTimeCode('601')!.sectionCount, 1);
      // 最后一节（中午班）。
      expect(TeacherCourseEntry.parseTimeCode('714')!.sectionCount, 1);
      expect(TeacherCourseEntry.parseTimeCode('714')!.startSection, 13);
    });

    test('认不出来的编码返回 null，而不是猜', () {
      expect(TeacherCourseEntry.parseTimeCode(''), isNull);
      expect(TeacherCourseEntry.parseTimeCode('5'), isNull);
      // 星期只能是 1-7。
      expect(TeacherCourseEntry.parseTimeCode('8080910'), isNull);
      expect(TeacherCourseEntry.parseTimeCode('0080910'), isNull);
      // 含非数字（教务若改回「星期五 8-10 节」）不猜。
      expect(TeacherCourseEntry.parseTimeCode('星期五0810'), isNull);
      // 位数不成对的也是异常数据。
      expect(TeacherCourseEntry.parseTimeCode('50809100'), isNull);
    });

    test('一行多个时段编码', () {
      final slots = TeacherCourseEntry.parseTimeCodes('5080910 2111213');
      expect(slots.length, 2);
      expect(slots.first.dayIndex, 4);
      expect(slots.last.dayIndex, 1);
    });

    test('周次：全周 / 单周 / 双周 / 未知', () {
      expect(
        TeacherCourseEntry.parseActiveWeeks(
          weeksText: '4-6,8-15',
          oddEvenText: '全周',
        ),
        [4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15],
      );
      expect(
        TeacherCourseEntry.parseActiveWeeks(
          weeksText: '1-6',
          oddEvenText: '双周',
        ),
        [2, 4, 6],
      );
      expect(
        TeacherCourseEntry.parseActiveWeeks(
          weeksText: '',
          oddEvenText: '全周',
        ),
        isEmpty,
      );
      expect(
        TeacherCourseEntry.parseActiveWeeks(
          weeksText: '未排周次',
          oddEvenText: '全周',
        ),
        isEmpty,
      );
    });

    test('课程名结果的周次段（含尾部的「周」）', () {
      expect(CourseLocationEntry.parseWeeks('4-5,7-15周'), [
        4,
        5,
        7,
        8,
        9,
        10,
        11,
        12,
        13,
        14,
        15,
      ]);
      expect(CourseLocationEntry.parseWeeks('6周'), [6]);
      expect(CourseLocationEntry.parseWeeks(''), isEmpty);
    });
  });
}

/// 课程网格里的一行：首列课程名，其后 42 个数据列。
String _kbRow(
  String courseName,
  Map<int, String> cells, {
  int columnCount = 42,
}) {
  final buffer = StringBuffer('<tr><td><nobr>$courseName</nobr></td>');
  for (var column = 0; column < columnCount; column++) {
    buffer.write('<td>${cells[column] ?? '&nbsp;'}</td>');
  }
  buffer.write('</tr>');
  return buffer.toString();
}

/// 命中格子的三种写法：单班 + 地点、合班、网课（无地点）。
String _kbCell(String classes, String teacherWithWeeks, String location) {
  return '<div id=\'\' class="kbcontent1">$classes<br>$teacherWithWeeks'
      '<br>$location</div>';
}
