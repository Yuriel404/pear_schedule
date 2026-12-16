import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/widgets/exam_editor_dialog.dart';

/// 自建考试编辑页的交互：名称必填、日期时间走选择器、旧格式给出提示但不拦。
void main() {
  /// 打开编辑页，返回值通过闭包在测试末尾读取（show 的 Future 在页面关闭前不返回）。
  Future<void> open(
    WidgetTester tester, {
    ExamEntry? initial,
    required void Function(ExamEntry?) onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                onResult(
                  await ExamEditorDialog.show(context, initial: initial),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('名称为空时不关闭并给提示', (tester) async {
    ExamEntry? saved;
    await open(tester, onResult: (value) => saved = value);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('考试名称不能为空'), findsOneWidget);
    expect(find.text('新增考试'), findsOneWidget, reason: '编辑页应仍然在');
    expect(saved, isNull);
  });

  testWidgets('只填名称时按当天日期保存，不带时间', (tester) async {
    ExamEntry? saved;
    await open(tester, onResult: (value) => saved = value);

    await tester.enterText(find.byType(TextField).first, '某竞赛');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.courseName, '某竞赛');
    // 只记日期：形如 2026-11-21，不需要用户再猜格式。
    expect(saved!.examTime, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    // 没有时间也不该触发解析：当天整天都算「未来」。
    final range = saved!.timeRange;
    expect(range, isNotNull);
    expect(range!.end.hour, 23);
  });

  testWidgets('日期与时间都用选择器，选完时间自动带出结束时间', (tester) async {
    ExamEntry? saved;
    await open(tester, onResult: (value) => saved = value);

    await tester.enterText(find.byType(TextField).first, '高等数学补考');

    // 日期选择器：点「考试日期」这一行，确认按钮关闭后日期行仍在。
    await tester.tap(find.byKey(const ValueKey('exam_editor_date')));
    await tester.pumpAndSettle();
    expect(find.text('选择考试日期'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    // 时间选择器：点「开始时间」，直接确认默认的 09:00。
    await tester.tap(find.byKey(const ValueKey('exam_editor_start')));
    await tester.pumpAndSettle();
    expect(find.text('选择开始时间'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    // 结束时间自动补成 11:00，免掉一次多余的点选。
    expect(find.text('09:00'), findsWidgets);
    expect(find.text('11:00'), findsWidgets);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.examTime, contains(' 09:00~11:00'));
    expect(saved!.timeRange, isNotNull);
    expect(saved!.timeRange!.start.hour, 9);
    expect(saved!.timeRange!.end.hour, 11);
  });

  testWidgets('窄屏且键盘弹出时页面不位移', (tester) async {
    // 320×568 @3x，键盘占 300dp：这是「字段被盖住」最容易复现的尺寸。
    tester.view.physicalSize = const Size(960, 1704);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await open(tester, onResult: (_) {});

    final titleBefore = tester.getTopLeft(find.text('新增考试'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // 保存按钮在顶栏：键盘再高也点得到。
    expect(find.text('保存'), findsOneWidget);
    // 键盘只压短 body，页面本身不许跟着走——这是这次改动要守住的点。
    expect(
      tester.getTopLeft(find.text('新增考试')),
      titleBefore,
      reason: '键盘弹出时页面容器不应位移',
    );
  });

  testWidgets('改过没保存时返回会先确认', (tester) async {
    ExamEntry? saved;
    await open(tester, onResult: (value) => saved = value);

    await tester.enterText(find.byType(TextField).first, '某竞赛');
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    // 选「继续编辑」应留在页面上，输入的内容不能丢。
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('新增考试'), findsOneWidget);
    expect(find.text('某竞赛'), findsOneWidget);
    expect(saved, isNull);
  });

  testWidgets('没改过时返回直接关闭，不弹确认', (tester) async {
    ExamEntry? saved;
    await open(tester, onResult: (value) => saved = value);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('放弃未保存的修改？'), findsNothing);
    expect(find.text('新增考试'), findsNothing);
    expect(saved, isNull, reason: '取消不该返回任何数据');
  });

  testWidgets('结束时间早于开始时间时立刻报错，且保存被拦住', (tester) async {
    ExamEntry? saved;
    await open(tester, onResult: (value) => saved = value);
    await tester.enterText(find.byType(TextField).first, '某竞赛');

    // 先设开始 09:00：结束自动补成 11:00。
    await tester.tap(find.byKey(const ValueKey('exam_editor_start')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('11:00'), findsWidgets);

    // 把结束改到 08:00：切到键盘输入模式，小时/分钟各敲一次。
    await tester.tap(find.byKey(const ValueKey('exam_editor_end')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final pickerFields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(pickerFields.at(0), '08');
    await tester.enterText(pickerFields.at(1), '00');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    // 没点保存，错误就已经出来了——不能等到提交才说。
    expect(find.text('结束时间要晚于开始时间'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, isNull, reason: '非法时间不允许保存');
    expect(find.text('新增考试'), findsOneWidget, reason: '应留在编辑页');
  });

  testWidgets('旧存档里无法识别的时间给出提示但仍可保存', (tester) async {
    ExamEntry? saved;
    await open(
      tester,
      initial: const ExamEntry(
        semester: '',
        courseCode: '',
        courseName: '某竞赛',
        examTime: '下周三下午',
        examRoom: '',
        seatNumber: '',
        id: 'custom-1',
        isCustom: true,
      ),
      onResult: (value) => saved = value,
    );

    expect(find.textContaining('无法识别'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    // 保存后按选择器的日期改写，旧的自由文本不会继续留着一个永不提醒的值。
    expect(saved!.examTime, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    expect(saved!.id, 'custom-1', reason: '编辑应保留原有 id');
  });

  testWidgets('教务考试：编辑前回填当前展示值，保存只写覆盖值', (tester) async {
    ExamEntry? saved;
    const initial = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等数学',
      examTime: '2026-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
      overrideExamRoom: 'B202',
      note: '带计算器',
    );
    await open(tester, initial: initial, onResult: (value) => saved = value);

    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.at(0)).readOnly, isTrue);
    expect(tester.widget<TextField>(fields.at(0)).controller?.text, '高等数学');
    expect(tester.widget<TextField>(fields.at(1)).controller?.text, 'B202');
    expect(tester.widget<TextField>(fields.at(2)).controller?.text, '1');
    expect(tester.widget<TextField>(fields.at(3)).controller?.text, '带计算器');

    await tester.enterText(fields.at(1), 'C303');
    await tester.enterText(fields.at(3), '考场改到三楼');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.courseName, '高等数学');
    expect(saved!.examRoom, 'A101', reason: '教务原值不能被覆盖');
    expect(saved!.overrideExamRoom, 'C303');
    expect(saved!.overrideSeatNumber, isNull);
    expect(saved!.note, '考场改到三楼');
  });

  testWidgets('教务考试：改回教务值会清掉对应覆盖值，其他覆盖保留', (tester) async {
    ExamEntry? saved;
    const initial = ExamEntry(
      semester: '2026-2027-1',
      courseCode: 'A001',
      courseName: '高等数学',
      examTime: '2026-12-28 14:00~16:00',
      examRoom: 'A101',
      seatNumber: '1',
      overrideExamRoom: 'B202',
      overrideSeatNumber: '9',
    );
    await open(tester, initial: initial, onResult: (value) => saved = value);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), 'A101');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.overrideExamRoom, isNull, reason: '改回教务值就不再需要覆盖');
    expect(saved!.overrideSeatNumber, '9', reason: '没改的覆盖应保留');
    expect(saved!.displayExamRoom, 'A101');
    expect(saved!.displaySeatNumber, '9');
  });
}
