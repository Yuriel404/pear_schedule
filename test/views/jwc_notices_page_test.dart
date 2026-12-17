import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/jwc_notice.dart';
import 'package:njust_schedule/repositories/jwc_notices_repository.dart';
import 'package:njust_schedule/services/jwc_notices_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/jwc_notices_page.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeService extends JwcNoticesService {
  _FakeService(this.items);

  final List<JwcNoticeSummary> items;

  @override
  Future<JwcNoticesSource> fetchSource({String? cacheBuster}) async {
    return JwcNoticesSource(
      id: 'jwc-notices',
      name: '教务通知公告',
      generatedAt: '2026-12-17T16:54:55+08:00',
      itemCount: items.length,
      groups: const [
        JwcNoticeGroup(key: 'teacher', name: '教师通知', fetched: 2, total: 2),
        JwcNoticeGroup(key: 'student', name: '学生通知', fetched: 1, total: 1),
      ],
    );
  }

  @override
  Future<JwcNoticePage> fetchItems({
    String group = '',
    String query = '',
    int limit = 20,
    int offset = 0,
    String sort = 'date_desc',
    String version = '',
  }) async {
    return JwcNoticePage(
      source: 'jwc-notices',
      total: items.length,
      offset: offset,
      limit: limit,
      items: offset == 0 ? items : const [],
      hasMore: false,
    );
  }

  @override
  Future<JwcNoticeDetail> fetchDetail(String id, {String version = ''}) async {
    return JwcNoticeDetail(
      id: id,
      title: '新增通知',
      date: '2026-12-17',
      url: 'https://jwc.njust.edu.cn/c0/08/c1217a$id/page.htm',
      group: '教师通知',
      groupKey: 'teacher',
      categories: const ['teacher'],
      summary: '摘要内容',
      contentText: '正文内容',
      contentHtml: '<p>正文内容</p>',
      meta: const {'发布者': '教务处'},
      attachments: const [],
      hasDetail: true,
      detailStatus: 'ok',
      detailError: '',
    );
  }
}

JwcNoticeSummary _notice(String id, String title) {
  return JwcNoticeSummary(
    id: id,
    title: title,
    date: '2026-12-17',
    url: 'https://jwc.njust.edu.cn/c0/08/c1217a$id/page.htm',
    group: '教师通知',
    groupKey: 'teacher',
    categories: const ['teacher'],
    summary: '摘要',
    hasDetail: true,
  );
}

void main() {
  testWidgets('通知页展示栏目、新通知横幅与标志，清空未读后消失', (tester) async {
    final storage = _MemoryStorage();
    storage.values[JwcNoticesRepository.stateKey] = jsonEncode({
      'version': 1,
      'initialized': true,
      'known_ids': ['old'],
      'unread_ids': ['new'],
    });
    final repository = JwcNoticesRepository(
      preferences: storage,
      service: _FakeService([_notice('new', '新增通知'), _notice('old', '旧通知')]),
    );

    await tester.pumpWidget(
      MaterialApp(home: JwcNoticesPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    expect(find.text('教务通知'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('教师通知'), findsWidgets);
    expect(find.text('新增通知'), findsOneWidget);
    expect(find.text('旧通知'), findsOneWidget);
    expect(find.text('有 1 条新通知待查看'), findsOneWidget);
    expect(find.text('新'), findsOneWidget);

    await tester.tap(find.text('全部已读'));
    await tester.pumpAndSettle();

    expect(find.text('有 1 条新通知待查看'), findsNothing);
    expect(find.text('新'), findsNothing);
    expect(repository.unreadCount, 0);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('点击通知进入详情页并展示正文', (tester) async {
    final repository = JwcNoticesRepository(
      preferences: _MemoryStorage(),
      service: _FakeService([_notice('new', '新增通知')]),
    );

    await tester.pumpWidget(
      MaterialApp(home: JwcNoticesPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('新增通知'));
    await tester.pumpAndSettle();

    expect(find.text('通知详情'), findsOneWidget);
    expect(find.text('正文内容'), findsOneWidget);
    expect(find.text('附件（0）'), findsNothing);
    expect(find.text('发布信息'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.textSpan?.toPlainText().contains('发布者') ?? false),
      ),
      findsOneWidget,
    );
  });
}
