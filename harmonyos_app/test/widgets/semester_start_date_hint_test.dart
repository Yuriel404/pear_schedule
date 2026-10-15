import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/semester_start_date_hint.dart';

Widget _host() {
  return MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: FilledButton(
          onPressed: () => showSemesterStartRuleDialog(context),
          child: const Text('查看规则'),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('规则提醒把两段学期规则与小学期说明都展示出来', (tester) async {
    await tester.pumpWidget(_host());
    await tester.tap(find.text('查看规则'));
    await tester.pumpAndSettle();

    expect(find.textContaining('请去校历查看开学日期。具体规则如下：'), findsOneWidget);
    expect(find.textContaining('第1学期'), findsOneWidget);
    expect(find.textContaining('开始日期为暑假后的第一个星期一'), findsOneWidget);
    expect(find.textContaining('第2学期'), findsOneWidget);
    expect(find.textContaining('开始日期为寒假后的第一个星期一'), findsOneWidget);
    expect(find.textContaining('如有小学期，日期可能有所变动'), findsOneWidget);
    expect(find.text('我知道了'), findsOneWidget);
  });

  test('整份文案也提供纯文本版本，便于放进提示条', () {
    expect(semesterStartRuleReminder, contains('请去校历查看开学日期。具体规则如下：'));
    expect(semesterStartRuleReminder, contains('第1学期：开始日期为暑假后的第一个星期一'));
    expect(semesterStartRuleReminder, contains('第2学期：开始日期为寒假后的第一个星期一'));
    expect(semesterStartRuleReminder, contains('请用户自行测试确认'));
    expect(semesterStartRuleBrief, contains('第1学期为暑假后的第一个星期一'));
  });

  testWidgets('自动提醒同一会话只弹一次', (tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            captured = context;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );

    // 不 await：这个 future 要等弹窗关闭才返回。
    final first = remindSemesterStartRule(captured);
    await tester.pumpAndSettle();
    expect(find.textContaining('请去校历查看开学日期'), findsOneWidget);

    Navigator.of(captured).pop(); // 关闭弹窗
    await tester.pumpAndSettle();
    expect(await first, isTrue);

    final second = await remindSemesterStartRule(captured);
    await tester.pumpAndSettle();
    expect(second, isFalse);
    expect(find.textContaining('请去校历查看开学日期'), findsNothing);
  });
}
