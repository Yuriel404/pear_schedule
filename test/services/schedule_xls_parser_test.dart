import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/schedule_xls_models.dart';
import 'package:njust_schedule/services/schedule_xls_parser.dart';

/// 打印导出（xskb_print.do）xls 解析的回归基件。
///
/// 两份 .xls 是 2026-11-04 从教务系统导出的真实响应（李赛 2026-2027-1 学期），
/// 分别是 `zc=11`（第 11 周）与 `zc=空`（全学期）两个版本：
/// - `schedule_2026-2027-1_zc11.xls`：关键点在 (6,3)——周三第四大节的
///   「航天火工品技术 11[单周] Ⅳ-C206」是教务处的单周调课，页面网格 21 周
///   都没有这条，只有打印导出里有；
/// - `schedule_2026-2027-1_all.xls`：全学期版本，比 zc=11 版**多**出
///   (7,3)（第五大节·周四）的两段课（第 8、9 周的聚合物）——说明 zc 对
///   导出的格子取舍是生效的（指定周次时，该周没课的格子会被整格隐藏），
///   因此同步必须拉 zc=空 的一份，不能用指定周次的。
void main() {
  late Uint8List zc11Bytes;
  late Uint8List allBytes;

  setUpAll(() {
    zc11Bytes = File(
      'test/fixtures/schedule_2026-2027-1_zc11.xls',
    ).readAsBytesSync();
    allBytes = File(
      'test/fixtures/schedule_2026-2027-1_all.xls',
    ).readAsBytesSync();
  });

  group('回归基件 A（zc=11，含单周调课）', () {
    late final XlsScheduleData parsed;
    setUpAll(() => parsed = parseScheduleXls(zc11Bytes));

    test('硬断言 1：单周调课块被正确解析（网格里没有的那格）', () {
      final moved = parsed.lessons
          .where(
            (lesson) =>
                lesson.courseName.contains('航天火工品技术') &&
                lesson.dayIndex == 2,
          )
          .toList();
      expect(moved, hasLength(1));
      expect(moved.first.weekRaw, '11[单周]');
      // 是「仅第 11 周」，不是所有单周。
      expect(moved.first.weeks, [11]);
      expect(moved.first.classroom, 'Ⅳ-C206');
      expect(moved.first.teacher, '吴立志(副研究员)');
      // 第四大节·星期三 → dayIndex=2、大节 3（08-10 小节）。
      expect(moved.first.bigSectionIndex, 3);
      expect(moved.first.startSection, 7);
      expect(moved.first.sectionCount, 3);
    });

    test('硬断言 2：6 个正常排课块 + 2 条集中实践', () {
      expect(parsed.lessons, hasLength(6));
      expect(parsed.practices, hasLength(2));
    });

    test('其余课块的周次与教室', () {
      // 周一第一大节：5-6,8-12[周] → {5,6,8,9,10,11,12}
      final monday = _find(parsed.lessons, '航天火工品技术', day: 0, section: 0);
      expect(monday.weeks, [5, 6, 8, 9, 10, 11, 12]);
      expect(monday.classroom, 'Ⅳ-C102');

      // 周四第三大节：5,7-12[周] → {5,7,8,9,10,11,12}
      final thursday = _find(parsed.lessons, '航天火工品技术', day: 3, section: 2);
      expect(thursday.weeks, [5, 7, 8, 9, 10, 11, 12]);
      expect(thursday.classroom, 'Ⅳ-C102');

      // 周五第二大节：7-13[周]
      final friday = _find(parsed.lessons, '聚合物合成原理与工艺学', day: 4, section: 1);
      expect(friday.weeks, [7, 8, 9, 10, 11, 12, 13]);
      expect(friday.classroom, 'Ⅳ-B409');

      // 周四第五大节：4-5,7-15[周]
      final tourism = _find(parsed.lessons, '中外旅游知识', day: 3, section: 4);
      expect(tourism.weeks, [4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15]);
      expect(tourism.classroom, 'Ⅳ-A203');
    });

    test('硬断言 3：实践课的周次、学时、教师、学号', () {
      final names = parsed.practices.map((practice) => practice.name).toList();
      expect(names, containsAll(<String>['高分子成型综合实验', '高分子工艺设计']));

      final lab = parsed.practices.firstWhere(
        (practice) => practice.name == '高分子成型综合实验',
      );
      expect(lab.weeks, [3, 4]);
      expect(lab.hours, 50);
      expect(lab.teacher, '应宗荣');
      expect(lab.studentId, '9231031301');

      final design = parsed.practices.firstWhere(
        (practice) => practice.name == '高分子工艺设计',
      );
      expect(design.weeks, [1, 2]);
      expect(design.hours, 50);
    });

    test('教师名后的空职称括号被清理', () {
      final polymer = parsed.lessons
          .firstWhere((lesson) => lesson.courseName == '聚合物合成原理与工艺学');
      expect(polymer.teacher, '赵梓含');
      // 带职称的保持原样。
      final space = parsed.lessons
          .firstWhere((lesson) => lesson.courseName == '航天火工品技术');
      expect(space.teacher, '吴立志(副研究员)');
    });

    test('学期行原文可读出学期', () {
      expect(parsed.rawSemesterLine, contains('2026-2027-1'));
    });
  });

  group('回归基件 B（zc=空，全学期，同步主拉取用这份）', () {
    late final XlsScheduleData parsed;
    setUpAll(() => parsed = parseScheduleXls(allBytes));

    test('硬断言 4：单周调课块与基件 A 一致', () {
      final moved = parsed.lessons
          .where(
            (lesson) =>
                lesson.dayIndex == 2 && lesson.bigSectionIndex == 3,
          )
          .toList();
      expect(moved, hasLength(1));
      expect(moved.first.courseName, contains('航天火工品技术'));
      expect(moved.first.weeks, [11]);
      expect(moved.first.classroom, 'Ⅳ-C206');
    });

    test('比 zc=11 版多出第五大节·周三的两段课（第 8、9 周聚合物）', () {
      final extra = parsed.lessons
          .where(
            (lesson) =>
                lesson.dayIndex == 2 && lesson.bigSectionIndex == 4,
          )
          .toList();
      expect(extra, hasLength(2));
      // 单元格内第 9 周段在前、第 8 周段在后，顺序保持原文。
      expect(extra[0].weeks, [9]);
      expect(extra[1].weeks, [8]);
      for (final lesson in extra) {
        expect(lesson.courseName, '聚合物合成原理与工艺学');
        expect(lesson.classroom, 'Ⅳ-B409');
        expect(lesson.teacher, '赵梓含');
      }
    });

    test('总块数 = 基件 A 的 6 块 + 2 块', () {
      expect(parsed.lessons, hasLength(8));
      expect(parsed.practices, hasLength(2));
    });
  });

  group('周次展开', () {
    test('文档里的三种写法', () {
      expect(expandWeekExpression('5-6,8-12[周]'), [5, 6, 8, 9, 10, 11, 12]);
      expect(expandWeekExpression('5,7-12[周]'), [5, 7, 8, 9, 10, 11, 12]);
      expect(
        expandWeekExpression('4-5,7-15[周]'),
        [4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15],
      );
    });

    test('单双周作用于展开后的集合，不是奇偶区间', () {
      expect(expandWeekExpression('11[单周]'), [11]);
      expect(expandWeekExpression('1-15[单周]'), [1, 3, 5, 7, 9, 11, 13, 15]);
      expect(expandWeekExpression('1-15[双周]'), [2, 4, 6, 8, 10, 12, 14]);
      expect(expandWeekExpression('1-16双'), [2, 4, 6, 8, 10, 12, 14, 16]);
    });

    test('裸数字与区间、异常输入', () {
      expect(expandWeekExpression('9[周]'), [9]);
      expect(expandWeekExpression('3-4'), [3, 4]);
      expect(expandWeekExpression('全周'), isEmpty);
      expect(expandWeekExpression(''), isEmpty);
    });
  });

  group('异常输入兜底（触发网格 fallback 的场景）', () {
    test('会话失效时教务返回登录页 HTML，不是 xls', () {
      const html = '''
<html><head><title>统一身份认证</title></head>
<body><form>请先登录系统 pwdEncryptSalt</form></body></html>
''';
      expect(
        () => parseScheduleXls(Uint8List.fromList(html.codeUnits)),
        throwsFormatException,
      );
    });

    test('空响应', () {
      expect(() => parseScheduleXls(Uint8List(0)), throwsFormatException);
    });

    test('魔数对但内容损坏的 xls', () {
      final bytes = Uint8List.fromList(<int>[
        0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1,
        ...List.filled(512, 0),
      ]);
      expect(() => parseScheduleXls(bytes), throwsFormatException);
    });
  });
}

/// 按课程名 + 位置精确取块；找不到或有多块时给出全部候选，方便定位。
XlsScheduleLesson _find(
  List<XlsScheduleLesson> lessons,
  String courseName, {
  required int day,
  required int section,
}) {
  final candidates = lessons
      .where((lesson) => lesson.courseName == courseName)
      .toList();
  final matches = candidates
      .where(
        (lesson) =>
            lesson.dayIndex == day && lesson.bigSectionIndex == section,
      )
      .toList();
  expect(
    matches,
    hasLength(1),
    reason: '课程「$courseName」在 day=$day section=$section 的候选: $candidates',
  );
  return matches.first;
}
