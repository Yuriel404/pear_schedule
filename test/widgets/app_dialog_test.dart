import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/app_dialog.dart';

/// 把「打开弹窗」的按钮放进页面，方便测试里点一下再断言弹窗内容。
Widget _host({
  required void Function(BuildContext context) onOpen,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => onOpen(context),
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(
  WidgetTester tester, {
  required void Function(BuildContext context) onOpen,
}) async {
  await tester.pumpWidget(_host(onOpen: onOpen));
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('渲染标题、内容与操作按钮', (tester) async {
    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '清除缓存？',
        content: const Text('清除后可随时重新下载。'),
        actions: [
          AppDialogAction(label: '取消', onPressed: () {}),
          AppDialogAction(
            label: '清除',
            variant: AppDialogActionVariant.destructive,
            onPressed: () {},
          ),
        ],
      ),
    );

    expect(find.text('清除缓存？'), findsOneWidget);
    expect(find.text('清除后可随时重新下载。'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('清除'), findsOneWidget);
  });

  testWidgets('操作按钮的返回值能被 await 到', (tester) async {
    bool? result;
    await _open(
      tester,
      onOpen: (context) async {
        result = await showAppDialog<bool>(
          context: context,
          title: '标题',
          content: const Text('内容'),
          actions: [
            AppDialogAction(
              label: '取消',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            AppDialogAction(
              label: '确定',
              variant: AppDialogActionVariant.primary,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        );
      },
    );

    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('barrierDismissible 为 false 时点遮罩不关闭', (tester) async {
    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '必须选择',
        content: const Text('内容'),
        actions: [AppDialogAction(label: '知道了', onPressed: () {})],
      ),
    );

    // 左上角一定在弹窗之外。
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('必须选择'), findsOneWidget);
  });

  testWidgets('barrierDismissible 为 true 时点遮罩会关闭', (tester) async {
    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '可关闭',
        content: const Text('内容'),
        barrierDismissible: true,
        actions: [AppDialogAction(label: '知道了', onPressed: () {})],
      ),
    );

    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('可关闭'), findsNothing);
  });

  testWidgets('onPressed 为 null 的按钮处于禁用态且点不动', (tester) async {
    var tapped = false;
    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '标题',
        content: const Text('内容'),
        actions: [
          const AppDialogAction(label: '不可用', onPressed: null),
          AppDialogAction(
            label: '可用',
            onPressed: () => tapped = true,
          ),
        ],
      ),
    );

    await tester.tap(find.text('不可用'));
    await tester.pumpAndSettle();
    expect(tapped, isFalse);

    await tester.tap(find.text('可用'));
    expect(tapped, isTrue);
  });

  testWidgets('右上角关闭按钮会关闭弹窗', (tester) async {
    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '带关闭按钮',
        content: const Text('内容'),
        showCloseButton: true,
        actions: [AppDialogAction(label: '知道了', onPressed: () {})],
      ),
    );

    expect(find.byTooltip('关闭'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('带关闭按钮'), findsNothing);
  });

  testWidgets('窄屏下操作按钮纵向堆叠，且主操作在最下方', (tester) async {
    // 300dp 宽：弹窗可用宽度远小于 320dp，应切换到堆叠布局。
    tester.view.physicalSize = const Size(300, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '标题',
        content: const Text('内容'),
        actions: [
          AppDialogAction(label: '取消', onPressed: () {}),
          AppDialogAction(
            label: '确定',
            variant: AppDialogActionVariant.primary,
            onPressed: () {},
          ),
        ],
      ),
    );

    final cancel = tester.getRect(find.text('取消'));
    final confirm = tester.getRect(find.text('确定'));
    // 堆叠：两个按钮的纵向位置不同（横排时它们会并排、顶端几乎一致）。
    expect((confirm.center.dy - cancel.center.dy).abs(), greaterThan(8));
    // 主操作在下方。
    expect(confirm.center.dy, greaterThan(cancel.center.dy));
  });

  testWidgets('有图标时渲染图标', (tester) async {
    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '标题',
        content: const Text('内容'),
        icon: Icons.warning_amber_rounded,
        actions: [AppDialogAction(label: '知道了', onPressed: () {})],
      ),
    );

    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('输入法弹出时弹窗上移，输入框与操作按钮都不被遮挡', (tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await _open(
      tester,
      onOpen: (context) => showAppDialog<void>(
        context: context,
        title: '创建房间',
        content: const TextField(
          key: ValueKey('dialog-test-input'),
          autofocus: true,
          decoration: InputDecoration(labelText: '访问密码'),
        ),
        actions: [
          AppDialogAction(label: '取消', onPressed: () {}),
          AppDialogAction(
            label: '创建',
            variant: AppDialogActionVariant.primary,
            onPressed: () {},
          ),
        ],
      ),
    );

    // 360×640 逻辑像素，键盘占 300dp，键盘顶边在 y=340。
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('dialog-test-input'))).dy,
      lessThanOrEqualTo(340),
    );
    expect(
      tester.getBottomLeft(find.widgetWithText(FilledButton, '创建')).dy,
      lessThanOrEqualTo(340),
    );
  });
}
