import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/services/pe_course_location.dart';
import 'package:njust_schedule/widgets/detail_row.dart';
import 'package:njust_schedule/widgets/pe_course_location_note.dart';

CourseBlockData _course({required String title}) {
  return CourseBlockData(
    title: title,
    location: '江阴运动场东跑道',
    teacher: '张老师',
    dayIndex: 0,
    startSection: 0,
    sectionCount: 2,
    color: const Color(0xFF9A8AE6),
    activeWeeks: const [1],
  );
}

Widget _host(Widget child) {
  return MaterialApp(
    home: Scaffold(body: SizedBox(width: 320, child: child)),
  );
}

void main() {
  testWidgets('体育课地点下方显示完整说明，地点原文保持不变', (tester) async {
    await tester.pumpWidget(
      _host(
        DetailRow(
          label: '上课地点',
          value: '江阴运动场东跑道',
          note: PeCourseLocationNote(course: _course(title: '体育（Ⅲ）-羽毛球')),
        ),
      ),
    );
    expect(find.text('江阴运动场东跑道'), findsOneWidget);
    expect(find.text(peCourseLocationNotice), findsOneWidget);
    expect(find.byIcon(Icons.help_outline_rounded), findsOneWidget);
  });

  testWidgets('非体育课不出现地点说明，也不多占空间', (tester) async {
    await tester.pumpWidget(
      _host(
        DetailRow(
          label: '上课地点',
          value: 'Ⅳ-A101',
          note: PeCourseLocationNote(course: _course(title: '高等数学')),
        ),
      ),
    );
    expect(find.text('Ⅳ-A101'), findsOneWidget);
    expect(find.text(peCourseLocationNotice), findsNothing);
    expect(find.byIcon(Icons.help_outline_rounded), findsNothing);
  });
}
