import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/zxzx_consult.dart';
import 'package:njust_schedule/views/zxzx_consult_page.dart';

void main() {
  testWidgets('咨询浏览元信息行允许长部门名折行且不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final item = ZxzxConsultItem.fromJson({
      'WID': 'test',
      'ZXBT': '测试咨询',
      'ZXQMC': '计算机科学与工程学院智能科学与技术系联合培养办公室',
      'ZT': '等待相关部门处理',
      'TWSJ': '2026-11-16 09:30:00',
    });

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                child: ConsultMetaHeader(item: item, compact: false),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(item.displayTime), findsOneWidget);
  });

  testWidgets('长学院名不会把时间挤成省略号', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final item = ZxzxConsultItem.fromJson({
      'WID': 'test',
      'ZXBT': '测试咨询',
      'ZXQMC': '计算机科学与工程学院智能科学与技术系联合培养办公室',
      'ZT': '已回复',
      'TWSJ': '2026-11-16 09:30:00',
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 260, child: ConsultMetaHeader(item: item)),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);

    // 时间必须完整显示：以前给它 Flexible(flex: 2) + ellipsis，
    // 长学院名一挤就只剩「2026/11/1…」。
    expect(item.displayTime, '2026/11/16 09:30');
    final time = tester.widget<Text>(find.text(item.displayTime));
    expect(time.softWrap, isFalse);
    expect(time.overflow, isNot(TextOverflow.ellipsis));

    // 时间整体不越出元信息行的右边界（空间不够时等比缩小，而不是溢出/裁剪）。
    final rowRect = tester.getRect(find.byType(ConsultMetaHeader));
    final timeRect = tester.getRect(find.byType(FittedBox));
    expect(timeRect.right, lessThanOrEqualTo(rowRect.right + 0.5));
    // 时间贴住右边界，状态徽标与时间之间不再空出一段弹性槽位。
    expect(timeRect.right, closeTo(rowRect.right, 0.5));
    expect(timeRect.width, greaterThan(0));
  });
}
