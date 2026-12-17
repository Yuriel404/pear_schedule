import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/jwc_notice_content.dart';
import 'package:njust_schedule/widgets/jwc_notice_table_view.dart';

void main() {
  testWidgets('普通表格与合并单元格表格都能原生渲染', (tester) async {
    final plain = JwcNoticeTable.fromRows([
      const JwcNoticeTableRow([
        JwcNoticeTableCell(text: '序号', header: true),
        JwcNoticeTableCell(text: '学院', header: true),
      ]),
      const JwcNoticeTableRow([
        JwcNoticeTableCell(text: '1'),
        JwcNoticeTableCell(text: '机械工程学院'),
      ]),
    ]);
    final merged = JwcNoticeTable.fromRows([
      const JwcNoticeTableRow([
        JwcNoticeTableCell(text: '合并标题', colspan: 2, header: true),
      ]),
      const JwcNoticeTableRow([
        JwcNoticeTableCell(text: '左侧'),
        JwcNoticeTableCell(text: '右侧内容'),
      ]),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                JwcNoticeTableView(table: plain),
                JwcNoticeTableView(table: merged),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('序号'), findsOneWidget);
    expect(find.text('学院'), findsOneWidget);
    expect(find.text('机械工程学院'), findsOneWidget);
    expect(find.text('合并标题'), findsOneWidget);
    expect(find.text('左侧'), findsOneWidget);
    expect(find.text('右侧内容'), findsOneWidget);
  });
}
