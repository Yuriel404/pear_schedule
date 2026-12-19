import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/jwc_notice.dart';
import 'package:njust_schedule/repositories/jwc_notices_repository.dart';
import 'package:njust_schedule/services/jwc_notices_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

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

  List<JwcNoticeSummary> items;
  String generatedAt = '2026-12-17T16:54:55+08:00';
  final List<String> queryCalls = [];

  @override
  Future<JwcNoticePage> fetchItems({
    String group = '',
    String query = '',
    int limit = 20,
    int offset = 0,
    String sort = 'date_desc',
    String version = '',
  }) async {
    queryCalls.add('$group|$query|$limit|$offset|$version');
    final filtered = [
      for (final item in items)
        if (group.isEmpty || item.categories.contains(group)) item,
    ];
    final start = offset < 0
        ? 0
        : (offset > filtered.length ? filtered.length : offset);
    final end = (offset + limit).clamp(start, filtered.length);
    return JwcNoticePage(
      source: 'jwc-notices',
      total: filtered.length,
      offset: offset,
      limit: limit,
      items: filtered.sublist(start, end),
      hasMore: end < filtered.length,
    );
  }

  @override
  Future<JwcNoticesSource> fetchSource({String? cacheBuster}) async {
    return JwcNoticesSource(
      id: 'jwc-notices',
      name: '教务通知公告',
      generatedAt: generatedAt,
      itemCount: items.length,
      groups: const [
        JwcNoticeGroup(key: 'teacher', name: '教师通知', fetched: 2, total: 2),
        JwcNoticeGroup(key: 'student', name: '学生通知', fetched: 1, total: 1),
      ],
    );
  }
}

JwcNoticeSummary _notice(String id, {List<String>? categories}) {
  return JwcNoticeSummary(
    id: id,
    title: '通知$id',
    date: '2026-12-17',
    url: 'https://jwc.njust.edu.cn/c0/08/c1217a$id/page.htm',
    group: '教师通知',
    groupKey: 'teacher',
    categories: categories ?? const ['teacher'],
    summary: '',
    hasDetail: true,
  );
}

void main() {
  group('JwcNoticesRepository 新通知状态', () {
    test('首次建立基线，之后只把新增 ID 标成未读并持久化', () async {
      final storage = _MemoryStorage();
      final service = _FakeService([_notice('1'), _notice('2')]);
      final repository = JwcNoticesRepository(
        preferences: storage,
        service: service,
      );

      final first = await repository.checkForNew();
      expect(first.baseline, isTrue);
      expect(first.newCount, 0);
      expect(repository.unreadCount, 0);
      expect(service.queryCalls.last, '||100|0|2026-12-17T16:54:55+08:00');

      service.items = [_notice('3'), _notice('2'), _notice('1')];
      final second = await repository.checkForNew();
      expect(second.baseline, isFalse);
      expect(second.newCount, 1);
      expect(second.unreadCount, 1);
      expect(repository.isUnread('3'), isTrue);
      expect(repository.isUnread('2'), isFalse);

      // 重新创建仓储（模拟杀进程重启），未读状态应从本地恢复。
      final restored = JwcNoticesRepository(
        preferences: storage,
        service: service,
      );
      expect(restored.unreadCount, 1);
      expect(restored.isUnread('3'), isTrue);

      expect(await restored.markRead('3'), isTrue);
      expect(await restored.markRead('3'), isFalse);
      expect(restored.unreadCount, 0);

      service.items = [_notice('4'), _notice('3'), _notice('2'), _notice('1')];
      final third = await restored.checkForNew();
      expect(third.newCount, 1);
      expect(restored.isUnread('4'), isTrue);
      expect(await restored.markAllRead(), 1);
      expect(restored.unreadCount, 0);
      expect(await restored.markAllRead(), 0);

      repository.dispose();
      restored.dispose();
    });

    test('应用中心自动检查带节流，窗口内不重复请求', () async {
      final service = _FakeService([_notice('1')]);
      final repository = JwcNoticesRepository(
        preferences: _MemoryStorage(),
        service: service,
      );
      final first = await repository.checkForNewIfStale();
      expect(first, isNotNull);
      expect(first!.baseline, isTrue);

      service.items = [_notice('2'), _notice('1')];
      final second = await repository.checkForNewIfStale();
      expect(second, isNull);
      expect(repository.unreadCount, 0);
      repository.dispose();
    });

    test('本地状态 JSON 损坏时安全回到首次基线', () async {
      final storage = _MemoryStorage();
      storage.values[JwcNoticesRepository.stateKey] = '{broken';
      final repository = JwcNoticesRepository(
        preferences: storage,
        service: _FakeService([_notice('1')]),
      );
      expect(repository.unreadCount, 0);
      final result = await repository.checkForNew();
      expect(result.baseline, isTrue);
      expect(result.newCount, 0);
      repository.dispose();
    });

    test('持久化的状态结构可被重新读回', () async {
      final storage = _MemoryStorage();
      final service = _FakeService([_notice('1')]);
      final repository = JwcNoticesRepository(
        preferences: storage,
        service: service,
      );
      await repository.checkForNew();
      final raw = storage.values[JwcNoticesRepository.stateKey];
      expect(raw, isA<String>());
      final decoded = jsonDecode(raw! as String) as Map<String, dynamic>;
      expect(decoded['initialized'], isTrue);
      expect(decoded['known_ids'], contains('1'));
      expect(decoded['unread_ids'], isEmpty);
      repository.dispose();
    });
  });

  group('JwcNoticesRepository 本地缓存与预加载', () {
    test('目录与栏目第一页落盘，冷启动先读缓存，预取相邻栏目', () async {
      final storage = _MemoryStorage();
      final service = _FakeService([
        _notice('1'),
        _notice('2', categories: const ['student']),
      ]);
      final repository = JwcNoticesRepository(
        preferences: storage,
        service: service,
      );
      final source = await repository.fetchSource();
      expect(source.groups, isNotEmpty);
      final page = await repository.loadPage(group: 'teacher');
      expect(page.items.single.id, '1');
      expect(
        storage.values.containsKey(JwcNoticesRepository.sourceCacheKey),
        isTrue,
      );
      expect(
        storage.values.containsKey(
          '${JwcNoticesRepository.pageCachePrefix}teacher',
        ),
        isTrue,
      );

      final restored = JwcNoticesRepository(
        preferences: storage,
        service: service,
      );
      expect(restored.cachedSource?.groups.first.key, 'teacher');
      expect(restored.version, source.generatedAt);
      expect(restored.cachedPage(group: 'teacher')?.items.single.id, '1');
      expect(restored.cachedPage(group: 'teacher', offset: 20), isNull);
      expect(restored.cachedPage(group: 'teacher', query: '通知'), isNull);

      final callsBefore = service.queryCalls.length;
      await restored.preloadFirstPage(group: 'student');
      expect(service.queryCalls.length, callsBefore + 1);
      expect(service.queryCalls.last, startsWith('student|'));
      expect(restored.cachedPage(group: 'student')?.items.single.id, '2');

      // 已有缓存时预取不重复请求。
      await restored.preloadFirstPage(group: 'student');
      expect(service.queryCalls.length, callsBefore + 1);

      repository.dispose();
      restored.dispose();
    });

    test('数据源版本更新后旧版本栏目缓存被丢弃', () async {
      final storage = _MemoryStorage();
      final service = _FakeService([_notice('1')]);
      final repository = JwcNoticesRepository(
        preferences: storage,
        service: service,
      );
      await repository.fetchSource();
      await repository.loadPage(group: 'teacher');
      expect(repository.cachedPage(group: 'teacher'), isNotNull);

      service.generatedAt = '2026-12-18T10:00:00+08:00';
      await repository.fetchSource();
      expect(repository.cachedPage(group: 'teacher'), isNull);
      expect(
        storage.values.containsKey(
          '${JwcNoticesRepository.pageCachePrefix}teacher',
        ),
        isFalse,
      );
      repository.dispose();
    });

    test('缓存 JSON 损坏时静默忽略并回退到网络', () async {
      final storage = _MemoryStorage();
      storage.values[JwcNoticesRepository.sourceCacheKey] = '{broken';
      storage.values['${JwcNoticesRepository.pageCachePrefix}teacher'] = '[]';
      final service = _FakeService([_notice('1')]);
      final repository = JwcNoticesRepository(
        preferences: storage,
        service: service,
      );
      expect(repository.cachedSource, isNull);
      expect(repository.cachedPage(group: 'teacher'), isNull);
      final page = await repository.loadPage(group: 'teacher');
      expect(page.items.single.id, '1');
      repository.dispose();
    });
  });
}
