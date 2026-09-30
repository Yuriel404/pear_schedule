import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/remote_notice.dart';
import 'package:njust_schedule/repositories/notice_repository.dart';
import 'package:njust_schedule/services/app_metadata_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/remote_content_service.dart';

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
}) {
  return NoticeRepository(
    _service(update: update, notices: notices),
    _FakeMetadata(localVersion),
    storage ?? _FakeStorage(),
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
}
