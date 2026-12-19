import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/jwc_notice.dart';
import 'package:njust_schedule/repositories/jwc_notices_repository.dart';
import 'package:njust_schedule/services/jwc_notices_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/jwc_notices_page.dart';
import 'package:njust_schedule/widgets/app_column_pager.dart';
import 'package:njust_schedule/widgets/app_content_skeleton.dart';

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
  final List<String> requestedGroups = [];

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
    requestedGroups.add(group);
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

class _PendingListService extends _FakeService {
  _PendingListService(super.items);

  final Completer<JwcNoticePage> pending = Completer<JwcNoticePage>();

  @override
  Future<JwcNoticePage> fetchItems({
    String group = '',
    String query = '',
    int limit = 20,
    int offset = 0,
    String sort = 'date_desc',
    String version = '',
  }) {
    return pending.future;
  }
}

class _PendingDetailService extends _FakeService {
  _PendingDetailService(super.items);

  final Completer<JwcNoticeDetail> pending = Completer<JwcNoticeDetail>();

  @override
  Future<JwcNoticeDetail> fetchDetail(String id, {String version = ''}) {
    return pending.future;
  }
}

void main() {
  testWidgets('通知页左右滑动切换栏目并同步统一栏目标签', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = _MemoryStorage();
    final service = _FakeService([
      _notice('new', '新增通知'),
      _notice('student-1', '学生通知内容'),
    ]);
    final repository = JwcNoticesRepository(
      preferences: storage,
      service: service,
    );

    await tester.pumpWidget(
      MaterialApp(home: JwcNoticesPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppColumnTabs), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('column-tab-')))
          .selected,
      isTrue,
    );

    await tester.drag(
      find.byKey(const ValueKey('app_column_pager')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('column-tab-teacher')))
          .selected,
      isTrue,
    );
    expect(service.requestedGroups, contains('teacher'));
    expect(find.text('新增通知'), findsOneWidget);
    repository.dispose();
  });

  testWidgets('通知列表加载使用列表骨架而不是文章骨架', (tester) async {
    final repository = JwcNoticesRepository(
      preferences: _MemoryStorage(),
      service: _PendingListService([_notice('new', '新增通知')]),
    );
    await tester.pumpWidget(
      MaterialApp(home: JwcNoticesPage(repository: repository)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(AppContentListSkeleton), findsOneWidget);
    expect(find.byType(AppArticleSkeleton), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('通知详情加载使用文章骨架而不是列表骨架', (tester) async {
    final repository = JwcNoticesRepository(
      preferences: _MemoryStorage(),
      service: _PendingDetailService([_notice('new', '新增通知')]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: JwcNoticeDetailPage(
          repository: repository,
          summary: _notice('new', '新增通知'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(AppArticleSkeleton), findsOneWidget);
    expect(find.byType(AppContentListSkeleton), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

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
    expect(find.text('发布者：教务处'), findsOneWidget);
  });
}
