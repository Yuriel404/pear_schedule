import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/cet_ticket_guide_dialog.dart';

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String _result = 'none';

  void _openDialog(BuildContext context) async {
    final open = await showCetTicketGuideDialog(context);
    if (mounted) setState(() => _result = open ? 'open' : 'cancel');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton(
                  onPressed: () => _openDialog(context),
                  child: const Text('打印准考证'),
                ),
                Text(_result),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(const _Host());
  await tester.tap(find.text('打印准考证'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('导览展示官方停用说明与完整五步流程', (tester) async {
    await _open(tester);

    expect(find.text('四六级准考证打印'), findsOneWidget);
    expect(find.textContaining('官方已停用'), findsOneWidget);
    expect(find.text('在报名网站首页点击「进入报名」'), findsOneWidget);
    expect(find.text('选择报考省份，输入身份证号与登录密码'), findsOneWidget);
    expect(find.text('点击「登录」进入报名系统'), findsOneWidget);
    expect(
      find.text('尚未报名：完成报名；已报名：点击「查看报名信息」'),
      findsOneWidget,
    );
    expect(find.text('在报名信息页点击「打印」按钮，下载并打印准考证'), findsOneWidget);
    expect(find.text('打开报名网站'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
  });

  testWidgets('取消返回 false，打开报名网站返回 true', (tester) async {
    await _open(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('cancel'), findsOneWidget);

    await tester.tap(find.text('打印准考证'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开报名网站'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });
}
