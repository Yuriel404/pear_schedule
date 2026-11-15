import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_outline.dart';
import 'package:njust_schedule/services/course_outline_service.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/official_course_outline_service.dart';
import 'package:njust_schedule/views/course_outline_page.dart';

class _FakeMirrorService extends CourseOutlineService {
  _FakeMirrorService() : super(baseUrl: 'https://mirror.test');

  int calls = 0;

  @override
  Future<CourseOutlineData> fetch(String rawCode) async {
    calls++;
    return _course(rawCode, intro: '镜像课程简介');
  }
}

class _FakeOfficialService extends OfficialCourseOutlineService {
  _FakeOfficialService() : super(NjustJwcService());

  int calls = 0;

  @override
  Future<CourseOutlineData?> fetch(CourseOutlineData mirror) async {
    calls++;
    return _course(mirror.code, intro: '官方课程简介', official: true);
  }
}

CourseOutlineData _course(
  String code, {
  required String intro,
  bool official = false,
}) {
  return CourseOutlineData.fromJson({
    'code': code,
    'name': '测试课程',
    'outline': {'intro': intro},
    if (official) 'source': 'https://bkjw.njust.edu.cn/kcdgView?jx02id=test',
  });
}

void main() {
  testWidgets('自动数据源优先官方，切到镜像后展示镜像内容', (tester) async {
    final mirror = _FakeMirrorService();
    final official = _FakeOfficialService();
    await tester.pumpWidget(
      MaterialApp(
        home: CourseOutlinePage(
          courseCode: '10063001',
          service: mirror,
          officialService: official,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(official.calls, 1);
    expect(find.text('官方课程简介'), findsOneWidget);

    await tester.tap(find.text('镜像'));
    await tester.pumpAndSettle();

    expect(find.text('镜像课程简介'), findsOneWidget);
    expect(official.calls, 1);
  });

  testWidgets('初始选择镜像时不请求官方页面', (tester) async {
    final mirror = _FakeMirrorService();
    final official = _FakeOfficialService();
    await tester.pumpWidget(
      MaterialApp(
        home: CourseOutlinePage(
          courseCode: '10063001',
          service: mirror,
          officialService: official,
          initialDataSource: CourseOutlineDataSource.mirror,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('镜像课程简介'), findsOneWidget);
    expect(official.calls, 0);
  });
}
