import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_outline.dart';
import 'package:njust_schedule/models/course_outline_progress.dart';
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
  Future<CourseOutlineData?> fetch(
    CourseOutlineData mirror, {
    void Function(CourseOutlineStep step)? onStep,
  }) async {
    calls++;
    return _course(mirror.code, intro: '官方课程简介', official: true);
  }
}

class _MissingOfficialService extends OfficialCourseOutlineService {
  _MissingOfficialService() : super(NjustJwcService());

  int calls = 0;

  @override
  Future<CourseOutlineData?> fetch(
    CourseOutlineData mirror, {
    void Function(CourseOutlineStep step)? onStep,
  }) async {
    calls++;
    return null;
  }
}

/// 停在「换票」这一步不返回，用来断言加载中的步骤提示。
class _StalledOfficialService extends OfficialCourseOutlineService {
  _StalledOfficialService() : super(NjustJwcService());

  final Completer<CourseOutlineData?> completer =
      Completer<CourseOutlineData?>();

  @override
  Future<CourseOutlineData?> fetch(
    CourseOutlineData mirror, {
    void Function(CourseOutlineStep step)? onStep,
  }) {
    onStep?.call(CourseOutlineStep.ticket);
    return completer.future;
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

/// 故意倒着报步骤（模拟「先试缓存、失败再换票」那种回退），用来验证进度只前进。
class _BackwardsOfficialService extends OfficialCourseOutlineService {
  _BackwardsOfficialService() : super(NjustJwcService());

  final Completer<CourseOutlineData?> completer =
      Completer<CourseOutlineData?>();

  @override
  Future<CourseOutlineData?> fetch(
    CourseOutlineData mirror, {
    void Function(CourseOutlineStep step)? onStep,
  }) {
    onStep?.call(CourseOutlineStep.document);
    onStep?.call(CourseOutlineStep.ticket);
    return completer.future;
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

    // 不再静默回退：先问一句要不要看镜像，用户点了才停在镜像上。
    expect(find.text('官方大纲暂时打不开'), findsOneWidget);
    await tester.tap(find.text('查看镜像'));
    await tester.pumpAndSettle();

    expect(find.text('镜像课程简介'), findsOneWidget);
    expect(find.text('官方课程简介'), findsNothing);
    expect(official.calls, 1);
  });

  testWidgets('官方加载中显示当前步骤与小字说明', (tester) async {
    final mirror = _FakeMirrorService();
    final official = _StalledOfficialService();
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
    // 第一帧：镜像已回、官方卡在换票这一步。
    await tester.pump();
    await tester.pump();

    expect(find.text('正在换取 WebVPN 票据'), findsOneWidget);
    expect(find.text('校内大纲页只对校园网开放，需要经 WebVPN 转发'), findsOneWidget);

    official.completer.complete(
      _course('10063001', intro: '官方课程简介', official: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('官方课程简介'), findsOneWidget);
    expect(find.text('正在换取 WebVPN 票据'), findsNothing);
  });

  testWidgets('步骤只前进，不会倒回上一步', (tester) async {
    final official = _BackwardsOfficialService();
    await tester.pumpWidget(
      MaterialApp(
        home: CourseOutlinePage(
          courseCode: '10063001',
          service: _FakeMirrorService(),
          officialService: official,
          initialDataSource: CourseOutlineDataSource.official,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 已完成的行会一并渲染（灰色），所以不能靠「有没有这个文案」判断，
    // 要看只属于当前步的小字：倒回换票时这里会变成 WebVPN 那句解释。
    expect(find.text('正在解析页面内容'), findsOneWidget);
    expect(find.text('校内大纲页只对校园网开放，需要经 WebVPN 转发'), findsNothing);

    official.completer.complete(
      _course('10063001', intro: '官方课程简介', official: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('官方课程简介'), findsOneWidget);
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
