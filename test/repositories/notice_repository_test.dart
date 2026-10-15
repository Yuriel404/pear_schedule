import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/remote_notice.dart';
import 'package:njust_schedule/repositories/notice_repository.dart';
import 'package:njust_schedule/services/app_metadata_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/remote_content_service.dart';
import 'package:njust_schedule/services/server_clock.dart';

class _FakeStorage implements PreferencesService {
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

/// 本机版本可控；传 null 表示"拿不到本机版本"。
class _FakeMetadata extends AppMetadataService {
  _FakeMetadata(this.version);
  final String? version;

  @override
  Future<String> localVersion() async {
    final value = version;
    if (value == null) throw Exception('PackageInfo 不可用');
    return value;
  }
}

http.Response _json(Object? payload) =>
    http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);

/// 更新与公告各返回一份固定内容；传 null 表示该接口返回 404。
RemoteContentService _service({Object? update, Object? notices}) {
  return RemoteContentService(
    client: MockClient((request) async {
      final isUpdate = request.url.path.endsWith('package_info.json');
      final payload = isUpdate ? update : notices;
      if (payload == null) return http.Response('nope', 404);
      return _json(payload);
    }),
  );
}

NoticeRepository _repository({
  Object? update,
  Object? notices,
  String? localVersion = '1.1.5-10106',
  _FakeStorage? storage,
  ServerClock? clock,
}) {
  return NoticeRepository(
    _service(update: update, notices: notices),
    _FakeMetadata(localVersion),
    storage ?? _FakeStorage(),
    clock: clock,
  );
}

void main() {
  group('待提示的更新', () {
    test('远端更新时返回', () async {
      final update = await _repository(
        update: {'version': '1.1.6-10107', 'notes': '修复解析'},
      ).pendingUpdate();
      expect(update, isNotNull);
      expect(update!.version, '1.1.6-10107');
    });

    test('远端不比本机新 → null', () async {
      expect(
        await _repository(update: {'version': '1.1.5-10106'}).pendingUpdate(),
        isNull,
      );
      expect(
        await _repository(
          update: {'version': '1.1.4-10100'},
          localVersion: '1.1.5-10106',
        ).pendingUpdate(),
        isNull,
      );
    });

    test('本机版本带 v 前缀也能正确比较', () async {
      expect(
        await _repository(
          update: {'version': '1.1.6'},
          localVersion: 'v1.1.5',
        ).pendingUpdate(),
        isNotNull,
      );
    });

    test('拿不到本机版本 → 不提示', () async {
      expect(
        await _repository(
          update: {'version': '9.9.9'},
          localVersion: null,
        ).pendingUpdate(),
        isNull,
      );
    });

    test('拉取失败 → 不提示', () async {
      expect(await _repository().pendingUpdate(), isNull);
    });

    test('已提示过的版本不再提示，换新版本会重新提示', () async {
      final storage = _FakeStorage();
      final repository = _repository(
        update: {'version': '1.1.6-10107'},
        storage: storage,
      );
      expect(await repository.pendingUpdate(), isNotNull);

      await repository.markUpdatePrompted(
        const RemoteUpdate(version: '1.1.6-10107', notes: ''),
      );
      expect(await repository.pendingUpdate(), isNull);

      final next = _repository(
        update: {'version': '1.1.7-10108'},
        storage: storage,
      );
      expect(await next.pendingUpdate(), isNotNull);
    });

    test('带 v 前缀的远端版本与已提示记录能对上', () async {
      final storage = _FakeStorage();
      await _repository(
        update: {'version': 'v1.1.6'},
        storage: storage,
      ).markUpdatePrompted(const RemoteUpdate(version: 'v1.1.6', notes: ''));
      expect(
        await _repository(
          update: {'version': '1.1.6'},
          storage: storage,
        ).pendingUpdate(),
        isNull,
      );
    });
  });

  group('未读公告', () {
    test('全部未读时返回全部', () async {
      final notices = await _repository(
        notices: {
          'items': [
            {'id': 'a', 'title': 'A'},
            {'id': 'b', 'title': 'B'},
          ],
        },
      ).pendingNotices();
      expect(notices.map((notice) => notice.id), ['a', 'b']);
    });

    test('标记已读后不再返回，新公告照常返回', () async {
      final storage = _FakeStorage();
      final repository = _repository(
        notices: {
          'items': [
            {'id': 'a', 'title': 'A'},
          ],
        },
        storage: storage,
      );
      final first = await repository.pendingNotices();
      expect(first, hasLength(1));
      await repository.markNoticesSeen(first);
      expect(await repository.pendingNotices(), isEmpty);

      final withNew = _repository(
        notices: {
          'items': [
            {'id': 'a', 'title': 'A'},
            {'id': 'c', 'title': 'C'},
          ],
        },
        storage: storage,
      );
      expect((await withNew.pendingNotices()).map((notice) => notice.id), [
        'c',
      ]);
    });

    test('拉取失败 → 空列表', () async {
      expect(await _repository().pendingNotices(), isEmpty);
    });

    test('存储里的已读记录损坏时当作没看过，而不是报错', () async {
      final storage = _FakeStorage()..values['seen_notice_ids'] = '{不是 JSON';
      final notices = await _repository(
        notices: {
          'items': [
            {'id': 'a', 'title': 'A'},
          ],
        },
        storage: storage,
      ).pendingNotices();
      expect(notices, hasLength(1));
    });
  });

  group('按版本投放的公告', () {
    Object payload() => {
      'items': [
        {'id': 'all', 'title': '所有版本'},
        {'id': 'next', 'title': '新版预告', 'minVersion': '1.1.8'},
        {'id': 'old', 'title': '老版提示', 'maxVersion': '1.1.6'},
      ],
    };

    test('只返回适用于本机版本的公告', () async {
      final notices = await _repository(
        notices: payload(),
        localVersion: '1.1.7-10109',
      ).pendingNotices();
      expect(notices.map((notice) => notice.id), ['all']);
    });

    test('同一份内容在满足条件的版本上照常展示', () async {
      final notices = await _repository(
        notices: payload(),
        localVersion: '1.1.8-10110',
      ).pendingNotices();
      expect(notices.map((notice) => notice.id), ['all', 'next']);
    });

    test('被版本挡下的公告不会被记成已读，升级后仍能看到', () async {
      final storage = _FakeStorage();
      final payload = {
        'items': [
          {'id': 'next', 'title': '新版预告', 'minVersion': '1.1.8'},
        ],
      };
      final before = _repository(
        notices: payload,
        localVersion: '1.1.7-10109',
        storage: storage,
      );
      expect(await before.pendingNotices(), isEmpty);

      final after = _repository(
        notices: payload,
        localVersion: '1.1.8-10110',
        storage: storage,
      );
      expect((await after.pendingNotices()).map((notice) => notice.id), [
        'next',
      ]);
    });

    test('拿不到本机版本时不过滤', () async {
      final notices = await _repository(
        notices: {
          'items': [
            {'id': 'x', 'title': 'X', 'minVersion': '9.9.9'},
          ],
        },
        localVersion: null,
      ).pendingNotices();
      expect(notices.map((notice) => notice.id), ['x']);
    });
  });

  group('定时的公告', () {
    /// 相对现在偏移 [offset] 的 ISO-8601 时间文本（本地时间，与解析口径一致）。
    String at(Duration offset) => DateTime.now().add(offset).toIso8601String();

    test('未到生效时间的公告不展示', () async {
      final notices = await _repository(
        notices: {
          'items': [
            {'id': 'now', 'title': '现在'},
            {
              'id': 'later',
              'title': '到点再说',
              'startAt': at(const Duration(hours: 1)),
            },
          ],
        },
      ).pendingNotices();
      expect(notices.map((notice) => notice.id), ['now']);
    });

    test('已过下线时间的公告不展示', () async {
      final notices = await _repository(
        notices: {
          'items': [
            {
              'id': 'gone',
              'title': '已下线',
              'endAt': at(const Duration(hours: -1)),
            },
          ],
        },
      ).pendingNotices();
      expect(notices, isEmpty);
    });

    test('未到点的公告不会被记成已读，到点后仍能看到', () async {
      final storage = _FakeStorage();
      final before = _repository(
        notices: {
          'items': [
            {
              'id': 'later',
              'title': '到点再说',
              'startAt': at(const Duration(hours: 1)),
            },
          ],
        },
        storage: storage,
      );
      expect(await before.pendingNotices(), isEmpty);
      // 这次什么也没展示，就什么都不该记。
      expect(storage.values['seen_notice_ids'], isNull);

      // 等价于"时间到了"：同一条公告的生效时间落在过去。
      final after = _repository(
        notices: {
          'items': [
            {
              'id': 'later',
              'title': '到点再说',
              'startAt': at(const Duration(hours: -1)),
            },
          ],
        },
        storage: storage,
      );
      expect((await after.pendingNotices()).map((notice) => notice.id), [
        'later',
      ]);
    });

    test('时间窗与版本区间需要同时满足', () async {
      final notices = await _repository(
        notices: {
          'items': [
            {
              'id': 'both',
              'title': '两者都满足',
              'minVersion': '1.1.5',
              'startAt': at(const Duration(hours: -1)),
              'endAt': at(const Duration(hours: 1)),
            },
            {
              'id': 'bad-version',
              'title': '版本不满足',
              'minVersion': '9.9.9',
              'startAt': at(const Duration(hours: -1)),
            },
            {
              'id': 'bad-time',
              'title': '时间没到',
              'minVersion': '1.1.5',
              'startAt': at(const Duration(hours: 1)),
            },
          ],
        },
        localVersion: '1.1.5-10106',
      ).pendingNotices();
      expect(notices.map((notice) => notice.id), ['both']);
    });

    test('用校准后的时间判断：设备时间慢 3 天也不影响到期下线', () async {
      // 公告在服务器时间 2026-10-16 00:00（+08:00）下线；设备时间停在 10-15 12:00，
      // 比服务器慢 3 天。设备时钟与"服务器时刻"都由 localNow 钉死，结果与真实
      // 运行时刻无关。
      final payload = {
        'items': [
          {'id': 'expiring', 'title': '已到期', 'endAt': '2026-10-16T00:00:00+08:00'},
        ],
      };
      // 没校准过（偏差为 0）= 只看设备时间：以为还没到点 → 照样展示。
      final uncalibrated = ServerClock(
        localNow: () => DateTime.utc(2026, 10, 15, 4),
      );
      final misjudged = await _repository(
        notices: payload,
        clock: uncalibrated,
      ).pendingNotices();
      expect(misjudged.map((notice) => notice.id), ['expiring']);

      // 校准过后（服务器已是 10-18）→ 这条公告早就下线了。
      final calibrated = ServerClock(
        localNow: () => DateTime.utc(2026, 10, 15, 4),
      );
      calibrated.observe(date: 'Sun, 18 Oct 2026 04:00:00 GMT');
      expect(calibrated.offset, const Duration(days: 3));
      final result = await _repository(
        notices: payload,
        clock: calibrated,
      ).pendingNotices();
      expect(result, isEmpty);
    });
  });

  group('已读记录的上限', () {
    test('能记住远超旧上限（50）的公告，历史公告不会因此重弹', () async {
      final storage = _FakeStorage();
      final repository = _repository(storage: storage);
      final notices = [
        for (var index = 0; index < 60; index++)
          RemoteNotice(id: 'n-$index', title: '公告 $index', body: ''),
      ];

      await repository.markNoticesSeen(notices);

      final stored =
          jsonDecode(storage.values['seen_notice_ids']! as String) as List;
      expect(stored, hasLength(60));
      expect(stored, contains('n-0'));
      expect(stored, contains('n-59'));

      // 再看一次也不该重复弹出：这些 id 都在已读里。
      final again = _repository(
        notices: {
          'items': [
            for (final notice in notices)
              {'id': notice.id, 'title': notice.title},
          ],
        },
        storage: storage,
      );
      expect(await again.pendingNotices(), isEmpty);
    });

    test('超出上限时只保留最近的一批，不会无限增长', () async {
      final storage = _FakeStorage();
      final repository = _repository(storage: storage);
      final notices = [
        for (var index = 0; index < 520; index++)
          RemoteNotice(id: 'n-$index', title: '公告 $index', body: ''),
      ];

      await repository.markNoticesSeen(notices);

      final stored =
          jsonDecode(storage.values['seen_notice_ids']! as String) as List;
      expect(stored, hasLength(500));
      expect(stored, isNot(contains('n-0')));
      expect(stored, contains('n-519'));
    });
  });

  group('更新信息的进程内去重', () {
    /// 造一个仓储实例，并给出"真实发出去了几个请求"的计数器。
    ({NoticeRepository repository, int Function() requests}) buildRepository({
      Object? update = const {'version': '1.1.6-10107', 'notes': ''},
    }) {
      var requests = 0;
      final repository = NoticeRepository(
        RemoteContentService(
          client: MockClient((request) async {
            requests++;
            if (update == null) return http.Response('nope', 404);
            return _json(update);
          }),
        ),
        _FakeMetadata('1.1.5-10106'),
        _FakeStorage(),
      );
      return (repository: repository, requests: () => requests);
    }

    test('一次冷启动里的三次读取只发一次请求', () async {
      final built = buildRepository();
      // 顺序还原真实启动：弹窗判断（内部会先算「有没有可用更新」）→
      // 胶囊判断 → 进「个人」页时的 force 核对。过去这里是三个请求，
      // 而且彼此串行。
      await built.repository.pendingUpdate();
      await built.repository.availableUpdate();
      await built.repository.remoteUpdate();
      expect(built.requests(), 1);
    });

    test('并发读取共享同一次请求', () async {
      final built = buildRepository();
      final results = await Future.wait([
        built.repository.availableUpdate(),
        built.repository.availableUpdate(),
        built.repository.remoteUpdate(),
      ]);
      expect(built.requests(), 1);
      expect(results, everyElement(isNotNull));
    });

    test('拉取失败同样只在窗口内试一次，不被抖动反复重试', () async {
      final built = buildRepository(update: null);
      expect(await built.repository.remoteUpdate(), isNull);
      expect(await built.repository.pendingUpdate(), isNull);
      expect(built.requests(), 1);
    });

    test('force 绕过缓存：「检查更新」这类手动入口拿到的是新请求', () async {
      final built = buildRepository();
      await built.repository.remoteUpdate();
      expect(built.requests(), 1);
      await built.repository.remoteUpdate(force: true);
      expect(built.requests(), 2);
    });
  });
}
