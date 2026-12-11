import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/window_size.dart';
import 'package:njust_schedule/widgets/course_detail_side_panel.dart';

/// 课程详情的呈现形态与右侧面板。
///
/// 「底部弹层还是右侧滑出」这条判据一旦按本页宽度算就会把 840 判丢（本页宽度
/// 已经扣掉 80 宽的侧边导航），所以钉在窗口宽度档位上。
void main() {
  group('courseDetailPresentationFor', () {
    test('手机与竖着的平板走底部弹层', () {
      expect(
        courseDetailPresentationFor(WindowWidth.compact),
        CourseDetailPresentation.bottomSheet,
      );
      expect(
        courseDetailPresentationFor(WindowWidth.medium),
        CourseDetailPresentation.bottomSheet,
      );
    });

    test('840 起改右侧滑出', () {
      expect(
        courseDetailPresentationFor(WindowWidth.expanded),
        CourseDetailPresentation.sidePanel,
      );
      expect(
        courseDetailPresentationFor(WindowWidth.large),
        CourseDetailPresentation.sidePanel,
      );
    });

    test('侧栏宽度不会占满窗口', () {
      expect(kCourseDetailSidePanelWidth, 360);
      // 840 是开始用侧栏的最窄窗口，留一半以上给课表。
      expect(kCourseDetailSidePanelWidth, lessThan(840 / 2));
    });
  });

  group('showCourseDetailSidePanel', () {
    Widget host(VoidCallback onOpen) {
      return MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showCourseDetailSidePanel(
                  context,
                  builder: (context) => Container(
                    key: const Key('panel'),
                    color: const Color(0xFF00FF00),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('Esc 关闭面板', (tester) async {
      await tester.pumpWidget(host(() {}));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel')), findsNothing);
    });

    testWidgets('面板贴右侧、宽度 360、占满高度', (tester) async {
      await tester.pumpWidget(host(() {}));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      final panel = find.byKey(const Key('panel'));
      expect(panel, findsOneWidget);

      final screen = tester.getSize(find.byType(MaterialApp));
      final rect = tester.getRect(panel);
      expect(rect.width, kCourseDetailSidePanelWidth);
      expect(rect.right, screen.width);
      expect(rect.height, screen.height);
    });

    testWidgets('点空白处关闭', (tester) async {
      await tester.pumpWidget(host(() {}));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel')), findsOneWidget);

      await tester.tapAt(const Offset(20, 300));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel')), findsNothing);
    });

    testWidgets('面板内 pop 也能关掉', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showCourseDetailSidePanel(
                    context,
                    builder: (inner) => Center(
                      child: TextButton(
                        onPressed: () => Navigator.of(inner).pop(),
                        child: const Text('关闭'),
                      ),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('关闭'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('关闭'), findsNothing);
    });
  });
}
