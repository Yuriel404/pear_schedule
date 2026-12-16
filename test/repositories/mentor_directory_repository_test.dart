import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/repositories/mentor_directory_repository.dart';
import 'package:njust_schedule/services/mentor_mirror_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 与线上结构一致，学院两条、导师三条。第三条与第二条是同一个 `key`：镜像的
/// `people` 里有 7 条这样的重复，落到本地要按 `key` 去重。
const _indexJson = '''
{
  "generatedAt": "2026-12-09T23:03:53.036000",
  "colleges": [
    {"yxsh": "101", "name": "机械工程学院", "disciplines": 6, "supervisors": 378,
     "url": "https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101"},
    {"yxsh": "106", "name": "计算机科学与工程学院", "disciplines": 4, "supervisors": 120,
     "url": "https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106"}
  ],
  "people": [
    {"name": "黄正祥", "yxsh": "101", "college": "机械工程学院", "discipline": "0801 力学",
     "doctoral": true, "url": "https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=1", "key": "k1"},
    {"name": "陈强", "yxsh": "106", "college": "计算机科学与工程学院", "discipline": "0812 计算机科学与技术",
     "doctoral": true, "url": "https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=2", "key": "k2"},
    {"name": "陈强", "yxsh": "106", "college": "计算机科学与工程学院", "discipline": "0812 计算机科学与技术",
     "doctoral": true, "url": "https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=2", "key": "k2"}
  ]
}
''';

const _spaFallback = '<!doctype html><html><body>首页</body></html>';

MentorMirrorService _service({
  int status = 200,
  String body = _indexJson,
  String contentType = 'application/json',
}) => MentorMirrorService(
  client: MockClient(
    (request) async => http.Response.bytes(
      utf8.encode(body),
      status,
      headers: {'content-type': contentType},
    ),
  ),
  baseUrl: 'https://mirror.test',
);

void main() {
  group('MentorDirectoryRepository', () {
    test('没有存档时 restore 返回 null', () async {
      final storage = _FakeStorage();
      final repository = MentorDirectoryRepository(storage, _service());

      expect(await repository.restore(), isNull);
      expect(repository.cached, isNull);
    });

    test('refresh 后写盘，新实例冷启动能读回，导师按 key 去重', () async {
      final storage = _FakeStorage();
      final fetchedAt = DateTime.parse('2026-12-09T10:00:00');
      final repository = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );

      final directory = await repository.refresh();
      expect(directory.colleges, hasLength(2));
      expect(directory.people, hasLength(2));
      expect(directory.generatedAt.year, 2026);
      expect(directory.cachedAt, fetchedAt);
      expect(directory.collegeNameOf('106'), '计算机科学与工程学院');

      final reopened = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );
      final restored = await reopened.restore();
      expect(restored, isNotNull);
      expect(restored!.colleges.map((c) => c.name), ['机械工程学院', '计算机科学与工程学院']);
      expect(restored.people, hasLength(2));
      expect(restored.collegeNameOf('101'), '机械工程学院');
    });

    test('搜索按姓名、学院、学科命中', () async {
      final repository = MentorDirectoryRepository(
        _FakeStorage(),
        _service(),
        now: () => DateTime.parse('2026-12-09T10:00:00'),
      );
      final directory = await repository.refresh();

      expect(directory.search('陈强').map((p) => p.key), ['k2']);
      expect(directory.search('机械工程').map((p) => p.name), ['黄正祥']);
      expect(directory.search('0812').map((p) => p.name), ['陈强']);
      expect(directory.search('不存在的人'), isEmpty);
      expect(directory.search('  '), isEmpty);
    });

    test('六小时以内算新鲜，到六小时就算过期', () async {
      final storage = _FakeStorage();
      final fetchedAt = DateTime.parse('2026-12-09T10:00:00');
      final repository = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );
      final directory = await repository.refresh();

      expect(
        MentorDirectoryRepository(
          storage,
          _service(),
          now: () => fetchedAt.add(const Duration(hours: 5, minutes: 59)),
        ).isFresh(directory),
        isTrue,
      );
      expect(
        MentorDirectoryRepository(
          storage,
          _service(),
          now: () => fetchedAt.add(const Duration(hours: 6)),
        ).isFresh(directory),
        isFalse,
      );
    });

    test('取数时间晚于当前时间（设备时钟回拨）按新鲜处理', () async {
      final fetchedAt = DateTime.parse('2026-12-09T10:00:00');
      final repository = MentorDirectoryRepository(
        _FakeStorage(),
        _service(),
        now: () => fetchedAt.subtract(const Duration(days: 3)),
      );
      final directory = await repository.refresh();

      expect(repository.isFresh(directory), isTrue);
    });

    test('304 时沿用本地数据，只把取数时间前移', () async {
      final storage = _FakeStorage();
      var calls = 0;
      final service = MentorMirrorService(
        client: MockClient((request) async {
          calls++;
          if (calls == 1) {
            return http.Response.bytes(
              utf8.encode(_indexJson),
              200,
              headers: {'content-type': 'application/json', 'etag': '"v1"'},
            );
          }
          // 第二次起带 If-None-Match，服务端回 304。
          expect(request.headers['if-none-match'], '"v1"');
          return http.Response('', 304);
        }),
        baseUrl: 'https://mirror.test',
      );

      final first = DateTime.parse('2026-12-09T10:00:00');
      final before = await MentorDirectoryRepository(
        storage,
        service,
        now: () => first,
      ).refresh();

      final repository = MentorDirectoryRepository(
        storage,
        service,
        now: () => first.add(const Duration(hours: 7)),
      );
      await repository.restore();
      final after = await repository.refresh();

      expect(calls, 2);
      expect(after.people, hasLength(2));
      expect(after.generatedAt, before.generatedAt);
      expect(after.cachedAt, first.add(const Duration(hours: 7)));
    });

    test('兜底页（200 加 text/html）当作取不到数据，异常向上抛出', () async {
      final repository = MentorDirectoryRepository(
        _FakeStorage(),
        _service(body: _spaFallback, contentType: 'text/html; charset=utf-8'),
      );

      await expectLater(
        repository.refresh(),
        throwsA(isA<MentorMirrorException>()),
      );
    });

    test('存档损坏时 restore 返回 null 并清掉坏键', () async {
      final storage = _FakeStorage();
      await storage.setString(MentorDirectoryRepository.cacheKey, '{不是 JSON');

      final repository = MentorDirectoryRepository(storage, _service());
      expect(await repository.restore(), isNull);
      expect(storage.getString(MentorDirectoryRepository.cacheKey), isNull);

      await storage.setString(
        MentorDirectoryRepository.cacheKey,
        jsonEncode({'colleges': <Object>[]}),
      );
      final second = MentorDirectoryRepository(storage, _service());
      expect(await second.restore(), isNull);
    });

    test('抓取失败时旧存档保留', () async {
      final storage = _FakeStorage();
      final fetchedAt = DateTime.parse('2026-12-09T10:00:00');
      final ok = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );
      await ok.refresh();

      final failing = MentorDirectoryRepository(
        storage,
        _service(status: 502, body: 'upstream error'),
        now: () => fetchedAt.add(const Duration(days: 1)),
      );

      await expectLater(
        failing.refresh(),
        throwsA(isA<MentorMirrorException>()),
      );

      final restored = await failing.restore();
      expect(restored, isNotNull);
      expect(restored!.colleges, hasLength(2));
    });

    test('写盘失败时仍返回本次结果', () async {
      final storage = _FakeStorage()..failWrites = true;
      final repository = MentorDirectoryRepository(storage, _service());

      final directory = await repository.refresh();

      expect(directory.colleges, hasLength(2));
      expect(repository.cached, same(directory));
    });

    test('读存档时清掉抓取时代的旧键', () async {
      final storage = _FakeStorage();
      await storage.setString('mentor_directory_v1', '{"colleges":[]}');
      await storage.setString(
        'mentor_profile_index_v1',
        jsonEncode(['mentor_profile_v1_20476']),
      );
      await storage.setString('mentor_profile_v1_20476', '{"name":"陈强"}');

      await MentorDirectoryRepository(storage, _service()).restore();

      expect(storage.getString('mentor_directory_v1'), isNull);
      expect(storage.getString('mentor_profile_index_v1'), isNull);
      expect(storage.getString('mentor_profile_v1_20476'), isNull);
    });
  });
}

class _FakeStorage implements PreferencesService {
  final Map<String, Object> _values = {};

  /// 模拟磁盘写失败（例如存储受限）。
  bool failWrites = false;

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  double? getDouble(String key) => _values[key] as double?;

  @override
  Future<bool> setString(String key, String value) async {
    if (failWrites) return false;
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    if (failWrites) return false;
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    if (failWrites) return false;
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }
}
