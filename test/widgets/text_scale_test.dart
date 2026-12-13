import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_dialog.dart';
import 'package:njust_schedule/widgets/app_empty_state.dart';
import 'package:njust_schedule/widgets/app_section_card.dart';

/// 文本缩放冒烟：系统字体调到 200% 时，共享组件不能溢出。
///
/// 之前只有应用中心一条「窄屏 + 大字号」用例，卡片/弹窗/空态没有覆盖；
/// 这里用最小的壳把最容易溢出的三块补上。
void main() {
  Widget _scaled(Widget child) => MaterialApp(
    home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  testWidgets('AppSectionCard 在 200% 字号下不溢出', (tester) async {
    await tester.pumpWidget(
      _scaled(
        const AppSectionCard(
          title: '课程与成绩',
          description: '同步教务课表、成绩与考试安排，支持手动刷新。',
          trailing: Text('3 项'),
          child: Text('正文内容'),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppEmptyState 在 200% 字号下不溢出', (tester) async {
    await tester.pumpWidget(
      _scaled(
        const AppEmptyState(
          icon: Icons.inbox_outlined,
          title: '暂无数据',
          message: '登录教务系统后，这里会显示本学期课表与成绩。',
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppDialog 在 200% 字号下按钮堆叠且不溢出', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showAppDialog<void>(
                    context: context,
                    title: '删除这门课？',
                    content: const Text('删除后无法恢复，课表与成绩里的记录会一起移除。'),
                    actions: [
                      AppDialogAction(
                        label: '取消',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      AppDialogAction(
                        label: '删除',
                        variant: AppDialogActionVariant.destructive,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
