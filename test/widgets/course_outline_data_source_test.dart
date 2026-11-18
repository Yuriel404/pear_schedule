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

class _MissingOfficialService extends OfficialCourseOutlineService {
  _MissingOfficialService() : super(NjustJwcService());

  int calls = 0;

  @override
  Future<CourseOutlineData?> fetch(CourseOutlineData mirror) async {
    calls++;
    return null;
  }
}

/// 镜像里有这门课、但还没有正文（官方新录入、镜像尚未同步）。
class _EmptyMirrorService extends CourseOutlineService {
  _EmptyMirrorService() : super(baseUrl: 'https://mirror.test');

  int calls = 0;

  @override
  Future<CourseOutlineData> fetch(String rawCode) async {
    calls++;
    return CourseOutlineData.fromJson({
      'code': rawCode,
      'name': '测试课程',
      'source': 'https://bkjw.njust.edu.cn/kcdgView?jx02id=test',
    });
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
  testWidgets('默认展示镜像，可通过右上角按钮切换官方大纲', (tester) async {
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

    expect(mirror.calls, 1);
    expect(official.calls, 0);
    expect(find.text('镜像课程简介'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
    await tester.pumpAndSettle();

    expect(find.text('官方课程简介'), findsOneWidget);
    expect(official.calls, 1);
  });

  testWidgets('初始选择官方时读取官方页面', (tester) async {
    final mirror = _FakeMirrorService();
    final official = _FakeOfficialService();
    await tester.pumpWidget(
      MaterialApp(
        home: CourseOutlinePage(
          courseCode: '10063001',
          service: mirror,
          officialService: official,
          initialDataSource: CourseOutlineDataSource.official,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('官方课程简介'), findsOneWidget);
    expect(official.calls, 1);
  });

  testWidgets('官方完整大纲不可用时回退到镜像', (tester) async {
    final mirror = _FakeMirrorService();
    final official = _MissingOfficialService();
    await tester.pumpWidget(
      MaterialApp(
        home: CourseOutlinePage(
          courseCode: '10063001',
          service: mirror,
          officialService: official,
          initialDataSource: CourseOutlineDataSource.official,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('镜像课程简介'), findsOneWidget);
    expect(find.text('官方课程简介'), findsNothing);
    expect(find.text('官方完整大纲暂时不可用，当前已自动使用镜像内容。'), findsOneWidget);
    expect(official.calls, 1);
  });

  testWidgets('镜像没有正文时自动去官方补，不用手动切数据源', (tester) async {
    // 官方陆续新录入大纲，镜像同步有延迟：停在默认源不该看到「暂无大纲」。
    final mirror = _EmptyMirrorService();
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

    expect(mirror.calls, 1);
    expect(official.calls, 1);
    expect(find.text('官方课程简介'), findsOneWidget);
    expect(find.text('暂无大纲'), findsNothing);
  });

  testWidgets('镜像没有正文且官方也没录入时保持「暂无大纲」', (tester) async {
    final mirror = _EmptyMirrorService();
    final official = _MissingOfficialService();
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
    expect(find.text('官方课程简介'), findsNothing);
    expect(find.text('暂无大纲'), findsOneWidget);
  });
}
