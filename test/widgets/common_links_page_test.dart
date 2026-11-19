import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/app/motion_spec.dart';
import 'package:njust_schedule/repositories/common_links_repository.dart';
import 'package:njust_schedule/services/remote_content_service.dart';
import 'package:njust_schedule/views/common_links_page.dart';

CommonLinksRepository _repo(Object? payload, {int status = 200}) {
  return CommonLinksRepository(
    RemoteContentService(
      client: MockClient((request) async {
        if (status != 200) return http.Response('nope', status);
        return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
      }),
    ),
  );
}

Map<String, Object?> _catalog(String groupTitle, String linkTitle) => {
  'version': 1,
  'groups': [
    {
      'title': groupTitle,
      'icon': 'link',
      'links': [
        {'title': linkTitle, 'url': 'https://custom.example.com'},
      ],
    },
  ],
};

void main() {
  testWidgets('三个顶层分组默认全收起', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CommonLinksPage()));

    expect(find.text('校园服务'), findsOneWidget);
    expect(find.text('考试与证书'), findsOneWidget);
    expect(find.text('学习与资源'), findsOneWidget);

    expect(find.text('南京理工大学/官网'), findsNothing);
    expect(find.text('计算机等级考试报名&准考证'), findsNothing);
    expect(find.text('梨课程官网'), findsNothing);
    expect(find.text('四六级报名'), findsNothing);
  });

  testWidgets('展开顶层分组后显示组内链接，CET 与其它链接同级', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CommonLinksPage()));

    await tester.tap(find.text('考试与证书'));
    await tester.pumpAndSettle();

    expect(find.text('计算机等级考试报名&准考证'), findsOneWidget);
    expect(find.text('普通话成绩'), findsOneWidget);
    // 不再有第二层子组，CET 三项直接平铺
    expect(find.text('全国大学英语四六级（CET）'), findsNothing);
    expect(find.text('四六级报名'), findsOneWidget);
    expect(find.text('四六级准考证打印'), findsOneWidget);
    expect(find.text('四六级成绩'), findsOneWidget);

    await tester.tap(find.text('考试与证书'));
    await tester.pumpAndSettle();
    expect(find.text('计算机等级考试报名&准考证'), findsNothing);
    expect(find.text('四六级报名'), findsNothing);
  });

  testWidgets('展开与收起有过渡动画，动画结束后内容才卸载', (tester) async {
    // 展开后内容很高，放一块够大的画布，免得后面的分组头落到缓存区外。
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: CommonLinksPage()));

    final nextHeader = find.text('学习与资源');
    final collapsedTop = tester.getTopLeft(nextHeader).dy;

    await tester.tap(find.text('考试与证书'));
    await tester.pump();
    await tester.pump(MotionSpec.state ~/ 2);
    final midTop = tester.getTopLeft(nextHeader).dy;
    await tester.pumpAndSettle();
    final expandedTop = tester.getTopLeft(nextHeader).dy;

    // 中途已经在占位、但还没长满：高度是渐变出来的，不是瞬间跳变。
    expect(midTop, greaterThan(collapsedTop));
    expect(midTop, lessThan(expandedTop));

    await tester.tap(find.text('考试与证书'));
    await tester.pump();
    await tester.pump(MotionSpec.state ~/ 2);
    // 收起动画期间内容还挂在树上，收完才卸载
    expect(find.text('四六级报名'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('四六级报名'), findsNothing);
    expect(tester.getTopLeft(nextHeader).dy, collapsedTop);
  });

  testWidgets('校园服务与学习资源可独立展开', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CommonLinksPage()));

    await tester.tap(find.text('校园服务'));
    await tester.pumpAndSettle();
    expect(find.text('南京理工大学/官网'), findsOneWidget);
    expect(find.text('梨课程官网'), findsNothing);

    await tester.scrollUntilVisible(find.text('学习与资源'), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('学习与资源'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('梨课程官网'), 300);
    expect(find.text('梨课程官网'), findsOneWidget);
  });

  testWidgets('云端表到达后替换内置表', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CommonLinksPage(
        repository: _repo(_catalog('云端分组', '云端链接')),
      ),
    ));
    // 首帧用内置表
    expect(find.text('校园服务'), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.text('云端分组'), findsOneWidget);
    expect(find.text('校园服务'), findsNothing);
    await tester.tap(find.text('云端分组'));
    await tester.pumpAndSettle();
    expect(find.text('云端链接'), findsOneWidget);
  });

  testWidgets('云端拉取失败时保持内置表可用', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CommonLinksPage(repository: _repo(null, status: 404)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('校园服务'), findsOneWidget);
    expect(find.text('考试与证书'), findsOneWidget);
    expect(find.text('学习与资源'), findsOneWidget);
    expect(find.text('云端分组'), findsNothing);
  });
}
